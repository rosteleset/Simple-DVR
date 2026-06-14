defmodule SesameDvr.Storage.CameraIndexDirtyJournal do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.RawFileIO

  @dir ".sesame-dvr/camera-index-dirty"
  @shards 64

  def put_entry(entry, opts \\ [])

  def put_entry(entry, opts) when is_map(entry) do
    if enabled?(opts) do
      entry
      |> dirty_put_record()
      |> append_record_for_entry(entry, opts)
    else
      :ok
    end
  end

  def put_entry(_entry, _opts), do: :ok

  def ack_delta(delta, opts \\ [])

  def ack_delta(
        %{volume_id: volume_id, camera: camera, generation: generation, entries: entries},
        opts
      )
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) and
             is_list(entries) do
    if enabled?(opts) do
      entries
      |> Enum.find_value(&Map.get(&1, :volume_root))
      |> case do
        root when is_binary(root) ->
          append_record(
            root,
            volume_id,
            camera,
            {:ack, %{volume_id: volume_id, camera: camera, generation: generation}},
            opts
          )

        _missing_root ->
          :ok
      end
    else
      :ok
    end
  end

  def ack_delta(_delta, _opts), do: :ok

  def replay_volumes(volumes, opts \\ []) when is_list(volumes) do
    if enabled?(opts) do
      Enum.reduce(volumes, replay_empty_stats(), fn volume, stats ->
        merge_replay_stats(stats, replay_volume(volume, opts))
      end)
    else
      replay_empty_stats()
    end
  end

  def replay_volume(volume, opts \\ [])

  def replay_volume(%Volume{} = volume, opts) do
    if enabled?(opts) do
      volume
      |> journal_records(opts)
      |> reduce_records()
      |> restore_pending_entries(volume, opts)
    else
      replay_empty_stats()
    end
  end

  def replay_volume(_volume, _opts), do: replay_empty_stats()

  def compact_volume(volume, opts \\ [])

  def compact_volume(%Volume{} = volume, opts) do
    if enabled?(opts) do
      pending =
        volume
        |> journal_records(opts)
        |> reduce_records()

      rewrite_pending_records(volume, pending, opts)
    else
      :ok
    end
  end

  def compact_volume(_volume, _opts), do: :ok

  defp dirty_put_record(%{} = entry) do
    case dirty_put_record_fields(entry) do
      nil -> nil
      fields -> {:put, fields}
    end
  end

  defp dirty_put_record(_entry), do: nil

  defp dirty_put_record_fields(entry) do
    with state when state in [:present, :deleted] <- Map.get(entry, :state),
         volume_id when is_binary(volume_id) <- Map.get(entry, :volume_id),
         volume_root when is_binary(volume_root) <- Map.get(entry, :volume_root),
         camera when is_binary(camera) <- Map.get(entry, :camera),
         hour_key when is_binary(hour_key) <- Map.get(entry, :hour_key),
         hour_path when is_binary(hour_path) <- Map.get(entry, :hour_path),
         generation when is_integer(generation) <- Map.get(entry, :generation) do
      %{
        state: state,
        volume_id: volume_id,
        volume_root: volume_root,
        camera: camera,
        hour_key: hour_key,
        hour_path: hour_path,
        generation: generation,
        hour_generation: get_in(entry, [:hour_index, :generation]),
        skip_volume_index?: Map.get(entry, :skip_volume_index?, false),
        queued_ms: Map.get(entry, :queued_ms)
      }
    else
      _missing -> nil
    end
  end

  defp append_record_for_entry(nil, _entry, _opts), do: :ok

  defp append_record_for_entry(
         record,
         %{volume_root: root, volume_id: volume_id, camera: camera},
         opts
       )
       when is_binary(root) and is_binary(volume_id) and is_binary(camera) do
    append_record(root, volume_id, camera, record, opts)
  end

  defp append_record_for_entry(_record, _entry, _opts), do: :ok

  defp append_record(root, volume_id, camera, record, opts) do
    path = journal_path(root, volume_id, camera)
    payload = :erlang.term_to_binary(record)
    frame = <<byte_size(payload)::32, payload::binary>>

    with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(root, opts)),
         :ok <- RawFileIO.append(path, frame, io_opts(root, opts)) do
      :ok
    else
      _error -> :ok
    end
  catch
    _kind, _reason -> :ok
  end

  defp journal_records(%Volume{root: root} = volume, opts) when is_binary(root) do
    root
    |> journal_paths()
    |> Enum.flat_map(fn path -> read_records(path, volume, opts) end)
  end

  defp journal_records(_volume, _opts), do: []

  defp journal_paths(root) do
    dir = Path.join(root, @dir)

    case RawFileIO.ls_optional(dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&String.ends_with?(&1, ".log"))
        |> Enum.map(&Path.join(dir, &1))
        |> Enum.sort()

      _other ->
        []
    end
  end

  defp read_records(path, _volume, _opts) do
    case RawFileIO.read_optional(path) do
      {:ok, binary} when is_binary(binary) -> decode_frames(binary, [])
      _missing_or_error -> []
    end
  end

  defp decode_frames(<<size::32, rest::binary>>, acc) when byte_size(rest) >= size do
    <<payload::binary-size(size), tail::binary>> = rest

    record =
      try do
        :erlang.binary_to_term(payload)
      rescue
        _ -> nil
      end

    decode_frames(tail, maybe_cons(record, acc))
  end

  defp decode_frames(_tail, acc), do: Enum.reverse(acc)

  defp maybe_cons(nil, acc), do: acc
  defp maybe_cons(record, acc), do: [record | acc]

  defp reduce_records(records) when is_list(records) do
    Enum.reduce(records, %{}, fn
      {:put,
       %{volume_id: volume_id, camera: camera, hour_key: hour_key, generation: generation} = entry},
      acc
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
             is_integer(generation) ->
        key = {volume_id, camera}

        Map.update(acc, key, new_delta(entry), fn delta ->
          applied_generation = Map.get(delta, :applied_generation, 0)

          if generation <= applied_generation do
            delta
          else
            entries =
              delta
              |> Map.get(:entries, %{})
              |> Map.update(hour_key, entry, fn existing ->
                if Map.get(existing, :generation, 0) <= generation, do: entry, else: existing
              end)

            %{
              delta
              | generation: max(Map.get(delta, :generation, 0), generation),
                entries: entries
            }
          end
        end)

      {:ack, %{volume_id: volume_id, camera: camera, generation: generation}}, acc
      when is_binary(volume_id) and is_binary(camera) and is_integer(generation) ->
        key = {volume_id, camera}

        Map.update(
          acc,
          key,
          %{generation: generation, applied_generation: generation, entries: %{}},
          fn delta ->
            entries =
              delta
              |> Map.get(:entries, %{})
              |> Enum.reject(fn {_hour_key, entry} ->
                Map.get(entry, :generation, 0) <= generation
              end)
              |> Map.new()

            %{
              delta
              | applied_generation: max(Map.get(delta, :applied_generation, 0), generation),
                entries: entries
            }
          end
        )

      _record, acc ->
        acc
    end)
  end

  defp new_delta(%{generation: generation, hour_key: hour_key} = entry) do
    %{generation: generation, applied_generation: 0, entries: %{hour_key => entry}}
  end

  defp restore_pending_entries(pending, %Volume{} = volume, opts) when is_map(pending) do
    Enum.reduce(pending, replay_empty_stats(), fn
      {{volume_id, camera}, %{entries: entries}}, stats ->
        restored_entries =
          entries
          |> Map.values()
          |> Enum.flat_map(&restore_entry(&1, volume, opts))

        if restored_entries == [] do
          stats
        else
          :ok =
            HourIndexCache.restore_camera_delta(
              volume_id,
              camera,
              restored_entries,
              restore_opts(volume, opts)
            )

          %{
            stats
            | pendingCameras: stats.pendingCameras + 1,
              pendingHours: stats.pendingHours + length(restored_entries)
          }
        end

      _other, stats ->
        stats
    end)
  end

  defp restore_entry(%{state: :deleted} = entry, _volume, _opts), do: [entry]

  defp restore_entry(%{state: :present, hour_path: hour_path} = entry, _volume, opts)
       when is_binary(hour_path) do
    case HourIndex.load_summary(hour_path, hour_summary_opts(opts)) do
      {:ok, hour_index} ->
        [
          entry
          |> Map.put(:hour_index, Map.drop(hour_index, [:segments]))
          |> Map.put(:hour_generation, Map.get(hour_index, :generation))
        ]

      _missing ->
        []
    end
  end

  defp restore_entry(_entry, _volume, _opts), do: []

  defp rewrite_pending_records(%Volume{} = volume, pending, opts) do
    dir = Path.join(volume.root, @dir)

    with :ok <- RawFileIO.mkdir_p(dir, io_opts(volume.root, opts)) do
      _ =
        dir
        |> journal_paths_for_rewrite()
        |> Enum.each(&RawFileIO.rm(&1, io_opts(volume.root, opts)))

      pending
      |> Enum.flat_map(fn
        {_key, %{entries: entries}} -> entries |> Map.values() |> Enum.map(&{:put, &1})
        _other -> []
      end)
      |> Enum.each(fn {:put, entry} ->
        append_record(volume.root, entry.volume_id, entry.camera, {:put, entry}, opts)
      end)
    end

    :ok
  catch
    _kind, _reason -> :ok
  end

  defp journal_paths_for_rewrite(dir) do
    case RawFileIO.ls_optional(dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&String.ends_with?(&1, ".log"))
        |> Enum.map(&Path.join(dir, &1))

      _other ->
        []
    end
  end

  defp journal_path(root, volume_id, camera) do
    shard = :erlang.phash2({volume_id, camera}, @shards)
    Path.join([root, @dir, "shard-#{pad_shard(shard)}.log"])
  end

  defp pad_shard(shard) do
    shard
    |> Integer.to_string()
    |> String.pad_leading(2, "0")
  end

  defp enabled?(opts) do
    Keyword.get_lazy(opts, :camera_index_dirty_journal, fn ->
      RuntimeEnv.app_env_bool(:camera_index_dirty_journal_enabled, true)
    end)
  end

  defp restore_opts(%Volume{} = volume, opts) do
    [
      io_volume: volume,
      camera_index_dirty_journal: false,
      hour_index_cache_delta_max_size: Keyword.get(opts, :hour_index_cache_delta_max_size)
    ]
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
  end

  defp hour_summary_opts(opts) do
    opts
    |> Keyword.take([:segment_duration, :hour_index_writer_id])
    |> Keyword.put_new(:validate_loaded_segments, false)
    |> Keyword.put_new(:read_only, true)
  end

  defp io_opts(root, opts) do
    opts
    |> Keyword.take([:io_lane, :io_volume])
    |> case do
      [] -> []
      io_opts -> Keyword.put_new(io_opts, :io_volume, {:path, root})
    end
  end

  defp replay_empty_stats do
    %{pendingCameras: 0, pendingHours: 0}
  end

  defp merge_replay_stats(left, right) do
    %{
      pendingCameras: Map.get(left, :pendingCameras, 0) + Map.get(right, :pendingCameras, 0),
      pendingHours: Map.get(left, :pendingHours, 0) + Map.get(right, :pendingHours, 0)
    }
  end
end
