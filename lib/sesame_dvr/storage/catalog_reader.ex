defmodule SesameDvr.Storage.CatalogReader do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.EventLogStore
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.VolumeStatus

  @view_cache_table :sesame_dvr_storage_catalog_reader_view_cache
  @status_snapshot_cache_table :sesame_dvr_storage_catalog_reader_status_snapshot_cache
  @default_view_cache_ttl_ms 1_000
  @default_status_snapshot_cache_ttl_ms 1_000
  @view_cache_max_size 1
  @hidx_actual_catalog_read_ttl_ms 5 * 60 * 1_000

  def load(%Config{} = config, opts \\ []) do
    if view_cache_enabled?(opts) do
      cached_load(config, opts)
    else
      load_uncached(config, opts)
    end
  end

  def clear_cache do
    clear_table(@view_cache_table)
    clear_table(@status_snapshot_cache_table)

    :ok
  end

  defp cached_load(%Config{} = config, opts) do
    {status_snapshot, opts} = status_snapshot_and_opts(config, opts)
    now_ms = System.monotonic_time(:millisecond)
    ttl_ms = view_cache_ttl_ms(opts)
    key = view_cache_key(config, status_snapshot, opts)
    table = ensure_view_cache_table()

    case :ets.lookup(table, key) do
      [{^key, view, cached_at_ms}] when now_ms - cached_at_ms <= ttl_ms ->
        view

      _other ->
        :ets.delete_all_objects(table)
        view = load_uncached(config, Keyword.put(opts, :status_snapshot, status_snapshot))
        :ets.insert(table, {key, view, now_ms})
        prune_view_cache(table)
        view
    end
  end

  defp load_uncached(%Config{} = config, opts) do
    storage = Config.storage(config)

    {status_snapshot, opts} = status_snapshot_and_opts(config, opts)

    online_ids = online_volume_ids(status_snapshot)
    unavailable_volumes = unavailable_volumes(storage.volumes, status_snapshot, online_ids)

    volumes =
      storage.volumes
      |> Enum.filter(&MapSet.member?(online_ids, &1.id))

    catalogs =
      volumes
      |> Enum.flat_map(&load_volume_catalog(&1, opts))

    %{
      catalog: GlobalCatalog.merge(catalogs),
      volumesById: Map.new(volumes, &{&1.id, &1}),
      unavailableVolumes: unavailable_volumes
    }
  end

  defp status_snapshot_and_opts(%Config{} = config, opts) do
    case Keyword.fetch(opts, :status_snapshot) do
      {:ok, snapshot} ->
        {snapshot, opts}

      :error ->
        snapshot = cached_status_snapshot(config, opts)
        {snapshot, Keyword.put(opts, :status_snapshot, snapshot)}
    end
  end

  def ranges(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    if hierarchical_read_path?(opts) do
      CameraIndex.ranges(config, camera_name, opts)
    else
      legacy_ranges(config, camera_name, opts)
    end
  end

  defp legacy_ranges(%Config{} = config, camera_name, opts) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)
    segment_duration = Keyword.get(opts, :segment_duration, config.segment_duration)

    view.catalog.cameras
    |> Map.get(camera_name, %{})
    |> Map.values()
    |> List.flatten()
    |> Enum.flat_map(&summary_ranges/1)
    |> merge_ranges(segment_duration)
  end

  def gap_reasons(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)

    view.unavailableVolumes
    |> Enum.map(&gap_reason(&1, camera_name))
  end

  def entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts \\ [])
      when is_binary(camera_name) and is_integer(from_unix) and is_integer(to_unix) do
    if hierarchical_read_path?(opts) do
      CameraIndex.entries_in_range(config, camera_name, from_unix, to_unix, opts)
    else
      legacy_entries_in_range(config, camera_name, from_unix, to_unix, opts)
    end
  end

  defp legacy_entries_in_range(%Config{} = config, camera_name, from_unix, to_unix, opts) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)
    segment_duration = Keyword.get(opts, :segment_duration, config.segment_duration)

    view.catalog.cameras
    |> Map.get(camera_name, %{})
    |> Enum.flat_map(fn {_hour_key, placements} ->
      placements
      |> Enum.filter(&placement_intersects?(&1, from_unix, to_unix))
      |> Enum.flat_map(fn placement ->
        placement_entries_in_range(
          view.volumesById,
          camera_name,
          placement,
          from_unix,
          to_unix,
          segment_duration,
          opts
        )
      end)
    end)
    |> Enum.filter(&entry_intersects?(&1, from_unix, to_unix, segment_duration))
    |> dedupe_entries(camera_name, opts)
    |> Enum.sort_by(&{Map.get(&1, :unix_ms, &1.unix * 1_000), &1.relative, &1.volume_id})
  end

  def playlist_entries(%Config{} = config, camera_name, from_unix, to_unix, opts \\ []) do
    config
    |> entries_in_range(camera_name, from_unix, to_unix, opts)
    |> then(&PlaylistEntries.build(config, camera_name, &1))
  end

  def live_entries(%Config{} = config, camera_name, window, opts \\ [])
      when is_binary(camera_name) and is_integer(window) and window >= 0 do
    if hierarchical_read_path?(opts) do
      CameraIndex.live_entries(config, camera_name, window, opts)
    else
      legacy_live_entries(config, camera_name, window, opts)
    end
  end

  defp legacy_live_entries(%Config{} = config, camera_name, window, opts) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)

    placements =
      view.catalog.cameras
      |> Map.get(camera_name, %{})
      |> Map.values()
      |> List.flatten()

    total_count =
      placements
      |> Enum.map(&placement_count/1)
      |> Enum.sum()

    entries =
      if window == 0 do
        []
      else
        placements
        |> Enum.sort_by(&placement_latest_ms/1, :desc)
        |> Enum.reduce_while({[], 0}, fn placement, {acc, count} ->
          remaining = max(window - count, 0)

          entries =
            placement_recent_entries(view.volumesById, camera_name, placement, remaining, opts)

          acc = entries ++ acc
          count = count + length(entries)

          if count >= window do
            {:halt, acc}
          else
            {:cont, {acc, count}}
          end
        end)
        |> live_acc_entries()
        |> dedupe_entries(camera_name, opts)
        |> Enum.sort_by(&{Map.get(&1, :unix_ms, &1.unix * 1_000), &1.relative, &1.volume_id})
        |> take_recent(window)
      end

    %{entries: entries, total_count: total_count}
  end

  def latest_entry(%Config{} = config, camera_name, opts \\ []) when is_binary(camera_name) do
    if hierarchical_read_path?(opts) do
      CameraIndex.latest_entry(config, camera_name, opts)
    else
      legacy_latest_entry(config, camera_name, opts)
    end
  end

  defp legacy_latest_entry(%Config{} = config, camera_name, opts) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)

    view.catalog.cameras
    |> Map.get(camera_name, %{})
    |> Map.values()
    |> List.flatten()
    |> Enum.sort_by(&placement_latest_ms/1, :desc)
    |> Enum.find_value(fn placement ->
      placement_latest_entry(view.volumesById, camera_name, placement, opts)
    end)
  end

  def latest_summary_entry(%Config{} = config, camera_name, opts \\ [])
      when is_binary(camera_name) do
    if hierarchical_read_path?(opts) do
      CameraIndex.latest_summary_entry(config, camera_name, opts)
    else
      legacy_latest_summary_entry(config, camera_name, opts)
    end
  end

  defp legacy_latest_summary_entry(%Config{} = config, camera_name, opts) do
    view = Keyword.get_lazy(opts, :view, fn -> load(config, opts) end)

    view.catalog.cameras
    |> Map.get(camera_name, %{})
    |> Map.values()
    |> List.flatten()
    |> Enum.max_by(&placement_latest_ms/1, fn -> nil end)
    |> placement_summary_entry()
  end

  defp hierarchical_read_path?(opts) do
    not Keyword.has_key?(opts, :view) and
      Keyword.get(opts, :hierarchical_indexes, true) != false and
      Application.get_env(:sesame_dvr, :hierarchical_storage_indexes, true) != false
  end

  defp online_volume_ids(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.filter(&Map.get(&1, :online))
    |> Enum.map(& &1.id)
    |> MapSet.new()
  end

  defp online_volume_ids(_status_snapshot), do: MapSet.new()

  defp unavailable_volumes(volumes, status_snapshot, online_ids) do
    status_by_id =
      case status_snapshot do
        %{volumes: statuses} when is_list(statuses) -> Map.new(statuses, &{&1.id, &1})
        _other -> %{}
      end

    volumes
    |> Enum.reject(&MapSet.member?(online_ids, &1.id))
    |> Enum.map(fn volume ->
      status = Map.get(status_by_id, volume.id, %{})

      %{
        id: volume.id,
        root: volume.root,
        state: Map.get(status, :state, "offline"),
        reason: Map.get(status, :lastError) || Map.get(status, :state, "offline")
      }
    end)
  end

  defp gap_reason(%{state: "disabled"} = volume, camera_name) do
    unavailable_gap_reason(volume, camera_name, "volume_disabled")
  end

  defp gap_reason(volume, camera_name) do
    unavailable_gap_reason(volume, camera_name, "volume_offline")
  end

  defp unavailable_gap_reason(volume, camera_name, reason) do
    %{
      reason: reason,
      camera: camera_name,
      volumeId: Map.get(volume, :id),
      root: Map.get(volume, :root),
      state: Map.get(volume, :state),
      detail: Map.get(volume, :reason)
    }
    |> drop_nil_values()
  end

  defp load_volume_catalog(%Volume{} = volume, opts) do
    if legacy_global_catalog_read_fallback?(opts) do
      FallbackJournal.record(
        :legacy_global_catalog_read_fallback,
        "Storage catalog legacy global catalog fallback",
        %{
          volumeId: volume.id,
          root: volume.root,
          ensureCatalogs: Keyword.get(opts, :ensure_catalogs, false),
          component: "storage_catalog"
        },
        key: {__MODULE__, :legacy_global_catalog_read_fallback, volume.id}
      )

      case GlobalCatalog.load(volume) do
        {:ok, catalog} ->
          [catalog]

        :error ->
          if Keyword.get(opts, :ensure_catalogs, false) do
            case GlobalCatalog.rebuild(volume, opts) do
              {:ok, catalog} -> [catalog]
              _other -> []
            end
          else
            []
          end
      end
    else
      []
    end
  end

  defp legacy_global_catalog_read_fallback?(opts) do
    Keyword.get(opts, :legacy_global_catalog_read_fallback, false) == true or
      Application.get_env(:sesame_dvr, :legacy_global_catalog_read_fallback, false) == true or
      System.get_env("SESAME_DVR_LEGACY_GLOBAL_CATALOG_READ_FALLBACK") in [
        "1",
        "true",
        "TRUE",
        "yes",
        "YES"
      ]
  end

  defp summary_ranges(%{summary: %{ranges: ranges}}) when is_list(ranges), do: ranges
  defp summary_ranges(_placement), do: []

  defp merge_ranges([], _segment_duration), do: []

  defp merge_ranges(ranges, segment_duration) do
    ranges
    |> Enum.sort_by(& &1.from)
    |> Enum.reduce([], &merge_range(&2, &1, segment_duration))
    |> Enum.reverse()
  end

  defp merge_range([], range, _segment_duration), do: [range]

  defp merge_range([current | rest], range, segment_duration) do
    current_end = current.from + current.duration
    range_end = range.from + range.duration
    allowed_gap = max(segment_duration * 0.5, 1)

    if range.from <= current_end + allowed_gap do
      [%{from: current.from, duration: max(current_end, range_end) - current.from} | rest]
    else
      [range, current | rest]
    end
  end

  defp placement_intersects?(placement, from_unix, to_unix) do
    placement
    |> summary_ranges()
    |> Enum.any?(&range_intersects?(&1, from_unix, to_unix))
  end

  defp range_intersects?(%{from: range_from, duration: duration}, from_unix, to_unix)
       when is_number(range_from) and is_number(duration) do
    range_to = range_from + duration
    range_from < to_unix and range_to > from_unix
  end

  defp range_intersects?(_range, _from_unix, _to_unix), do: false

  defp placement_entries_in_range(
         volumes_by_id,
         camera_name,
         %{volume_id: volume_id} = placement,
         from_unix,
         to_unix,
         segment_duration,
         opts
       ) do
    with %Volume{} = volume <- Map.get(volumes_by_id, volume_id),
         hour_path when is_binary(hour_path) <- Map.get(placement, :hour_path),
         {:ok, index} <- load_hour_index(volume, camera_name, placement, opts) do
      index
      |> index_segments()
      |> Enum.filter(&segment_intersects?(&1, from_unix, to_unix, segment_duration))
      |> Enum.map(&segment_entry(index, volume, &1))
    else
      _other -> []
    end
  end

  defp placement_recent_entries(_volumes_by_id, _camera_name, _placement, 0, _opts), do: []

  defp placement_recent_entries(
         volumes_by_id,
         camera_name,
         %{volume_id: volume_id} = placement,
         limit,
         opts
       )
       when is_integer(limit) and limit > 0 do
    with %Volume{} = volume <- Map.get(volumes_by_id, volume_id),
         hour_path when is_binary(hour_path) <- Map.get(placement, :hour_path),
         {:ok, index} <- load_hour_index(volume, camera_name, placement, opts) do
      index
      |> index_segments()
      |> Enum.take(-limit)
      |> Enum.map(&segment_entry(index, volume, &1))
    else
      _other -> []
    end
  end

  defp placement_latest_entry(
         volumes_by_id,
         camera_name,
         %{volume_id: volume_id} = placement,
         opts
       ) do
    with %Volume{} = volume <- Map.get(volumes_by_id, volume_id),
         hour_path when is_binary(hour_path) <- Map.get(placement, :hour_path),
         {:ok, index} <- load_hour_index(volume, camera_name, placement, opts),
         segment when is_map(segment) <- index_segments(index) |> List.last() do
      segment_entry(index, volume, segment)
    else
      _other -> nil
    end
  end

  defp live_acc_entries({entries, _count}), do: entries
  defp live_acc_entries(entries) when is_list(entries), do: entries

  defp index_segments(%{segments: segments}) when is_list(segments), do: segments
  defp index_segments(_index), do: []

  defp load_hour_index(%Volume{} = volume, camera_name, %{hour_path: hour_path} = placement, opts) do
    full_path = Path.join(volume.root, hour_path)
    generation = Map.get(placement, :generation)

    opts =
      opts
      |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(volume))
      |> Keyword.put_new(:hour_index_cache_volume_id, volume.id)
      |> Keyword.put_new(:hour_index_hidx_load_source, :catalog_reader_hour_load)
      |> Keyword.put_new(:hidx_actual_ttl_ms, @hidx_actual_catalog_read_ttl_ms)

    cond do
      not actual_index_hour_read_enabled?(opts) ->
        HourIndexCache.get_or_load(
          volume.id,
          hour_path,
          generation,
          fn -> HourIndex.load(full_path, opts) end,
          opts
        )

      true ->
        hour_key = Map.get(placement, :hour_key) || hour_path_to_key(hour_path, camera_name)

        case ActualIndexState.hidx_hour_snapshot(volume, camera_name, hour_key, full_path, opts) do
          {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
          _other -> :error
        end
    end
  end

  defp hour_path_to_key(hour_path, camera_name) do
    hour_path
    |> String.split("/", trim: true)
    |> case do
      ["segments", ^camera_name | parts] -> Path.join(parts)
      parts -> Path.join(parts)
    end
  end

  defp actual_index_hour_read_enabled?(opts) do
    not Keyword.get(opts, :actual_index_internal?, false) and
      Keyword.get(opts, :read_from_actual_index?, true) != false
  end

  defp segment_entry(index, %Volume{} = volume, segment) do
    relative = Path.join(index.hour_key, segment.filename)

    %{
      relative: relative,
      unix: segment.unix,
      unix_ms: Map.get(segment, :unix_ms, segment.unix * 1_000),
      hour_key: index.hour_key,
      duration: Map.get(segment, :duration),
      duration_exact: Map.get(segment, :duration_exact),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time),
      fragment_count: Map.get(segment, :fragment_count),
      layout: Map.get(segment, :layout) || index.layout,
      status: Map.get(segment, :status),
      durable_indexed?: Map.get(segment, :durable_indexed?),
      payload_ref: Map.get(segment, :payload_ref),
      payload_bytes: Map.get(segment, :payload_bytes),
      size: Map.get(segment, :size),
      volume_id: volume.id,
      full_path: ArchiveStorage.segment_path(volume, index.camera, relative)
    }
    |> drop_nil_values()
  end

  defp placement_latest_ms(%{summary: %{to_unix_ms: unix_ms}}) when is_integer(unix_ms),
    do: unix_ms

  defp placement_latest_ms(%{summary: %{ranges: ranges}}) when is_list(ranges) do
    ranges
    |> Enum.map(fn
      %{from: from, duration: duration} when is_number(from) and is_number(duration) ->
        round((from + duration) * 1_000)

      _range ->
        0
    end)
    |> Enum.max(fn -> 0 end)
  end

  defp placement_latest_ms(_placement), do: 0

  defp placement_summary_entry(nil), do: nil

  defp placement_summary_entry(placement) do
    unix_ms = placement_latest_ms(placement)

    if unix_ms > 0 do
      %{
        unix: div(unix_ms, 1_000),
        unix_ms: unix_ms,
        volume_id: Map.get(placement, :volume_id),
        hour_path: Map.get(placement, :hour_path)
      }
      |> drop_nil_values()
    end
  end

  defp placement_count(%{summary: %{count: count}}) when is_integer(count), do: count
  defp placement_count(_placement), do: 0

  defp take_recent(_entries, 0), do: []

  defp take_recent(entries, window) do
    entries
    |> Enum.reverse()
    |> Enum.take(window)
    |> Enum.reverse()
  end

  defp segment_intersects?(%{unix: segment_from} = segment, from_unix, to_unix, segment_duration)
       when is_number(segment_from) do
    segment_to = segment_from + (Map.get(segment, :duration) || segment_duration)
    segment_from < to_unix and segment_to > from_unix
  end

  defp segment_intersects?(_segment, _from_unix, _to_unix, _segment_duration), do: false

  defp entry_intersects?(entry, from_unix, to_unix, segment_duration) do
    entry_from = entry.unix
    entry_to = entry_from + Map.get(entry, :duration, segment_duration)
    entry_from < to_unix and entry_to > from_unix
  end

  defp dedupe_entries(entries, camera_name, opts) do
    entries
    |> Enum.group_by(&entry_identity/1)
    |> Enum.flat_map(fn {_identity, group} ->
      [dedupe_group(group, camera_name, opts)]
    end)
  end

  defp entry_identity(entry) do
    {
      Map.get(entry, :unix_ms, entry.unix * 1_000),
      Path.basename(entry.relative)
    }
  end

  defp dedupe_group([entry], _camera_name, _opts), do: entry

  defp dedupe_group(entries, camera_name, opts) do
    sorted = Enum.sort_by(entries, &{Map.get(&1, :volume_id, ""), Map.get(&1, :full_path, "")})
    sizes = sorted |> Enum.map(&Map.get(&1, :size)) |> Enum.uniq()
    selected = List.first(sorted)

    cond do
      length(sizes) > 1 ->
        conflict_entry(selected, sorted, camera_name, opts)

      true ->
        checked = checksum_duplicate_entries(sorted)
        checksums = checked |> Enum.map(&Map.get(&1, :checksum)) |> Enum.uniq()

        if length(checksums) > 1 do
          conflict_entry(selected, checked, camera_name, opts)
        else
          selected
        end
    end
  end

  defp conflict_entry(selected, alternatives, camera_name, opts) do
    maybe_log_conflict(camera_name, alternatives, opts)

    selected
    |> Map.put(:conflict, true)
    |> Map.put(:conflict_alternatives, Enum.map(alternatives, &conflict_alternative/1))
  end

  defp checksum_duplicate_entries(entries) do
    Enum.map(entries, fn entry ->
      case entry |> Map.get(:full_path) |> file_sha256() do
        {:ok, checksum} ->
          Map.put(entry, :checksum, checksum)

        {:error, reason} ->
          entry
          |> Map.put(:checksum, "unavailable")
          |> Map.put(:checksum_error, reason)
      end
    end)
  end

  defp file_sha256(path) when is_binary(path) do
    with {:ok, file} <- :file.open(path, [:read, :raw, :binary]) do
      try do
        {:ok, sha256_stream(file)}
      after
        _ = :file.close(file)
      end
    else
      {:error, reason} -> {:error, Atom.to_string(reason)}
    end
  end

  defp file_sha256(_path), do: {:error, "missing_path"}

  defp sha256_stream(io) do
    io
    |> sha256_stream(:crypto.hash_init(:sha256))
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  end

  defp sha256_stream(io, context) do
    case IO.binread(io, 1_048_576) do
      data when is_binary(data) -> sha256_stream(io, :crypto.hash_update(context, data))
      :eof -> context
    end
  end

  defp maybe_log_conflict(camera_name, entries, opts) do
    if Keyword.get(opts, :log_conflicts, true) do
      EventLogStore.append(:warning, "Storage catalog segment conflict: #{camera_name}", %{
        source: "storage",
        event: "storage_catalog_segment_conflict",
        camera: camera_name,
        segment: entries |> List.first() |> Map.get(:relative),
        alternatives: Enum.map(entries, &conflict_alternative/1)
      })
    end

    :ok
  end

  defp conflict_alternative(entry) do
    %{
      volume_id: Map.get(entry, :volume_id),
      relative: Map.get(entry, :relative),
      unix_ms: Map.get(entry, :unix_ms),
      size: Map.get(entry, :size),
      checksum: Map.get(entry, :checksum),
      checksum_error: Map.get(entry, :checksum_error),
      full_path: Map.get(entry, :full_path)
    }
    |> drop_nil_values()
  end

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end

  defp view_cache_enabled?(opts) do
    Keyword.get(opts, :view_cache, true) and
      not Keyword.get(opts, :ensure_catalogs, false) and
      view_cache_ttl_ms(opts) > 0
  end

  defp view_cache_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:view_cache_ttl_ms, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_catalog_reader_view_cache_ttl_ms,
        @default_view_cache_ttl_ms
      )
    end)
    |> normalize_view_cache_ttl_ms()
  end

  defp normalize_view_cache_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_view_cache_ttl_ms(_value), do: @default_view_cache_ttl_ms

  defp cached_status_snapshot(%Config{} = config, opts) do
    opts = Keyword.put_new(opts, :include_catalog_counts, false)

    if status_snapshot_cache_enabled?(opts) do
      now_ms = System.monotonic_time(:millisecond)
      ttl_ms = status_snapshot_cache_ttl_ms(opts)
      key = status_snapshot_cache_key(config, opts)
      table = ensure_status_snapshot_cache_table()

      case :ets.lookup(table, key) do
        [{^key, snapshot, cached_at_ms}] when now_ms - cached_at_ms <= ttl_ms ->
          snapshot

        _other ->
          snapshot = VolumeStatus.snapshot(config, opts)
          :ets.insert(table, {key, snapshot, now_ms})
          snapshot
      end
    else
      VolumeStatus.snapshot(config, opts)
    end
  end

  defp status_snapshot_cache_enabled?(opts) do
    Keyword.get(opts, :status_snapshot_cache, true) and
      not Keyword.has_key?(opts, :mountinfo) and
      not Keyword.has_key?(opts, :exists?) and
      not Keyword.has_key?(opts, :df) and
      not Keyword.has_key?(opts, :active_writes) and
      status_snapshot_cache_ttl_ms(opts) > 0
  end

  defp status_snapshot_cache_ttl_ms(opts) do
    opts
    |> Keyword.get_lazy(:status_snapshot_cache_ttl_ms, fn ->
      Application.get_env(
        :sesame_dvr,
        :storage_catalog_reader_status_snapshot_cache_ttl_ms,
        @default_status_snapshot_cache_ttl_ms
      )
    end)
    |> normalize_status_snapshot_cache_ttl_ms()
  end

  defp normalize_status_snapshot_cache_ttl_ms(value) when is_integer(value), do: max(value, 0)
  defp normalize_status_snapshot_cache_ttl_ms(_value), do: @default_status_snapshot_cache_ttl_ms

  defp status_snapshot_cache_key(%Config{} = config, opts) do
    {
      :erlang.phash2(Config.storage(config)),
      Keyword.get(opts, :include_catalog_counts, false) == true
    }
  end

  defp view_cache_key(%Config{} = config, status_snapshot, opts) do
    {
      :erlang.phash2(Config.storage(config)),
      status_snapshot_key(status_snapshot),
      Keyword.get(opts, :segment_duration, config.segment_duration)
    }
  end

  defp status_snapshot_key(%{volumes: volumes}) when is_list(volumes) do
    volumes
    |> Enum.map(fn volume ->
      {
        Map.get(volume, :id),
        Map.get(volume, :online),
        Map.get(volume, :state),
        Map.get(volume, :lastError)
      }
    end)
    |> Enum.sort()
    |> :erlang.phash2()
  end

  defp status_snapshot_key(_snapshot), do: nil

  defp ensure_view_cache_table do
    case :ets.whereis(@view_cache_table) do
      :undefined ->
        try do
          :ets.new(@view_cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @view_cache_table
        end

      table ->
        table
    end
  end

  defp ensure_status_snapshot_cache_table do
    case :ets.whereis(@status_snapshot_cache_table) do
      :undefined ->
        try do
          :ets.new(@status_snapshot_cache_table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @status_snapshot_cache_table
        end

      table ->
        table
    end
  end

  defp clear_table(table_name) do
    case :ets.whereis(table_name) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  defp prune_view_cache(table) do
    current_size = :ets.info(table, :size)

    if current_size > @view_cache_max_size do
      table
      |> :ets.tab2list()
      |> Enum.sort_by(fn {_key, _view, inserted_at_ms} -> inserted_at_ms end)
      |> Enum.take(current_size - @view_cache_max_size)
      |> Enum.each(fn {key, _view, _inserted_at_ms} -> :ets.delete(table, key) end)
    end

    :ok
  end
end
