defmodule SesameDvr.DVR.SegmentIndex do
  @moduledoc false

  use GenServer

  @segment_apply_batch_size 100
  @metadata_sync_segment_count 100
  @catalog_hot_overlay_min_entries 64
  @catalog_hot_overlay_live_window_multiplier 2
  @catalog_hot_overlay_trim_multiplier 2
  @live_snapshot_call_timeout_ms 1_000
  @live_hls_timeline_session_ttl_ms 180_000
  @live_hls_timeline_max_sessions 512
  @live_hls_session_pattern ~r/\A[A-Za-z0-9_-]{8,64}\z/
  # Let OTP hibernate only after real idle time. The per-segment append path is
  # hot for every running stream, so forcing :hibernate after each segment makes
  # 900 SegmentIndex processes wake/sleep constantly.
  @hibernate_after_ms 5_000

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.SegmentIndexShard
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Names
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex
  alias SesameDvr.Profiling
  alias SesameDvr.ReconciliationProfiler
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.RawFileIO

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera,
      name: Names.segment_index(camera.name),
      hibernate_after: @hibernate_after_ms
    )
  end

  def ensure_started(%Camera{} = camera) do
    SegmentIndexShard.ensure_started(camera)
  end

  def stop(camera_name) when is_binary(camera_name) do
    SegmentIndexShard.stop(camera_name)
  end

  def live_entries(camera_name, window)
      when is_binary(camera_name) and is_integer(window) and window >= 0 do
    if explicit_storage_mode?() do
      catalog_live_entries_snapshot_reply(camera_name, window)
    else
      segment_index_call(camera_name, {:live_entries, window})
    end
  end

  defp catalog_live_entries_snapshot_reply(camera_name, window) do
    case catalog_live_entries_snapshot(camera_name, window) do
      {:ok, %{entries: entries, total_count: total_count}} ->
        case call_segment_index(
               camera_name,
               {:catalog_live_entries_snapshot, entries, total_count, window}
             ) do
          %{entries: _entries, total_count: _total_count} = reply -> reply
          _other -> %{entries: entries, total_count: total_count}
        end

      :error ->
        case hot_live_entries_snapshot(camera_name, window) do
          {:ok, reply} -> reply
          :error -> %{entries: [], total_count: 0}
        end
    end
  end

  defp hot_live_entries_snapshot(camera_name, window) do
    case call_segment_index(camera_name, {:hot_live_entries_snapshot, window}) do
      %{entries: _entries, total_count: _total_count} = reply -> {:ok, reply}
      _other -> :error
    end
  end

  defp call_segment_index(camera_name, message) do
    segment_index_call(camera_name, message, @live_snapshot_call_timeout_ms)
  catch
    :exit, _reason -> :error
  end

  defp explicit_storage_mode? do
    case explicit_storage_config() do
      {:ok, _config} -> true
      :error -> false
    end
  end

  defp normalize_live_playlist_opts(opts) when is_list(opts) do
    case valid_live_hls_session_id(Keyword.get(opts, :live_hls_session)) do
      session_id when is_binary(session_id) -> [live_hls_session: session_id]
      _other -> []
    end
  end

  defp normalize_live_playlist_opts(_opts), do: []

  defp valid_live_hls_session_id(value) when is_binary(value) do
    if Regex.match?(@live_hls_session_pattern, value), do: value, else: nil
  end

  defp valid_live_hls_session_id(_value), do: nil

  def live_playlist(camera_name, window, opts \\ [])

  def live_playlist(camera_name, window, opts)
      when is_binary(camera_name) and is_integer(window) and window >= 0 and is_list(opts) do
    opts = normalize_live_playlist_opts(opts)

    if explicit_storage_mode?() do
      case hot_live_playlist_snapshot(camera_name, window, opts) do
        {:ok, playlist} ->
          {:ok, playlist}

        :error ->
          catalog_live_playlist_snapshot(camera_name, window, opts)
      end
    else
      segment_index_call(camera_name, {:live_playlist, window, opts})
    end
  end

  def entries_in_range(camera_name, from_unix, to_unix)
      when is_binary(camera_name) and is_integer(from_unix) and from_unix >= 0 and
             is_integer(to_unix) and to_unix >= 0 do
    if explicit_storage_mode?() do
      catalog_entries_in_range_snapshot_reply(camera_name, from_unix, to_unix)
    else
      segment_index_call(camera_name, {:entries_in_range, from_unix, to_unix})
    end
  end

  def archive_playlist(camera_name, from_unix, to_unix, mode \\ :vod)
      when is_binary(camera_name) and is_integer(from_unix) and from_unix >= 0 and
             is_integer(to_unix) and to_unix >= 0 and mode in [:vod, :event] do
    if explicit_storage_mode?() do
      catalog_archive_playlist_snapshot(camera_name, from_unix, to_unix, mode)
    else
      segment_index_call(camera_name, {:archive_playlist, from_unix, to_unix, mode})
    end
  end

  def latest_entry(camera_name) when is_binary(camera_name) do
    if explicit_storage_mode?() do
      catalog_entry = catalog_latest_entry_snapshot(camera_name)
      hot_entry = hot_latest_entry_snapshot(camera_name)
      newer_entry(catalog_entry, hot_entry)
    else
      segment_index_call(camera_name, :latest_entry)
    end
  end

  def hot_latest_entry(camera_name, timeout_ms \\ 500) when is_binary(camera_name) do
    segment_index_call(camera_name, :hot_latest_entry, timeout_ms)
  end

  def hot_segment_payload(camera_name, volume_id, relative, timeout_ms \\ 500)
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(relative) do
    segment_index_call(camera_name, {:hot_segment_payload, volume_id, relative}, timeout_ms)
  catch
    :exit, _reason -> :error
  end

  def ranges(camera_name) when is_binary(camera_name) do
    if explicit_storage_mode?() do
      catalog_ranges_snapshot(camera_name)
    else
      segment_index_call(camera_name, :ranges)
    end
  end

  def hot_ranges(camera_name, timeout_ms \\ 500) when is_binary(camera_name) do
    segment_index_call(camera_name, :hot_ranges, timeout_ms)
  catch
    :exit, _reason -> nil
  end

  def pid(camera_name) when is_binary(camera_name) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexShard.pid(camera_name)
    else
      case lookup_segment_index(camera_name) do
        [{pid, _value}] -> {:ok, pid}
        [] -> :error
      end
    end
  end

  def state_snapshot(camera_name, timeout_ms \\ 500) when is_binary(camera_name) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexShard.state_snapshot(camera_name, timeout_ms)
    else
      case pid(camera_name) do
        {:ok, pid} -> :sys.get_state(pid, timeout_ms)
        :error -> :error
      end
    end
  catch
    :exit, _reason -> :error
  end

  def segment_created(camera_name, full_path, metadata \\ %{})
      when is_binary(camera_name) and is_binary(full_path) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexShard.cast(
        camera_name,
        {:segment_created, full_path, segment_metadata(metadata)}
      )
    else
      case lookup_segment_index(camera_name) do
        [{pid, _value}] ->
          segment_created_pid(pid, full_path, metadata)

        [] ->
          :ok
      end
    end
  end

  def segment_created_pid(pid, full_path, metadata \\ %{})
      when is_pid(pid) and is_binary(full_path) do
    GenServer.cast(pid, {:segment_created, full_path, segment_metadata(metadata)})
  end

  def archive_changed(camera_name, reason \\ :external) when is_binary(camera_name) do
    segment_index_cast(camera_name, {:archive_changed, reason})
  end

  def retention_deleted(camera_name, details) when is_binary(camera_name) and is_map(details) do
    segment_index_cast(camera_name, {:retention_deleted, details})
  end

  def runtime_stopped(camera_name) when is_binary(camera_name) do
    segment_index_cast(camera_name, :runtime_stopped)
  end

  defp segment_index_call(camera_name, message, timeout \\ 5_000) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexShard.call(camera_name, message, timeout)
    else
      GenServer.call(Names.segment_index(camera_name), message, timeout)
    end
  end

  defp segment_index_cast(camera_name, message) do
    if SesameDvr.segment_index_sharded?() do
      SegmentIndexShard.cast(camera_name, message)
    else
      case lookup_segment_index(camera_name) do
        [{pid, _value}] -> GenServer.cast(pid, message)
        [] -> :ok
      end
    end
  end

  defp lookup_segment_index(camera_name) do
    Registry.lookup(SesameDvr.Registry, {:segment_index, camera_name})
  rescue
    ArgumentError -> []
  catch
    :exit, _reason -> []
  end

  defp segment_metadata(metadata) when is_map(metadata) do
    metadata
    |> Map.take([
      :duration,
      :duration_exact,
      :relative,
      :volume_id,
      :layout,
      :writer_committed,
      :unix,
      :unix_ms,
      :hour_key,
      :init_byterange,
      :segment_byterange,
      :init_signature,
      :base_decode_time,
      :fragment_count,
      :payload,
      :payload_ref,
      :payload_bytes
    ])
    |> normalize_segment_metadata()
  end

  defp segment_metadata(metadata) when is_list(metadata) do
    metadata
    |> Enum.into(%{})
    |> segment_metadata()
  rescue
    _error -> %{}
  end

  defp segment_metadata(_metadata), do: %{}

  defp normalize_segment_metadata(metadata) when is_map(metadata) do
    metadata
    |> normalize_duration_metadata()
    |> maybe_put_storage_metadata(metadata)
    |> maybe_put_writer_metadata(metadata)
    |> maybe_put_entry_metadata(metadata)
  end

  defp normalize_segment_metadata(_metadata), do: %{}

  defp normalize_duration_metadata(%{duration: duration} = metadata)
       when is_number(duration) and duration > 0 do
    %{duration: duration * 1.0}
    |> maybe_put_duration_exact(metadata)
  end

  defp normalize_duration_metadata(_metadata), do: %{}

  defp maybe_put_duration_exact(normalized, raw_metadata) do
    if Map.get(raw_metadata, :duration_exact) == true do
      Map.put(normalized, :duration_exact, true)
    else
      normalized
    end
  end

  defp maybe_put_storage_metadata(normalized, raw_metadata) do
    [:relative, :volume_id, :layout]
    |> Enum.reduce(normalized, fn key, acc ->
      case Map.get(raw_metadata, key) do
        value when is_binary(value) ->
          Map.put(acc, key, value)

        value when key == :layout and is_atom(value) and not is_nil(value) ->
          Map.put(acc, key, value)

        _value ->
          acc
      end
    end)
  end

  defp maybe_put_writer_metadata(normalized, raw_metadata) do
    if Map.get(raw_metadata, :writer_committed) == true do
      Map.put(normalized, :writer_committed, true)
    else
      normalized
    end
  end

  defp maybe_put_entry_metadata(normalized, raw_metadata) do
    normalized
    |> maybe_put_integer_metadata(:unix, Map.get(raw_metadata, :unix))
    |> maybe_put_integer_metadata(:unix_ms, Map.get(raw_metadata, :unix_ms))
    |> maybe_put_integer_metadata(:base_decode_time, Map.get(raw_metadata, :base_decode_time))
    |> maybe_put_positive_integer_metadata(
      :fragment_count,
      Map.get(raw_metadata, :fragment_count)
    )
    |> maybe_put_binary_metadata(:hour_key, Map.get(raw_metadata, :hour_key))
    |> maybe_put_binary_metadata(:init_signature, Map.get(raw_metadata, :init_signature))
    |> maybe_put_binary_metadata(:payload, Map.get(raw_metadata, :payload))
    |> maybe_put_binary_metadata(:payload_ref, Map.get(raw_metadata, :payload_ref))
    |> maybe_put_positive_integer_metadata(:payload_bytes, Map.get(raw_metadata, :payload_bytes))
    |> maybe_put_byterange_metadata(:init_byterange, Map.get(raw_metadata, :init_byterange))
    |> maybe_put_byterange_metadata(:segment_byterange, Map.get(raw_metadata, :segment_byterange))
  end

  defp maybe_put_integer_metadata(metadata, key, value) when is_integer(value),
    do: Map.put(metadata, key, value)

  defp maybe_put_integer_metadata(metadata, _key, _value), do: metadata

  defp maybe_put_positive_integer_metadata(metadata, key, value)
       when is_integer(value) and value > 0,
       do: Map.put(metadata, key, value)

  defp maybe_put_positive_integer_metadata(metadata, _key, _value), do: metadata

  defp maybe_put_binary_metadata(metadata, key, value) when is_binary(value),
    do: Map.put(metadata, key, value)

  defp maybe_put_binary_metadata(metadata, _key, _value), do: metadata

  defp maybe_put_byterange_metadata(metadata, key, %{offset: offset, length: length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    Map.put(metadata, key, %{offset: offset, length: length})
  end

  defp maybe_put_byterange_metadata(metadata, _key, _value), do: metadata

  defp runtime_active?(%Camera{} = camera) do
    RuntimeState.runtime_enabled?(camera.name, camera.enabled)
  rescue
    _reason -> camera.enabled
  catch
    :exit, _reason -> camera.enabled
  end

  defp recent_reconciliation_enabled?(%Config{}, %Camera{}),
    do: SesameDvr.segment_index_recent_reconciliation_enabled?()

  @impl true
  def init(%Camera{} = camera) do
    Process.flag(:fullsweep_after, 10)

    config = Store.get()
    segments_root = ArchiveStorage.segments_root(config)
    camera_path = ArchiveStorage.camera_path(config, camera.name)
    catalog_storage_mode = catalog_storage_mode?(config)
    event_driven = not catalog_storage_mode and SesameDvr.segment_index_event_driven?()

    state =
      %{
        camera: camera,
        camera_path: camera_path,
        dvr_root: segments_root,
        segment_duration: config.segment_duration,
        live_window: config.live_window,
        refresh_interval_ms: SesameDvr.segment_index_refresh_ms(),
        full_refresh_interval_ms: SesameDvr.segment_index_full_refresh_ms(),
        reconcile_check_interval_ms: SesameDvr.segment_index_reconcile_check_ms(),
        recent_mtime_grace_ms: SesameDvr.segment_index_recent_mtime_grace_ms(),
        catalog_storage_mode: catalog_storage_mode,
        event_driven: event_driven,
        polling_enabled: not catalog_storage_mode and not event_driven,
        runtime_active: runtime_active?(camera),
        recent_reconciliation_enabled: recent_reconciliation_enabled?(config, camera),
        historical_entries: [],
        historical_ranges: nil,
        recent_hour_entries: %{},
        recent_hour_entries_dirty: false,
        recent_hour_keys: [],
        entries_array: :array.new(),
        native_resource: nil,
        pending_segment_paths: %{},
        segment_apply_scheduled: false,
        heap_shrink_timer_ref: nil,
        heap_shrink_token: nil,
        hour_metadata: %{},
        hour_metadata_dirty_keys: MapSet.new(),
        dirty_segment_count: 0,
        reconciliation_in_progress: false,
        reconcile_queue: [],
        reconcile_current: nil,
        reconcile_reason: nil,
        live_sequence_by_identity: %{},
        live_sequence_next: 0,
        live_hls_timeline_by_identity: %{},
        live_hls_timeline_sessions: %{},
        pending_retention_delete: empty_retention_delete(),
        total_count: 0,
        latest_entry: nil,
        ranges: nil,
        last_full_refresh_ms: 0,
        refresh_in_progress: false,
        archive_change_pending: false,
        archive_change_reasons: []
      }
      |> maybe_schedule_heap_shrink()

    if state.runtime_active and not state.catalog_storage_mode do
      send_segment_index_message(state, :refresh)
      schedule_reconcile_check(state)
    end

    {:ok, state, :hibernate}
  end

  @impl true
  def handle_call({:live_entries, window}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.live_entries",
        %{camera: state.camera.name, total_count: state.total_count, window: window},
        fn ->
          live_entries_reply(state, window)
        end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call({:catalog_live_entries_snapshot, entries, total_count, window}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.catalog_live_entries_snapshot",
        %{camera: state.camera.name, total_count: state.total_count, window: window},
        fn ->
          catalog_live_entries_snapshot_reply(state, entries, total_count, window)
        end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call({:hot_live_entries_snapshot, window}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.hot_live_entries_snapshot",
        %{camera: state.camera.name, total_count: state.total_count, window: window},
        fn ->
          case live_entries_reply_elixir(state, window) do
            %{entries: entries} = reply when entries != [] -> reply
            _other -> :error
          end
        end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call({:hot_entries_in_range_snapshot, from_unix, to_unix}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.hot_entries_in_range_snapshot",
        %{
          camera: state.camera.name,
          from_unix: from_unix,
          to_unix: to_unix,
          total_count: state.total_count
        },
        fn ->
          state.entries_array
          |> entries_in_range(state.total_count, from_unix, to_unix)
          |> hydrate_entries(state)
        end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call({:live_playlist, window}, _from, state) do
    live_playlist_handle_call(state, window, [])
  end

  @impl true
  def handle_call({:live_playlist, window, opts}, _from, state) do
    live_playlist_handle_call(state, window, normalize_live_playlist_opts(opts))
  end

  @impl true
  def handle_call({:hot_live_playlist_snapshot, window}, _from, state) do
    hot_live_playlist_snapshot_handle_call(state, window, [])
  end

  @impl true
  def handle_call({:hot_live_playlist_snapshot, window, opts}, _from, state) do
    hot_live_playlist_snapshot_handle_call(state, window, normalize_live_playlist_opts(opts))
  end

  @impl true
  def handle_call({:catalog_live_playlist_snapshot, entries, total_count, window}, _from, state) do
    catalog_live_playlist_snapshot_handle_call(state, entries, total_count, window, [])
  end

  @impl true
  def handle_call(
        {:catalog_live_playlist_snapshot, entries, total_count, window, opts},
        _from,
        state
      ) do
    catalog_live_playlist_snapshot_handle_call(
      state,
      entries,
      total_count,
      window,
      normalize_live_playlist_opts(opts)
    )
  end

  @impl true
  def handle_call({:entries_in_range, from_unix, to_unix}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.entries_in_range",
        %{
          camera: state.camera.name,
          from_unix: from_unix,
          to_unix: to_unix,
          total_count: state.total_count
        },
        fn -> entries_in_range_reply(state, from_unix, to_unix) end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call({:archive_playlist, from_unix, to_unix, mode}, _from, state) do
    reply =
      Profiling.span(
        "dvr.segment_index.archive_playlist",
        %{
          camera: state.camera.name,
          mode: mode,
          from_unix: from_unix,
          to_unix: to_unix,
          total_count: state.total_count
        },
        fn -> archive_playlist_reply(state, from_unix, to_unix, mode) end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call(:latest_entry, _from, state) do
    {:reply, latest_entry_reply(state), maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call(:hot_latest_entry, _from, state) do
    {:reply, hydrate_entry(state.latest_entry, state), maybe_schedule_heap_shrink(state),
     :hibernate}
  end

  @impl true
  def handle_call({:hot_segment_payload, volume_id, relative}, _from, state) do
    entry =
      state.entries_array
      |> entries_array_to_list()
      |> Enum.find(fn
        %{volume_id: ^volume_id, relative: ^relative, payload: payload} when is_binary(payload) ->
          true

        %{volume_id: ^volume_id, relative: ^relative, payload_ref: payload_ref}
        when is_binary(payload_ref) ->
          true

        _other ->
          false
      end)

    reply =
      case entry do
        nil -> :error
        entry -> hot_segment_payload_reply(entry, state)
      end

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call(:ranges, _from, state) do
    {:reply, ranges_reply(state), maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_call(:hot_ranges, _from, state) do
    ranges = if state.catalog_storage_mode, do: state.ranges, else: []

    {:reply, ranges, maybe_schedule_heap_shrink(state), :hibernate}
  end

  defp live_playlist_handle_call(state, window, opts) do
    {reply, state} =
      Profiling.span(
        "dvr.segment_index.live_playlist",
        %{
          camera: state.camera.name,
          total_count: state.total_count,
          window: window,
          live_hls_session: not is_nil(Keyword.get(opts, :live_hls_session))
        },
        fn -> live_playlist_reply_with_state(state, window, opts) end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  defp hot_live_playlist_snapshot_handle_call(state, window, opts) do
    {reply, state} =
      Profiling.span(
        "dvr.segment_index.hot_live_playlist_snapshot",
        %{
          camera: state.camera.name,
          total_count: state.total_count,
          window: window,
          live_hls_session: not is_nil(Keyword.get(opts, :live_hls_session))
        },
        fn -> hot_live_playlist_snapshot_reply_with_state(state, window, opts) end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  defp catalog_live_playlist_snapshot_handle_call(state, entries, total_count, window, opts) do
    {reply, state} =
      Profiling.span(
        "dvr.segment_index.catalog_live_playlist_snapshot",
        %{
          camera: state.camera.name,
          total_count: state.total_count,
          window: window,
          live_hls_session: not is_nil(Keyword.get(opts, :live_hls_session))
        },
        fn ->
          catalog_live_playlist_snapshot_reply_with_state(
            state,
            entries,
            total_count,
            window,
            opts
          )
        end
      )

    {:reply, reply, maybe_schedule_heap_shrink(state), :hibernate}
  end

  @impl true
  def handle_cast(:runtime_stopped, state) do
    state =
      state
      |> release_runtime_live_buffer_payloads()
      |> Map.put(:runtime_active, false)
      |> maybe_schedule_heap_shrink()

    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_cast({:retention_deleted, details}, %{catalog_storage_mode: true} = state) do
    details = normalize_retention_delete(details)
    {:noreply, state |> apply_retention_delete(details) |> maybe_schedule_heap_shrink()}
  end

  @impl true
  def handle_cast({:retention_deleted, details}, %{refresh_in_progress: true} = state) do
    details = normalize_retention_delete(details)
    {:noreply, queue_retention_delete(state, details)}
  end

  @impl true
  def handle_cast({:retention_deleted, details}, %{reconciliation_in_progress: true} = state) do
    details = normalize_retention_delete(details)
    {:noreply, queue_retention_delete(state, details)}
  end

  @impl true
  def handle_cast({:retention_deleted, details}, state) do
    details = normalize_retention_delete(details)
    {:noreply, state |> apply_retention_delete(details) |> maybe_schedule_heap_shrink()}
  end

  @impl true
  def handle_cast({:segment_created, full_path}, %{refresh_in_progress: true} = state) do
    handle_cast({:segment_created, full_path, %{}}, %{state | refresh_in_progress: true})
  end

  @impl true
  def handle_cast({:segment_created, full_path, metadata}, %{refresh_in_progress: true} = state) do
    {:noreply, state |> put_pending_segment_path(full_path, metadata) |> schedule_segment_apply()}
  end

  @impl true
  def handle_cast({:segment_created, full_path}, %{reconciliation_in_progress: true} = state) do
    handle_cast(
      {:segment_created, full_path, %{}},
      %{state | reconciliation_in_progress: true}
    )
  end

  @impl true
  def handle_cast(
        {:segment_created, full_path, metadata},
        %{reconciliation_in_progress: true} = state
      ) do
    {:noreply, state |> put_pending_segment_path(full_path, metadata) |> schedule_segment_apply()}
  end

  @impl true
  def handle_cast({:segment_created, full_path}, state) do
    handle_cast({:segment_created, full_path, %{}}, state)
  end

  @impl true
  def handle_cast({:segment_created, full_path, %{writer_committed: true} = metadata}, state) do
    {:noreply, enqueue_segment_path(state, full_path, metadata)}
  end

  @impl true
  def handle_cast({:segment_created, full_path, metadata}, state) do
    {:noreply, enqueue_segment_path(state, full_path, metadata)}
  end

  @impl true
  def handle_cast(:archive_changed, %{catalog_storage_mode: true} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_cast(:archive_changed, state) do
    handle_cast({:archive_changed, :external}, state)
  end

  @impl true
  def handle_cast({:archive_changed, _reason}, %{catalog_storage_mode: true} = state) do
    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_cast({:archive_changed, reason}, %{runtime_active: false} = state)
      when is_binary(reason) do
    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_cast({:archive_changed, reason}, %{refresh_in_progress: true} = state) do
    log_archive_changed(state, "queued during refresh", reason)

    {:noreply,
     state
     |> apply_archive_change_reason(reason)
     |> queue_archive_change(reason)}
  end

  @impl true
  def handle_cast({:archive_changed, reason}, %{reconciliation_in_progress: true} = state) do
    log_archive_changed(state, "queued during reconciliation", reason)

    {:noreply,
     state
     |> apply_archive_change_reason(reason)
     |> queue_archive_change(reason)}
  end

  @impl true
  def handle_cast({:archive_changed, reason}, state) do
    log_archive_changed(state, "starting reconciliation", reason)

    {:noreply,
     state
     |> apply_archive_change_reason(reason)
     |> clear_archive_change()
     |> start_reconciliation("archive changed: #{archive_change_reason(reason)}")}
  end

  @impl true
  def terminate(_reason, state) do
    release_live_buffer_payload_refs(entries_array_to_list(state.entries_array))
    :ok
  end

  @impl true
  def handle_info(
        {:segment_index_message, camera_name, message},
        %{camera: %{name: camera_name}} = state
      ) do
    handle_info(message, state)
  end

  @impl true
  def handle_info({:segment_index_message, _camera_name, _message}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:refresh, %{catalog_storage_mode: true} = state) do
    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_info(:refresh, %{runtime_active: false} = state) do
    {:noreply, state, :hibernate}
  end

  @impl true
  def handle_info(:refresh, %{refresh_in_progress: true} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:refresh, %{reconciliation_in_progress: true} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:refresh, %{polling_enabled: false} = state) do
    {:noreply, start_reconciliation(state, "scheduled event-driven refresh")}
  end

  @impl true
  def handle_info(:refresh, state) do
    parent = self()
    refresh_context = refresh_context(state)
    camera_name = state.camera.name

    Task.start(fn ->
      now_ms = System.monotonic_time(:millisecond)

      refresh =
        if full_refresh_due?(refresh_context, now_ms) do
          Profiling.span(
            "dvr.segment_index.full_refresh",
            %{camera: refresh_context.camera_name},
            fn -> perform_full_refresh(refresh_context, now_ms) end
          )
        else
          Profiling.span(
            "dvr.segment_index.incremental_refresh",
            %{camera: refresh_context.camera_name},
            fn -> perform_incremental_refresh(refresh_context, now_ms) end
          )
        end

      send_segment_index_message(parent, camera_name, {:refresh_complete, refresh})
    end)

    {:noreply, %{state | refresh_in_progress: true}}
  end

  @impl true
  def handle_info({:refresh_complete, refresh}, state) do
    refresh_type =
      case refresh do
        {:full, _data} -> :full
        {:incremental, _data} -> :incremental
      end

    next_state =
      case refresh do
        {:full, data} -> apply_full_refresh(state, data)
        {:incremental, data} -> apply_incremental_refresh(state, data)
      end

    next_state =
      next_state
      |> apply_pending_retention_deletes()
      |> apply_pending_segment_paths()
      |> Map.put(:refresh_in_progress, false)
      |> maybe_log_refresh_complete(state, refresh_type)
      |> maybe_schedule_heap_shrink()

    if next_state.archive_change_pending do
      {:noreply,
       next_state
       |> clear_archive_change()
       |> start_reconciliation(pending_archive_change_reason(next_state))}
    else
      schedule_next_refresh(next_state)
      {:noreply, next_state}
    end
  end

  @impl true
  def handle_info(:apply_pending_segment_paths, %{refresh_in_progress: true} = state) do
    {:noreply, defer_segment_apply(state)}
  end

  @impl true
  def handle_info(:apply_pending_segment_paths, %{reconciliation_in_progress: true} = state) do
    {:noreply, defer_segment_apply(state)}
  end

  @impl true
  def handle_info(:apply_pending_segment_paths, state) do
    state =
      state
      |> Map.put(:segment_apply_scheduled, false)
      |> apply_pending_segment_path_batch()

    state =
      if map_size(state.pending_segment_paths) > 0 do
        schedule_segment_apply(state)
      else
        state
      end

    state
    |> maybe_schedule_heap_shrink()
    |> segment_apply_reply()
  end

  @impl true
  def handle_info(:reconcile_tick, %{reconcile_current: nil, reconcile_queue: []} = state) do
    base_state =
      state
      |> Map.merge(%{
        reconciliation_in_progress: false,
        last_full_refresh_ms: System.monotonic_time(:millisecond)
      })
      |> apply_pending_retention_deletes()

    if base_state.archive_change_pending do
      {:noreply,
       base_state
       |> clear_archive_change()
       |> start_reconciliation(pending_archive_change_reason(base_state))}
    else
      reason_suffix = reconcile_reason_suffix(state.reconcile_reason)

      EventLogStore.append(
        :info,
        "Segment index reconciliation completed: #{state.camera.name}#{reason_suffix}",
        %{
          source: "segment_index",
          event: "segment_index_reconcile_completed",
          camera: state.camera.name,
          segments: base_state.total_count,
          reason: state.reconcile_reason
        }
      )

      next_state =
        base_state
        |> Map.put(:reconcile_reason, nil)
        |> maybe_schedule_heap_shrink()

      schedule_next_refresh(next_state)
      {:noreply, next_state}
    end
  end

  @impl true
  def handle_info(
        :reconcile_tick,
        %{reconcile_current: nil, reconcile_queue: [work | rest]} = state
      ) do
    parent = self()
    camera_name = state.camera.name
    camera_path = state.camera_path

    Task.start(fn ->
      Process.flag(:priority, :low)

      metadata = reconcile_work_metadata(camera_name, work)

      result =
        ReconciliationProfiler.span(reconcile_work_stage(work), metadata, fn ->
          Profiling.span(
            "dvr.segment_index.reconcile_hour",
            metadata,
            fn -> perform_serial_reconcile_work(camera_name, camera_path, work) end
          )
        end)

      send_segment_index_message(parent, camera_name, {:reconcile_work_complete, work, result})
    end)

    {:noreply, %{state | reconcile_current: work, reconcile_queue: rest}}
  end

  @impl true
  def handle_info(:reconcile_tick, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(
        {:reconciliation_queue_complete, reason, queue},
        %{reconciliation_in_progress: true, reconcile_current: :queue, reconcile_reason: reason} =
          state
      ) do
    next_state =
      state
      |> Map.put(:reconcile_current, nil)
      |> start_reconciliation_with_queue(queue, reason)
      |> maybe_schedule_heap_shrink()

    {:noreply, next_state}
  end

  @impl true
  def handle_info({:reconciliation_queue_complete, _reason, _queue}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:reconcile_check, state) do
    if SesameDvr.segment_index_recent_reconciliation_enabled?() do
      handle_reconcile_check_enabled(state)
    else
      {:noreply, Map.put(state, :recent_reconciliation_enabled, false), :hibernate}
    end
  end

  @impl true
  def handle_info({:reconcile_work_complete, work, result}, %{reconcile_current: work} = state) do
    next_state =
      state
      |> apply_reconcile_result_profiled(work, result)
      |> apply_pending_segment_paths()
      |> Map.put(:reconcile_current, nil)
      |> maybe_schedule_heap_shrink()

    schedule_segment_index_message(
      state.camera.name,
      :reconcile_tick,
      SesameDvr.segment_index_reconcile_pause_ms()
    )

    {:noreply, next_state}
  end

  @impl true
  def handle_info({:reconcile_work_complete, _work, _result}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:heap_shrink, token}, %{heap_shrink_token: token} = state) do
    state = %{state | heap_shrink_timer_ref: nil, heap_shrink_token: nil}

    if heap_shrink_due?() do
      :erlang.garbage_collect(self())
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info({:heap_shrink, _token}, state) do
    {:noreply, state}
  end

  defp handle_reconcile_check_enabled(%{catalog_storage_mode: true} = state) do
    {:noreply, state, :hibernate}
  end

  defp handle_reconcile_check_enabled(%{runtime_active: false} = state) do
    {:noreply, state, :hibernate}
  end

  defp handle_reconcile_check_enabled(%{recent_reconciliation_enabled: false} = state) do
    {:noreply, state, :hibernate}
  end

  defp handle_reconcile_check_enabled(%{refresh_in_progress: true} = state) do
    schedule_reconcile_check(state)
    {:noreply, state}
  end

  defp handle_reconcile_check_enabled(%{reconciliation_in_progress: true} = state) do
    schedule_reconcile_check(state)
    {:noreply, state}
  end

  defp handle_reconcile_check_enabled(state) do
    next_state =
      case recent_reconciliation_reason(state) do
        nil ->
          state

        reason ->
          maybe_start_recent_reconciliation(state, reason)
      end

    schedule_reconcile_check(next_state)
    {:noreply, next_state}
  end

  defp maybe_schedule_heap_shrink(state) do
    after_ms = SesameDvr.segment_index_heap_shrink_after_ms()
    threshold_bytes = SesameDvr.segment_index_heap_shrink_threshold_bytes()

    cond do
      after_ms <= 0 or threshold_bytes <= 0 ->
        cancel_heap_shrink_timer(state)

      process_memory_bytes() < threshold_bytes ->
        cancel_heap_shrink_timer(state)

      true ->
        reschedule_heap_shrink_timer(state, after_ms)
    end
  end

  defp reschedule_heap_shrink_timer(state, after_ms) do
    state = cancel_heap_shrink_timer(state)
    token = make_ref()
    timer_ref = schedule_segment_index_message(state.camera.name, {:heap_shrink, token}, after_ms)

    %{state | heap_shrink_timer_ref: timer_ref, heap_shrink_token: token}
  end

  defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: nil} = state) do
    %{state | heap_shrink_token: nil}
  end

  defp cancel_heap_shrink_timer(%{heap_shrink_timer_ref: timer_ref} = state) do
    Process.cancel_timer(timer_ref, async: true, info: false)
    %{state | heap_shrink_timer_ref: nil, heap_shrink_token: nil}
  end

  defp heap_shrink_due? do
    threshold_bytes = SesameDvr.segment_index_heap_shrink_threshold_bytes()
    threshold_bytes > 0 and process_memory_bytes() >= threshold_bytes
  end

  defp process_memory_bytes do
    case Process.info(self(), :memory) do
      {:memory, bytes} when is_integer(bytes) -> bytes
      _other -> 0
    end
  end

  defp live_entries_reply(%{native_resource: resource} = state, window)
       when not is_nil(resource) do
    case catalog_live_entries(state, window) do
      {:ok, reply} ->
        reply

      :error ->
        case NativeSegmentIndex.live_entries(resource, window) do
          %{"entries" => entries, "totalCount" => total_count} when is_list(entries) ->
            %{entries: hydrate_entries(entries, state), total_count: total_count}

          _other ->
            live_entries_reply_elixir(state, window)
        end
    end
  end

  defp live_entries_reply(state, window) do
    case catalog_live_entries(state, window) do
      {:ok, reply} -> reply
      :error -> live_entries_reply_elixir(state, window)
    end
  end

  defp live_entries_reply_elixir(state, window) do
    entries =
      state.entries_array
      |> take_last_entries(state.total_count, window)
      |> hydrate_entries(state)

    %{entries: entries, total_count: state.total_count}
  end

  defp catalog_live_entries_snapshot_reply(state, entries, total_count, window)
       when is_list(entries) and is_integer(total_count) do
    overlay_live_entries(%{entries: entries, total_count: total_count}, state, window)
  end

  defp catalog_live_entries_snapshot_reply(_state, _entries, _total_count, _window), do: :error

  defp live_playlist_reply_with_state(%{native_resource: resource} = state, window, opts)
       when not is_nil(resource) do
    case hls_passthrough_hot_live_playlist(state, window, opts) do
      {:ok, playlist, state} ->
        {{:ok, playlist}, state}

      :error ->
        case catalog_live_playlist(state, window, opts) do
          {:ok, playlist, state} ->
            {{:ok, playlist}, state}

          :error ->
            reply =
              case NativeSegmentIndex.live_playlist(
                     resource,
                     state.camera.name,
                     [],
                     window,
                     state.segment_duration
                   ) do
                {:ok, playlist} -> {:ok, playlist}
                _other -> :error
              end

            {reply, state}
        end
    end
  end

  defp live_playlist_reply_with_state(state, window, opts) do
    case hls_passthrough_hot_live_playlist(state, window, opts) do
      {:ok, playlist, state} ->
        {{:ok, playlist}, state}

      :error ->
        case catalog_live_playlist(state, window, opts) do
          {:ok, playlist, state} -> {{:ok, playlist}, state}
          :error -> {:error, state}
        end
    end
  end

  defp hot_live_playlist_snapshot_reply_with_state(
         %{total_count: total_count} = state,
         window,
         opts
       )
       when total_count > 0 do
    case live_entries_reply_elixir(state, window) do
      %{entries: entries, total_count: total_count} when entries != [] ->
        {media_sequence, state} = assign_live_media_sequence(state, entries, total_count)
        {base_time_us, fragment_sequence, state} = assign_live_hls_timeline(state, entries, opts)
        state = remember_live_hls_timeline(state, entries, base_time_us, fragment_sequence, opts)

        {{:ok, entries, media_sequence, state.segment_duration, base_time_us, fragment_sequence},
         state}

      _other ->
        {:error, state}
    end
  end

  defp hot_live_playlist_snapshot_reply_with_state(state, _window, _opts), do: {:error, state}

  defp hls_passthrough_hot_live_playlist(%{camera: camera} = state, window, opts) do
    if hls_passthrough_camera?(camera) do
      with %Config{} = config <- Store.get(),
           {{:ok, entries, media_sequence, segment_duration, base_time_us, fragment_sequence},
            state} <-
             hot_live_playlist_snapshot_reply_with_state(state, window, opts),
           true <- hls_passthrough_playlist?(entries),
           {:ok, playlist} <-
             build_live_playlist(
               config,
               state.camera.name,
               entries,
               media_sequence,
               segment_duration,
               base_time_us,
               fragment_sequence,
               opts
             ) do
        {:ok, playlist, state}
      else
        _other -> :error
      end
    else
      :error
    end
  end

  defp hls_passthrough_camera?(%{source_type: source_type}) do
    source_type in [
      :hls_passthrough,
      "hls_passthrough",
      :udp_multicast_passthrough,
      "udp_multicast_passthrough"
    ]
  end

  defp hls_passthrough_camera?(_camera), do: false

  defp catalog_live_playlist_snapshot_reply_with_state(state, entries, total_count, window, opts)
       when is_list(entries) and is_integer(total_count) do
    case overlay_live_entries(%{entries: entries, total_count: total_count}, state, window) do
      %{entries: entries, total_count: total_count} ->
        {media_sequence, state} = assign_live_media_sequence(state, entries, total_count)
        {base_time_us, fragment_sequence, state} = assign_live_hls_timeline(state, entries, opts)
        state = remember_live_hls_timeline(state, entries, base_time_us, fragment_sequence, opts)

        {{:ok, entries, media_sequence, state.segment_duration, base_time_us, fragment_sequence},
         state}

      _other ->
        {:error, state}
    end
  end

  defp catalog_live_playlist_snapshot_reply_with_state(
         state,
         _entries,
         _total_count,
         _window,
         _opts
       ),
       do: {:error, state}

  defp entries_in_range_reply(%{native_resource: resource} = state, from_unix, to_unix)
       when not is_nil(resource) do
    case catalog_entries_in_range(state, from_unix, to_unix) do
      {:ok, entries} ->
        entries

      :error ->
        case NativeSegmentIndex.entries_in_range(resource, from_unix, to_unix) do
          {:ok, entries} when is_list(entries) -> hydrate_entries(entries, state)
          _other -> entries_in_range_reply_elixir(state, from_unix, to_unix)
        end
    end
  end

  defp entries_in_range_reply(state, from_unix, to_unix) do
    case catalog_entries_in_range(state, from_unix, to_unix) do
      {:ok, entries} -> entries
      :error -> entries_in_range_reply_elixir(state, from_unix, to_unix)
    end
  end

  defp entries_in_range_reply_elixir(state, from_unix, to_unix) do
    state.entries_array
    |> entries_in_range(state.total_count, from_unix, to_unix)
    |> hydrate_entries(state)
  end

  defp archive_playlist_reply(%{native_resource: resource} = state, from_unix, to_unix, mode)
       when not is_nil(resource) do
    case catalog_archive_playlist(state, from_unix, to_unix, mode) do
      {:ok, playlist} ->
        {:ok, playlist}

      :error ->
        with {:ok, entries} when is_list(entries) <-
               NativeSegmentIndex.entries_in_range(resource, from_unix, to_unix),
             playlist_entries <-
               PlaylistEntries.build_from_segments_root(
                 state.dvr_root,
                 state.segment_duration,
                 state.camera.name,
                 entries
               ),
             {:ok, playlist} <-
               PlaylistBuilder.build_entries_checked(
                 playlist_entries,
                 mode,
                 state.segment_duration
               ) do
          {:ok, playlist}
        else
          _other ->
            native_archive_playlist_fallback(resource, state, from_unix, to_unix, mode)
        end
    end
  end

  defp archive_playlist_reply(state, from_unix, to_unix, mode) do
    catalog_archive_playlist(state, from_unix, to_unix, mode)
  end

  defp native_archive_playlist_fallback(resource, state, from_unix, to_unix, :vod) do
    case NativeSegmentIndex.archive_playlist(
           resource,
           state.camera.name,
           [],
           from_unix,
           to_unix,
           state.segment_duration
         ) do
      {:ok, playlist} -> {:ok, playlist}
      _fallback_error -> :error
    end
  end

  defp native_archive_playlist_fallback(_resource, _state, _from_unix, _to_unix, :event),
    do: :error

  defp latest_entry_reply(%{native_resource: resource} = state) when not is_nil(resource) do
    case catalog_latest_entry(state) do
      {:ok, entry} ->
        entry

      :error ->
        case NativeSegmentIndex.latest(resource) do
          {:ok, nil} ->
            nil

          {:ok, entry} ->
            newer_entry(hydrate_entry(entry, state), hydrate_entry(state.latest_entry, state))

          _other ->
            hydrate_entry(state.latest_entry, state)
        end
    end
  end

  defp latest_entry_reply(state) do
    case catalog_latest_entry(state) do
      {:ok, entry} -> entry
      :error -> hydrate_entry(state.latest_entry, state)
    end
  end

  defp ranges_reply(%{native_resource: resource} = state) when not is_nil(resource) do
    case catalog_ranges(state) do
      {:ok, ranges} ->
        ranges

      :error ->
        case NativeSegmentIndex.ranges(resource) do
          {:ok, ranges} -> ranges
          _other -> state.ranges
        end
    end
  end

  defp ranges_reply(state) do
    case catalog_ranges(state) do
      {:ok, ranges} -> ranges
      :error -> state.ranges
    end
  end

  defp catalog_entries_in_range(state, from_unix, to_unix) do
    with {:ok, config} <- explicit_storage_config() do
      entries =
        CatalogReader.entries_in_range(
          config,
          state.camera.name,
          from_unix,
          to_unix,
          catalog_reader_opts()
        )

      {:ok, overlay_range_entries(entries, state, from_unix, to_unix)}
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_live_entries(state, window) do
    with {:ok, config} <- explicit_storage_config(),
         opts <- catalog_reader_opts(),
         %{entries: entries, total_count: total_count} <-
           CatalogReader.live_entries(config, state.camera.name, window, opts) do
      {:ok,
       overlay_live_entries(
         %{entries: entries, total_count: total_count},
         state,
         window,
         config,
         opts
       )}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_live_playlist(state, window, live_opts) do
    with {:ok, config} <- explicit_storage_config(),
         reader_opts <- catalog_reader_opts(),
         %{entries: entries, total_count: total_count} <-
           CatalogReader.live_entries(config, state.camera.name, window, reader_opts),
         %{entries: entries, total_count: total_count} <-
           overlay_live_entries(
             %{entries: entries, total_count: total_count},
             state,
             window,
             config,
             reader_opts
           ),
         hls_passthrough? <- hls_passthrough_playlist?(entries),
         {media_sequence, state} <- assign_live_media_sequence(state, entries, total_count),
         {base_time_us, fragment_sequence, state} <-
           assign_live_hls_timeline(state, entries, live_opts),
         playlist_entries <-
           live_playlist_entries(
             config,
             state.camera.name,
             entries,
             base_time_us,
             fragment_sequence,
             live_opts
           ),
         state <-
           remember_live_hls_timeline(
             state,
             playlist_entries,
             base_time_us,
             fragment_sequence,
             live_opts
           ),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             :live,
             state.segment_duration,
             media_sequence,
             live_playlist_builder_opts(hls_passthrough?)
           ) do
      {:ok, playlist, state}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_archive_playlist(state, from_unix, to_unix, mode) do
    with {:ok, config} <- explicit_storage_config(),
         {:ok, entries} <- catalog_entries_in_range(state, from_unix, to_unix),
         playlist_entries <-
           catalog_playlist_entries(config, state.camera.name, entries),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             mode,
             state.segment_duration
           ) do
      {:ok, playlist}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_ranges(state) do
    with {:ok, config} <- explicit_storage_config() do
      ranges =
        CatalogReader.ranges(config, state.camera.name, catalog_reader_opts())
        |> overlay_ranges(state)

      {:ok, ranges}
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_latest_entry(state) do
    with {:ok, config} <- explicit_storage_config(),
         %{relative: _relative} = entry <-
           CatalogReader.latest_entry(config, state.camera.name, catalog_reader_opts()) do
      {:ok, newer_entry(entry, hydrate_entry(state.latest_entry, state))}
    else
      _other ->
        if state.catalog_storage_mode do
          case hydrate_entry(state.latest_entry, state) do
            nil -> :error
            entry -> {:ok, entry}
          end
        else
          :error
        end
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_reader_opts do
    [
      # SegmentIndex uses catalog reads to answer live/archive/status calls when
      # explicit storage is enabled. Those calls are part of playback, so they
      # must not revalidate indexed placements with File.dir?/wildcard/stat on
      # every request. Reconciliation, catalog audit and orphan cleanup keep the
      # filesystem-checking paths for repair work.
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      direct_hour_index_lookup: true,
      log_conflicts: false
    ]
  end

  defp catalog_entries_in_range_snapshot(camera_name, from_unix, to_unix) do
    with {:ok, config} <- explicit_storage_config(),
         entries when is_list(entries) <-
           CatalogReader.entries_in_range(
             config,
             camera_name,
             from_unix,
             to_unix,
             catalog_reader_opts()
           ) do
      entries
    else
      _other -> []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp catalog_entries_in_range_snapshot_reply(camera_name, from_unix, to_unix) do
    catalog_entries = catalog_entries_in_range_snapshot(camera_name, from_unix, to_unix)
    hot_entries = hot_entries_in_range_snapshot(camera_name, from_unix, to_unix)

    merge_reply_entries(catalog_entries, hot_entries)
  end

  defp hot_entries_in_range_snapshot(camera_name, from_unix, to_unix) do
    case call_segment_index(camera_name, {:hot_entries_in_range_snapshot, from_unix, to_unix}) do
      entries when is_list(entries) -> entries
      _other -> []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp catalog_archive_playlist_snapshot(camera_name, from_unix, to_unix, mode) do
    with {:ok, config} <- explicit_storage_config(),
         entries when is_list(entries) <-
           catalog_entries_in_range_snapshot_reply(camera_name, from_unix, to_unix),
         playlist_entries <- catalog_playlist_entries(config, camera_name, entries),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             mode,
             config.segment_duration
           ) do
      {:ok, playlist}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_playlist_entries(config, camera_name, entries) do
    PlaylistEntries.build(config, camera_name, entries, catalog_playlist_entry_opts(entries))
  end

  defp catalog_playlist_entry_opts(entries) do
    if Enum.any?(entries, &missing_self_initializing_metadata?/1),
      do: [],
      else: [hydrate_media_metadata: false]
  end

  defp missing_self_initializing_metadata?(entry) do
    StorageLayout.self_initializing?(entry) and
      not (is_map(Map.get(entry, :init_byterange)) and
             is_map(Map.get(entry, :segment_byterange)))
  end

  defp catalog_latest_entry_snapshot(camera_name) do
    with {:ok, config} <- explicit_storage_config(),
         %{relative: _relative} = entry <-
           CatalogReader.latest_entry(config, camera_name, catalog_reader_opts()) do
      entry
    else
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp hot_latest_entry_snapshot(camera_name) do
    case call_segment_index(camera_name, :hot_latest_entry) do
      %{relative: _relative} = entry -> entry
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp catalog_ranges_snapshot(camera_name) do
    with {:ok, config} <- explicit_storage_config(),
         ranges when is_list(ranges) <-
           CatalogReader.ranges(config, camera_name, catalog_reader_opts()) do
      ranges
    else
      _other -> []
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp catalog_live_entries_snapshot(camera_name, window) do
    with {:ok, config} <- explicit_storage_config(),
         opts <- catalog_reader_opts(),
         %{entries: entries, total_count: total_count} <-
           CatalogReader.live_entries(config, camera_name, window, opts) do
      {:ok, %{config: config, entries: entries, total_count: total_count}}
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp hot_live_playlist_snapshot(camera_name, window, opts) do
    with {:ok, config} <- explicit_storage_config(),
         {:ok, entries, media_sequence, segment_duration, base_time_us, fragment_sequence} <-
           call_segment_index(camera_name, {:hot_live_playlist_snapshot, window, opts}) do
      build_live_playlist(
        config,
        camera_name,
        entries,
        media_sequence,
        segment_duration,
        base_time_us,
        fragment_sequence,
        opts
      )
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_live_playlist_snapshot(camera_name, window, opts) do
    with {:ok, %{config: config, entries: entries, total_count: total_count}} <-
           catalog_live_entries_snapshot(camera_name, window) do
      {entries, media_sequence, segment_duration, base_time_us, fragment_sequence} =
        case call_segment_index(
               camera_name,
               {:catalog_live_playlist_snapshot, entries, total_count, window, opts}
             ) do
          {:ok, overlay_entries, sequence, duration} ->
            {overlay_entries, sequence, duration,
             live_hls_fallback_base_time_us(sequence, duration), max(sequence, 0)}

          {:ok, overlay_entries, sequence, duration, base_time_us, fragment_sequence} ->
            {overlay_entries, sequence, duration, base_time_us, fragment_sequence}

          _other ->
            sequence = max(total_count - length(entries), 0)

            {entries, sequence, config.segment_duration,
             live_hls_fallback_base_time_us(sequence, config.segment_duration), sequence}
        end

      build_live_playlist(
        config,
        camera_name,
        entries,
        media_sequence,
        segment_duration,
        base_time_us,
        fragment_sequence,
        opts
      )
    else
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp build_live_playlist(
         config,
         camera_name,
         entries,
         media_sequence,
         segment_duration,
         base_time_us,
         fragment_sequence,
         opts
       ) do
    hls_passthrough? = hls_passthrough_playlist?(entries)

    with true <- is_list(entries),
         playlist_entries <-
           live_playlist_entries(
             config,
             camera_name,
             entries,
             base_time_us,
             fragment_sequence,
             opts
           ),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             :live,
             segment_duration,
             media_sequence,
             live_playlist_builder_opts(hls_passthrough?)
           ) do
      {:ok, playlist}
    else
      _other -> :error
    end
  end

  defp live_playlist_entries(config, camera_name, entries, base_time_us, fragment_sequence, opts) do
    if hls_passthrough_playlist?(entries) do
      PlaylistEntries.build(config, camera_name, entries, hydrate_media_metadata: false)
    else
      live_fmp4_playlist_entries(
        config,
        camera_name,
        entries,
        base_time_us,
        fragment_sequence,
        opts
      )
    end
  end

  defp live_fmp4_playlist_entries(
         config,
         camera_name,
         entries,
         base_time_us,
         fragment_sequence,
         opts
       ) do
    # Live fMP4 has two timelines that are easy to confuse:
    #
    #   * the native writer timeline, committed into archive files once so archive
    #     playback/export can read stable self-initializing segments;
    #   * the live sliding-window timeline, which must be rebased for the current
    #     playlist window so VLC does not join a long-running stream on a large
    #     writer-global tfdt and classify fresh frames as late.
    #
    # `live_hls_timeline_by_identity` keeps base_us/frag_seq stable for entries
    # that remain visible across playlist refreshes, while `/dvr` rewrites only
    # these live media byte-range requests. Do not remove this just because the
    # writer also patches mfhd/tfdt at commit time: the writer patch and this
    # window-relative live rewrite solve different parts of the playback problem.
    PlaylistEntries.build(config, camera_name, entries,
      self_initializing_fmp4_timeline: :continuous,
      self_initializing_fmp4_base_us: base_time_us,
      self_initializing_fmp4_frag_seq: fragment_sequence,
      self_initializing_fmp4_hls_session: Keyword.get(opts, :live_hls_session),
      self_initializing_fmp4_rewrite_query: true
    )
  end

  defp hls_passthrough_playlist?([_ | _] = entries) do
    Enum.all?(entries, fn entry ->
      Map.get(entry, :layout) == :hls_passthrough or Map.get(entry, "layout") == :hls_passthrough or
        Map.get(entry, "layout") == "hls_passthrough"
    end)
  end

  defp hls_passthrough_playlist?(_entries), do: false

  defp live_playlist_builder_opts(true), do: [native_builder: &elixir_hls_playlist_builder/4]
  defp live_playlist_builder_opts(false), do: []

  defp elixir_hls_playlist_builder(entries, mode, segment_duration, media_sequence) do
    {:ok, PlaylistBuilder.build_entries(entries, mode, segment_duration, media_sequence)}
  end

  defp live_hls_fallback_base_time_us(media_sequence, segment_duration)
       when is_integer(media_sequence) and media_sequence > 0 and is_number(segment_duration) and
              segment_duration > 0 do
    segment_duration
    |> Kernel.*(media_sequence)
    |> Kernel.*(1_000_000)
    |> round()
  end

  defp live_hls_fallback_base_time_us(_media_sequence, _segment_duration), do: 0

  defp overlay_live_entries(
         %{entries: entries, total_count: total_count},
         state,
         window
       ) do
    hot_entries =
      state.entries_array
      |> take_last_entries(state.total_count, window)
      |> hydrate_entries(state)

    hot_missing_count = snapshot_hot_missing_count(hot_entries, entries, total_count, state)

    %{
      entries: merge_reply_entries(entries, hot_entries) |> take_recent_entries(window),
      total_count: total_count + hot_missing_count
    }
  end

  defp overlay_live_entries(
         %{entries: entries, total_count: total_count},
         state,
         window,
         config,
         opts
       ) do
    hot_all_entries =
      state.entries_array
      |> entries_array_to_list()
      |> hydrate_entries(state)

    hot_entries =
      state.entries_array
      |> take_last_entries(state.total_count, window)
      |> hydrate_entries(state)

    hot_missing_count =
      count_hot_entries_missing_from_catalog(hot_all_entries, entries, state, config, opts)

    %{
      entries: merge_reply_entries(entries, hot_entries) |> take_recent_entries(window),
      total_count: total_count + hot_missing_count
    }
  end

  defp overlay_range_entries(entries, state, from_unix, to_unix) do
    hot_entries =
      state.entries_array
      |> entries_in_range(state.total_count, from_unix, to_unix)
      |> hydrate_entries(state)

    merge_reply_entries(entries, hot_entries)
  end

  defp overlay_ranges(ranges, %{total_count: 0}), do: ranges

  defp overlay_ranges(ranges, state) do
    RangeBuilder.merge(ranges, state.ranges, state.segment_duration)
  end

  defp count_missing_entries(entries, existing_entries) do
    existing_identities = MapSet.new(existing_entries, &reply_entry_identity/1)
    Enum.count(entries, &(not MapSet.member?(existing_identities, reply_entry_identity(&1))))
  end

  defp snapshot_hot_missing_count([], _entries, _total_count, _state), do: 0

  defp snapshot_hot_missing_count(_hot_entries, [], total_count, %{total_count: hot_total_count})
       when is_integer(total_count) and is_integer(hot_total_count) and
              total_count >= hot_total_count do
    0
  end

  defp snapshot_hot_missing_count(hot_entries, entries, _total_count, _state) do
    count_missing_entries(hot_entries, entries)
  end

  defp count_hot_entries_missing_from_catalog([], _visible_entries, _state, _config, _opts), do: 0

  defp count_hot_entries_missing_from_catalog(
         hot_entries,
         visible_entries,
         state,
         %Config{} = config,
         opts
       ) do
    cond do
      catalog_latest_covers_hot_entries?(hot_entries, state, config, opts) ->
        0

      true ->
        case catalog_entries_for_hot_overlay(hot_entries, state, config, opts) do
          {:ok, catalog_entries} ->
            count_missing_entries(
              hot_entries,
              merge_reply_entries(visible_entries, catalog_entries)
            )

          :error ->
            count_missing_entries(hot_entries, visible_entries)
        end
    end
  end

  defp count_hot_entries_missing_from_catalog(
         hot_entries,
         visible_entries,
         _state,
         _config,
         _opts
       ) do
    count_missing_entries(hot_entries, visible_entries)
  end

  defp catalog_entries_for_hot_overlay(hot_entries, state, %Config{} = config, opts) do
    with {:ok, from_unix, to_unix} <- hot_entries_range(hot_entries, state.segment_duration) do
      entries =
        CatalogReader.entries_in_range(
          config,
          state.camera.name,
          from_unix,
          to_unix,
          opts
        )

      {:ok, entries}
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp catalog_latest_covers_hot_entries?(hot_entries, state, %Config{} = config, opts) do
    with hot_latest_ms when is_integer(hot_latest_ms) <- hot_latest_unix_ms(hot_entries),
         catalog_latest_ms when is_integer(catalog_latest_ms) <-
           catalog_latest_unix_ms(config, state.camera.name, opts) do
      catalog_latest_ms >= hot_latest_ms
    else
      _other -> false
    end
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  defp catalog_latest_unix_ms(config, camera_name, opts) do
    case CatalogReader.latest_summary_entry(config, camera_name, opts) do
      %{unix_ms: unix_ms} when is_integer(unix_ms) ->
        unix_ms

      %{unix: unix} when is_integer(unix) ->
        unix * 1_000

      _other ->
        nil
    end
  end

  defp hot_latest_unix_ms(entries) do
    entries
    |> Enum.map(fn entry ->
      Map.get(entry, :unix_ms, Map.get(entry, :unix) && entry.unix * 1_000)
    end)
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> nil end)
  end

  defp hot_entries_range(entries, segment_duration) do
    ranges =
      entries
      |> Enum.flat_map(fn entry ->
        case Map.get(entry, :unix) do
          unix when is_integer(unix) and unix >= 0 ->
            duration = hot_entry_duration(entry, segment_duration)
            [{unix, unix + duration + 1}]

          _other ->
            []
        end
      end)

    case ranges do
      [] ->
        :error

      _non_empty ->
        {from_unix, _from_to} = Enum.min_by(ranges, &elem(&1, 0))
        {_to_from, to_unix} = Enum.max_by(ranges, &elem(&1, 1))
        {:ok, max(from_unix - 1, 0), max(to_unix, from_unix + 1)}
    end
  end

  defp hot_entry_duration(entry, fallback_duration) do
    case Map.get(entry, :duration) do
      duration when is_number(duration) and duration > 0 ->
        max(1, ceil(duration))

      _other when is_number(fallback_duration) and fallback_duration > 0 ->
        max(1, ceil(fallback_duration))

      _other ->
        1
    end
  end

  defp merge_reply_entries(entries, []), do: entries
  defp merge_reply_entries([], entries), do: Enum.sort_by(entries, &reply_entry_sort_key/1)

  defp merge_reply_entries(entries, hot_entries) do
    entries
    |> Kernel.++(hot_entries)
    |> Enum.reverse()
    |> Enum.uniq_by(&reply_entry_identity/1)
    |> Enum.sort_by(&reply_entry_sort_key/1)
  end

  defp take_recent_entries(_entries, 0), do: []

  defp take_recent_entries(entries, window) do
    entries
    |> Enum.reverse()
    |> Enum.take(window)
    |> Enum.reverse()
  end

  defp assign_live_media_sequence(state, [], total_count) do
    media_sequence = max(total_count, 0)
    next_sequence = max(Map.get(state, :live_sequence_next, 0), media_sequence)

    {media_sequence,
     %{
       state
       | live_sequence_by_identity: %{},
         live_sequence_next: next_sequence,
         live_hls_timeline_by_identity: %{},
         live_hls_timeline_sessions: %{}
     }}
  end

  defp assign_live_media_sequence(state, entries, total_count) do
    previous_sequences = Map.get(state, :live_sequence_by_identity, %{})
    fallback_sequence = max(total_count - length(entries), 0)

    media_sequence =
      case first_known_live_sequence(entries, previous_sequences) do
        {sequence, index} -> sequence - index
        nil -> max(fallback_sequence, Map.get(state, :live_sequence_next, 0))
      end
      |> max(0)

    next_sequences =
      entries
      |> Enum.with_index()
      |> Map.new(fn {entry, index} -> {reply_entry_identity(entry), media_sequence + index} end)

    next_sequence =
      next_sequences
      |> Map.values()
      |> Enum.max(fn -> media_sequence end)
      |> Kernel.+(1)
      |> max(Map.get(state, :live_sequence_next, 0))

    {media_sequence,
     %{state | live_sequence_by_identity: next_sequences, live_sequence_next: next_sequence}}
  end

  defp assign_live_hls_timeline(state, entries, opts) do
    state = prune_live_hls_timeline_sessions(state)
    session_id = Keyword.get(opts, :live_hls_session)
    previous_timeline = live_hls_previous_timeline(state, session_id)

    {base_time_us, fragment_sequence} =
      case first_known_live_hls_timeline(entries, previous_timeline) do
        {%{base_time_us: known_base_time_us, fragment_sequence: known_fragment_sequence}, index} ->
          prefix = Enum.take(entries, index)

          {
            max(
              known_base_time_us - live_hls_entries_duration_us(prefix, state.segment_duration),
              0
            ),
            max(known_fragment_sequence - live_hls_entries_fragment_count(prefix), 0)
          }

        nil ->
          {0, 0}
      end

    {base_time_us, fragment_sequence, state}
  end

  defp live_hls_previous_timeline(state, nil) do
    Map.get(state, :live_hls_timeline_by_identity, %{})
  end

  defp live_hls_previous_timeline(state, session_id) when is_binary(session_id) do
    case Map.get(Map.get(state, :live_hls_timeline_sessions, %{}), session_id) do
      %{timeline: timeline} when is_map(timeline) -> timeline
      _other -> %{}
    end
  end

  defp first_known_live_hls_timeline(entries, previous_timeline) do
    entries
    |> Enum.with_index()
    |> Enum.find_value(fn {entry, index} ->
      case Map.fetch(previous_timeline, reply_entry_identity(entry)) do
        {:ok, timeline} -> {timeline, index}
        :error -> nil
      end
    end)
  end

  defp remember_live_hls_timeline(state, playlist_entries, base_time_us, fragment_sequence, opts) do
    {entries, _next} =
      Enum.map_reduce(playlist_entries, {base_time_us, fragment_sequence}, fn entry,
                                                                              {entry_base_time_us,
                                                                               entry_fragment_sequence} ->
        timeline = %{
          base_time_us: entry_base_time_us,
          fragment_sequence: entry_fragment_sequence
        }

        next = {
          entry_base_time_us + live_hls_entry_duration_us(entry, state.segment_duration),
          entry_fragment_sequence + live_hls_entry_fragment_count(entry)
        }

        {{reply_entry_identity(entry), timeline}, next}
      end)

    timeline = Map.new(entries)

    case Keyword.get(opts, :live_hls_session) do
      session_id when is_binary(session_id) ->
        state = prune_live_hls_timeline_sessions(state)

        sessions =
          state
          |> Map.get(:live_hls_timeline_sessions, %{})
          |> Map.put(session_id, %{
            timeline: timeline,
            updated_at_ms: System.monotonic_time(:millisecond)
          })
          |> trim_live_hls_timeline_sessions()

        Map.put(state, :live_hls_timeline_sessions, sessions)

      _other ->
        %{state | live_hls_timeline_by_identity: timeline}
    end
  end

  defp prune_live_hls_timeline_sessions(state) do
    now_ms = System.monotonic_time(:millisecond)

    sessions =
      state
      |> Map.get(:live_hls_timeline_sessions, %{})
      |> Enum.reject(fn {_session_id, session} ->
        updated_at_ms = Map.get(session, :updated_at_ms, 0)
        now_ms - updated_at_ms > @live_hls_timeline_session_ttl_ms
      end)
      |> Map.new()
      |> trim_live_hls_timeline_sessions()

    Map.put(state, :live_hls_timeline_sessions, sessions)
  end

  defp trim_live_hls_timeline_sessions(sessions)
       when is_map(sessions) and map_size(sessions) <= @live_hls_timeline_max_sessions do
    sessions
  end

  defp trim_live_hls_timeline_sessions(sessions) when is_map(sessions) do
    sessions
    |> Enum.sort_by(fn {_session_id, session} -> Map.get(session, :updated_at_ms, 0) end, :desc)
    |> Enum.take(@live_hls_timeline_max_sessions)
    |> Map.new()
  end

  defp live_hls_entries_duration_us(entries, segment_duration) do
    Enum.reduce(entries, 0, fn entry, acc ->
      acc + live_hls_entry_duration_us(entry, segment_duration)
    end)
  end

  defp live_hls_entry_duration_us(entry, segment_duration) do
    duration =
      case Map.get(entry, :duration) do
        value when is_number(value) and value > 0 -> value
        _other -> segment_duration
      end

    duration
    |> Kernel.*(1_000_000)
    |> round()
    |> max(0)
  end

  defp live_hls_entries_fragment_count(entries) do
    Enum.reduce(entries, 0, fn entry, acc ->
      acc + live_hls_entry_fragment_count(entry)
    end)
  end

  defp live_hls_entry_fragment_count(%{fragment_count: fragment_count})
       when is_integer(fragment_count) and fragment_count > 0 do
    fragment_count
  end

  defp live_hls_entry_fragment_count(_entry), do: 1

  defp first_known_live_sequence(entries, previous_sequences) do
    entries
    |> Enum.with_index()
    |> Enum.find_value(fn {entry, index} ->
      case Map.fetch(previous_sequences, reply_entry_identity(entry)) do
        {:ok, sequence} -> {sequence, index}
        :error -> nil
      end
    end)
  end

  defp reply_entry_identity(%{relative: relative}) when is_binary(relative) do
    {:relative, relative}
  end

  defp reply_entry_identity(entry) do
    {
      Map.get(entry, :volume_id),
      Map.get(entry, :unix_ms, Map.get(entry, :unix) && Map.get(entry, :unix) * 1_000)
    }
  end

  defp reply_entry_sort_key(entry), do: StorageLayout.entry_sort_key(entry)

  defp newer_entry(entry, nil), do: entry

  defp newer_entry(left, right) do
    if StorageLayout.entry_sort_key(right) >= StorageLayout.entry_sort_key(left),
      do: right,
      else: left
  end

  defp explicit_storage_config do
    case Store.get() do
      %Config{storage: %Config.Storage{}} = config ->
        if catalog_storage_mode?(config), do: {:ok, config}, else: :error

      _config ->
        :error
    end
  end

  defp catalog_storage_mode?(%Config{storage: %Config.Storage{}}), do: true

  defp catalog_storage_mode?(_config), do: false

  defp start_reconciliation(state, reason) do
    state = rotate_recent_hours(state)
    parent = self()
    camera_name = state.camera.name
    camera_path = state.camera_path
    hour_metadata = state.hour_metadata

    Task.start(fn ->
      Process.flag(:priority, :low)
      metadata = %{camera: camera_name, path: camera_path}

      queue =
        ReconciliationProfiler.span(:queue, metadata, fn ->
          Profiling.span(
            "dvr.segment_index.reconciliation_queue",
            metadata,
            fn -> perform_serial_reconciliation_queue(camera_name, camera_path, hour_metadata) end
          )
        end)

      send_segment_index_message(
        parent,
        camera_name,
        {:reconciliation_queue_complete, reason, queue}
      )
    end)

    %{
      state
      | reconciliation_in_progress: true,
        reconcile_queue: [],
        reconcile_current: :queue,
        reconcile_reason: reason
    }
  end

  defp perform_serial_reconciliation_queue(camera_name, camera_path, hour_metadata) do
    :global.trans(
      {__MODULE__, :reconcile_work},
      fn ->
        Profiling.span(
          "dvr.segment_index.reconciliation_queue_serial",
          %{camera: camera_name, path: camera_path},
          fn -> reconciliation_queue(camera_path, hour_metadata) end
        )
      end,
      [node()],
      :infinity
    )
  end

  defp start_reconciliation_for_hour(state, hour_key, reason) do
    start_reconciliation_for_hours(state, [hour_key], reason)
  end

  defp start_reconciliation_for_hours(state, hour_keys, reason) do
    state = rotate_recent_hours(state)

    queue =
      hour_keys
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.map(&reconcile_work_for_hour(state.camera_path, &1))

    start_reconciliation_with_queue(state, queue, reason)
  end

  defp reconcile_work_for_hour(camera_path, hour_key) do
    case StorageLayout.hour_dir_for_key(camera_path, hour_key,
           source: :segment_index_reconcile_hour_dir
         ) do
      {:ok, hour_dir} -> {:scan, hour_dir}
      :error -> {:missing, hour_key}
    end
  end

  defp start_reconciliation_with_queue(state, queue, reason) do
    case queue do
      [] ->
        base_state =
          state
          |> Map.merge(%{
            reconciliation_in_progress: false,
            reconcile_queue: [],
            reconcile_current: nil,
            last_full_refresh_ms: System.monotonic_time(:millisecond),
            reconcile_reason: nil
          })
          |> apply_pending_retention_deletes()

        if base_state.archive_change_pending do
          base_state
          |> clear_archive_change()
          |> start_reconciliation(pending_archive_change_reason(base_state))
        else
          next_state = base_state
          schedule_next_refresh(next_state)
          next_state
        end

      _work ->
        work_summary = reconciliation_work_summary(queue)

        EventLogStore.append(
          :info,
          "Segment index reconciliation started: #{state.camera.name}; reason=#{reason}; work=#{work_summary}",
          %{
            source: "segment_index",
            event: "segment_index_reconcile_started",
            camera: state.camera.name,
            workItems: length(queue),
            reason: reason,
            work: work_summary,
            scanHours: scan_work_hours(queue),
            missingHours: missing_work_hours(queue)
          }
        )

        send_segment_index_message(state, :reconcile_tick)

        %{
          state
          | reconciliation_in_progress: true,
            reconcile_queue: queue,
            reconcile_current: nil,
            reconcile_reason: reason
        }
    end
  end

  defp maybe_log_refresh_complete(next_state, previous_state, :full) do
    if next_state.total_count > 0 and next_state.total_count != previous_state.total_count do
      EventLogStore.append(
        :info,
        "Segment index full refresh completed: #{next_state.camera.name}",
        %{
          source: "segment_index",
          event: "segment_index_full_refresh_completed",
          camera: next_state.camera.name,
          segments: next_state.total_count
        }
      )
    end

    next_state
  end

  defp maybe_log_refresh_complete(next_state, _previous_state, _refresh_type), do: next_state

  defp log_archive_changed(state, state_text, reason) do
    reason_text = archive_change_reason(reason)

    EventLogStore.append(
      :info,
      "Archive changed for #{state.camera.name}; reason=#{reason_text}; #{state_text}",
      %{
        source: "segment_index",
        event: "archive_changed",
        camera: state.camera.name,
        state: state_text,
        reason: reason_text
      }
    )
  end

  defp queue_archive_change(state, reason) do
    reason_text = archive_change_reason(reason)

    reasons =
      [reason_text | state.archive_change_reasons]
      |> Enum.uniq()
      |> Enum.take(20)

    %{state | archive_change_pending: true, archive_change_reasons: reasons}
  end

  defp clear_archive_change(state) do
    %{state | archive_change_pending: false, archive_change_reasons: []}
  end

  defp apply_archive_change_reason(state, :runtime_start) do
    %{state | runtime_active: true}
  end

  defp apply_archive_change_reason(state, _reason), do: state

  defp pending_archive_change_reason(state) do
    case state.archive_change_reasons do
      [] -> "queued archive change"
      reasons -> "queued archive change: #{reasons |> Enum.reverse() |> Enum.join(", ")}"
    end
  end

  defp archive_change_reason(:runtime_start), do: "runtime start; ensure archive state"
  defp archive_change_reason(:retention_deleted), do: "retention cleanup deleted archive data"

  defp archive_change_reason(:external), do: "external archive change notification"
  defp archive_change_reason(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp archive_change_reason(reason) when is_binary(reason), do: reason
  defp archive_change_reason(reason), do: inspect(reason)

  defp empty_retention_delete do
    %{hour_keys: MapSet.new(), segment_paths: MapSet.new()}
  end

  defp normalize_retention_delete(details) when is_map(details) do
    %{
      hour_keys:
        details
        |> first_present([:hour_keys, :hourKeys, "hour_keys", "hourKeys"])
        |> normalize_hour_key_set(),
      segment_paths:
        details
        |> first_present([:segment_paths, :segmentPaths, "segment_paths", "segmentPaths"])
        |> normalize_binary_set()
    }
  end

  defp normalize_retention_delete(_details), do: empty_retention_delete()

  defp first_present(map, keys) do
    Enum.find_value(keys, fn key ->
      case Map.fetch(map, key) do
        {:ok, value} -> {:present, value}
        :error -> nil
      end
    end)
    |> case do
      {:present, value} -> value
      nil -> []
    end
  end

  defp normalize_hour_key_set(value) do
    value
    |> normalize_list()
    |> Enum.filter(&StorageLayout.valid_hour_key?/1)
    |> MapSet.new()
  end

  defp normalize_binary_set(value) do
    value
    |> normalize_list()
    |> Enum.filter(&is_binary/1)
    |> MapSet.new()
  end

  defp normalize_list(%MapSet{} = set), do: MapSet.to_list(set)
  defp normalize_list(list) when is_list(list), do: list
  defp normalize_list(value) when is_binary(value), do: [value]
  defp normalize_list(_value), do: []

  defp retention_delete_empty?(%{hour_keys: hour_keys, segment_paths: segment_paths}) do
    MapSet.size(hour_keys) == 0 and MapSet.size(segment_paths) == 0
  end

  defp queue_retention_delete(state, details) do
    pending = Map.get(state, :pending_retention_delete, empty_retention_delete())

    %{
      state
      | pending_retention_delete: %{
          hour_keys: MapSet.union(pending.hour_keys, details.hour_keys),
          segment_paths: MapSet.union(pending.segment_paths, details.segment_paths)
        }
    }
  end

  defp apply_pending_retention_deletes(state) do
    details = Map.get(state, :pending_retention_delete, empty_retention_delete())

    state
    |> Map.put(:pending_retention_delete, empty_retention_delete())
    |> apply_retention_delete(details)
  end

  defp apply_retention_delete(state, details) do
    details = normalize_retention_delete(details)

    if retention_delete_empty?(details) do
      state
    else
      segment_refs = retention_segment_refs(state.camera_path, details.segment_paths)
      segment_relatives = segment_refs |> Enum.map(& &1.relative) |> MapSet.new()
      segment_hour_keys = segment_refs |> Enum.map(& &1.hour_key) |> MapSet.new()
      hour_keys = details.hour_keys

      pending_segment_paths =
        drop_retention_deleted_pending_segments(state, hour_keys, segment_relatives)

      metadata_before = state.hour_metadata
      state = %{state | pending_segment_paths: pending_segment_paths}

      {next_state, removed_count} =
        case apply_retention_prefix_delete(state, hour_keys, segment_relatives) do
          {:ok, next_state, removed_count} ->
            {next_state, removed_count}

          :fallback ->
            apply_retention_rebuild_delete(state, hour_keys, segment_relatives)
        end

      next_state = update_retention_hour_metadata(next_state, hour_keys, segment_hour_keys)
      metadata_changed? = metadata_before != next_state.hour_metadata

      if removed_count > 0 or metadata_changed? do
        EventLogStore.append(
          :info,
          "Segment index applied retention cleanup: #{state.camera.name}",
          %{
            source: "segment_index",
            event: "segment_index_retention_delete_applied",
            camera: state.camera.name,
            removedSegments: removed_count,
            deletedHourCount: MapSet.size(hour_keys),
            deletedSegmentCount: MapSet.size(segment_relatives)
          }
        )

        next_state
      else
        next_state
      end
    end
  end

  defp apply_retention_rebuild_delete(state, hour_keys, segment_relatives) do
    before_entries = entries_array_to_list(state.entries_array)

    after_entries =
      Enum.reject(before_entries, &retention_deleted_entry?(&1, hour_keys, segment_relatives))

    removed_count = length(before_entries) - length(after_entries)

    next_state =
      if removed_count > 0 do
        before_entries
        |> Enum.filter(&retention_deleted_entry?(&1, hour_keys, segment_relatives))
        |> release_live_buffer_payload_refs()

        state
        |> rebuild_from_entries(after_entries)
        |> maybe_rebuild_native_resource()
      else
        state
      end

    {next_state, removed_count}
  end

  defp apply_retention_prefix_delete(state, hour_keys, segment_relatives) do
    cond do
      MapSet.size(hour_keys) > 0 ->
        :fallback

      MapSet.size(segment_relatives) == 0 ->
        {:ok, state, 0}

      true ->
        state = sync_recent_hour_entries(state)

        {deleted_entries, seen_relatives} =
          retention_prefix_deleted_entries(state, segment_relatives)

        removed_count = length(deleted_entries)

        cond do
          removed_count == 0 ->
            :fallback

          not MapSet.subset?(segment_relatives, seen_relatives) ->
            :fallback

          not historical_prefix_delete?(state, deleted_entries) ->
            :fallback

          true ->
            release_live_buffer_payload_refs(deleted_entries)
            {:ok, drop_retention_prefix_entries(state, removed_count), removed_count}
        end
    end
  end

  defp retention_prefix_deleted_entries(state, segment_relatives) do
    do_retention_prefix_deleted_entries(
      state.entries_array,
      state.total_count,
      0,
      segment_relatives,
      [],
      MapSet.new()
    )
  end

  defp do_retention_prefix_deleted_entries(
         _entries_array,
         total_count,
         index,
         _segment_relatives,
         deleted_entries,
         seen_relatives
       )
       when index >= total_count do
    {Enum.reverse(deleted_entries), seen_relatives}
  end

  defp do_retention_prefix_deleted_entries(
         entries_array,
         total_count,
         index,
         segment_relatives,
         deleted_entries,
         seen_relatives
       ) do
    entry = array_get(entries_array, index)
    relative = Map.get(entry, :relative)

    if is_binary(relative) and MapSet.member?(segment_relatives, relative) do
      do_retention_prefix_deleted_entries(
        entries_array,
        total_count,
        index + 1,
        segment_relatives,
        [entry | deleted_entries],
        MapSet.put(seen_relatives, relative)
      )
    else
      {Enum.reverse(deleted_entries), seen_relatives}
    end
  end

  defp historical_prefix_delete?(_state, []), do: true

  defp historical_prefix_delete?(state, deleted_entries) do
    recent_hour_keys = MapSet.new(state.recent_hour_keys)
    deleted_count = length(deleted_entries)
    historical_prefix = Enum.take(state.historical_entries, deleted_count)

    prefix_matches? =
      historical_prefix
      |> Enum.zip(deleted_entries)
      |> Enum.all?(fn {left, right} -> same_entry_identity?(left, right) end)

    length(historical_prefix) == deleted_count and
      Enum.all?(deleted_entries, fn entry ->
        not MapSet.member?(recent_hour_keys, entry_hour_key(entry))
      end) and
      prefix_matches?
  end

  defp drop_retention_prefix_entries(state, removed_count) do
    total_count = state.total_count - removed_count
    historical_entries = Enum.drop(state.historical_entries, removed_count)

    historical_ranges =
      drop_historical_ranges_prefix(
        state.historical_ranges,
        historical_entries,
        state.segment_duration
      )

    recent_entries = flatten_hour_entries(state.recent_hour_entries)

    %{
      state
      | historical_entries: historical_entries,
        historical_ranges: historical_ranges,
        recent_hour_entries_dirty: false,
        entries_array:
          drop_entries_array_prefix(state.entries_array, state.total_count, removed_count),
        total_count: total_count,
        latest_entry: latest_entry(historical_entries, recent_entries),
        ranges: merge_ranges(historical_ranges, recent_entries, state.segment_duration)
    }
    |> maybe_rebuild_native_resource()
  end

  defp drop_entries_array_prefix(entries_array, _total_count, removed_count)
       when removed_count <= 0 do
    entries_array
  end

  defp drop_entries_array_prefix(_entries_array, total_count, removed_count)
       when removed_count >= total_count do
    :array.new()
  end

  defp drop_entries_array_prefix(entries_array, total_count, removed_count) do
    next_total_count = total_count - removed_count

    0..(next_total_count - 1)
    |> Enum.reduce(entries_array, fn index, acc ->
      array_set(acc, index, array_get(entries_array, index + removed_count))
    end)
    |> array_resize(next_total_count)
  end

  defp drop_historical_ranges_prefix(_ranges, [], _segment_duration), do: nil

  defp drop_historical_ranges_prefix(nil, historical_entries, segment_duration) do
    RangeBuilder.from_entries(historical_entries, segment_duration)
  end

  defp drop_historical_ranges_prefix([], historical_entries, segment_duration) do
    RangeBuilder.from_entries(historical_entries, segment_duration)
  end

  defp drop_historical_ranges_prefix(
         ranges,
         [%{unix: first_unix} | _] = historical_entries,
         segment_duration
       ) do
    case Enum.drop_while(ranges, fn range -> range.from + range.duration <= first_unix end) do
      [] ->
        RangeBuilder.from_entries(historical_entries, segment_duration)

      [%{from: from, duration: duration} = range | rest] ->
        range_end = from + duration

        adjusted_range =
          if first_unix > from and first_unix < range_end do
            %{range | from: first_unix, duration: range_end - first_unix}
          else
            range
          end

        [adjusted_range | rest]
    end
  end

  defp retention_segment_refs(camera_path, segment_paths) do
    segment_paths
    |> Enum.flat_map(fn segment_path ->
      case retention_segment_ref(camera_path, segment_path) do
        nil -> []
        ref -> [ref]
      end
    end)
  end

  defp retention_segment_ref(camera_path, segment_path) when is_binary(segment_path) do
    case retention_segment_relative(camera_path, segment_path) do
      relative when is_binary(relative) ->
        retention_segment_ref_from_relative(relative)

      nil ->
        nil
    end
  end

  defp retention_segment_ref(_camera_path, _segment_path), do: nil

  defp retention_segment_ref_from_relative(relative) do
    case StorageLayout.segment_entry_from_relative(relative) do
      {:ok, %{relative: relative, hour_key: hour_key}} ->
        %{relative: relative, hour_key: hour_key}

      _other ->
        nil
    end
  end

  defp retention_segment_relative(camera_path, segment_path) do
    relative =
      segment_path
      |> Path.expand()
      |> Path.relative_to(Path.expand(camera_path))

    case retention_segment_ref_from_relative(relative) do
      %{relative: relative} ->
        relative

      nil ->
        retention_live_buffer_relative(camera_path, segment_path)
    end
  end

  defp retention_live_buffer_relative(camera_path, segment_path) do
    camera_name = Path.basename(camera_path)

    [
      "/segments/#{camera_name}/",
      "/#{LiveBuffer.disk_root_dir()}/segments/#{camera_name}/"
    ]
    |> Enum.find_value(fn marker ->
      case String.split(segment_path, marker, parts: 2) do
        [_prefix, relative] when relative != "" -> relative
        _other -> nil
      end
    end)
  end

  defp drop_retention_deleted_pending_segments(state, hour_keys, segment_relatives) do
    state.pending_segment_paths
    |> Enum.reject(fn {full_path, _metadata} ->
      case retention_segment_ref(state.camera_path, full_path) do
        nil -> false
        ref -> retention_ref_deleted?(ref, hour_keys, segment_relatives)
      end
    end)
    |> Map.new()
  end

  defp retention_deleted_entry?(entry, hour_keys, segment_relatives) do
    retention_ref_deleted?(
      %{hour_key: entry_hour_key(entry), relative: Map.get(entry, :relative)},
      hour_keys,
      segment_relatives
    )
  end

  defp retention_ref_deleted?(
         %{hour_key: hour_key, relative: relative},
         hour_keys,
         segment_relatives
       ) do
    (is_binary(hour_key) and MapSet.member?(hour_keys, hour_key)) or
      (is_binary(relative) and MapSet.member?(segment_relatives, relative))
  end

  defp update_retention_hour_metadata(state, deleted_hour_keys, segment_hour_keys) do
    deleted_hour_list = MapSet.to_list(deleted_hour_keys)
    metadata_hour_keys = MapSet.difference(segment_hour_keys, deleted_hour_keys)

    hour_metadata =
      state.hour_metadata
      |> Map.drop(deleted_hour_list)
      |> maybe_sync_retention_hour_metadata(state, metadata_hour_keys)

    dirty_keys =
      state.hour_metadata_dirty_keys
      |> MapSet.difference(deleted_hour_keys)
      |> MapSet.difference(metadata_hour_keys)

    %{state | hour_metadata: hour_metadata, hour_metadata_dirty_keys: dirty_keys}
  end

  defp maybe_sync_retention_hour_metadata(
         hour_metadata,
         %{catalog_storage_mode: true},
         _hour_keys
       ),
       do: hour_metadata

  defp maybe_sync_retention_hour_metadata(hour_metadata, state, hour_keys) do
    sync_retention_hour_metadata(hour_metadata, state.camera_path, hour_keys)
  end

  defp sync_retention_hour_metadata(hour_metadata, camera_path, hour_keys) do
    Enum.reduce(hour_keys, hour_metadata, fn hour_key, acc ->
      case hour_metadata_for_key(camera_path, hour_key, :segment_index_retention_hour_metadata) do
        {:ok, metadata} -> Map.put(acc, hour_key, metadata)
        :error -> Map.delete(acc, hour_key)
      end
    end)
  end

  defp reconciliation_queue(camera_path, hour_metadata) do
    hour_dirs = StorageLayout.list_hour_dirs(camera_path)
    current_hour_metadata = Map.new(hour_dirs, &{&1.hour_key, &1.metadata})

    scan_work =
      hour_dirs
      |> Enum.filter(fn %{hour_key: hour_key, metadata: metadata} ->
        Map.get(hour_metadata, hour_key) != metadata
      end)
      |> Enum.map(&{:scan, &1})

    missing_work =
      hour_metadata
      |> Map.keys()
      |> Enum.reject(&Map.has_key?(current_hour_metadata, &1))
      |> Enum.sort()
      |> Enum.map(&{:missing, &1})

    scan_work ++ missing_work
  end

  defp recent_reconciliation_reason(state) do
    recent_keys = recent_hour_keys()
    recent_metadata = recent_hour_metadata(state.camera_path, recent_keys)
    previous_metadata = Map.take(state.hour_metadata, recent_keys)

    if previous_metadata == recent_metadata do
      nil
    else
      reconciliation_metadata_reason(previous_metadata, recent_metadata)
    end
  end

  defp maybe_start_recent_reconciliation(state, reason) do
    if recent_metadata_grace_active?(state, reason) do
      state
    else
      log_recent_reconciliation_needed(state, reason)

      start_reconciliation_for_hours(
        state,
        recent_reconciliation_hours(reason),
        "recent metadata changed: #{reason.summary}"
      )
    end
  end

  defp recent_reconciliation_hours(%{
         added_hours: added_hours,
         changed_hours: changed_hours,
         removed_hours: removed_hours
       }) do
    added_hours ++ changed_hours ++ removed_hours
  end

  defp reconciliation_metadata_reason(previous_metadata, current_metadata) do
    previous_keys = previous_metadata |> Map.keys() |> MapSet.new()
    current_keys = current_metadata |> Map.keys() |> MapSet.new()

    added_hours =
      current_keys
      |> MapSet.difference(previous_keys)
      |> MapSet.to_list()
      |> Enum.sort()

    removed_hours =
      previous_keys
      |> MapSet.difference(current_keys)
      |> MapSet.to_list()
      |> Enum.sort()

    changed_hours =
      previous_keys
      |> MapSet.intersection(current_keys)
      |> MapSet.to_list()
      |> Enum.sort()
      |> Enum.filter(fn hour_key ->
        Map.fetch!(previous_metadata, hour_key) != Map.fetch!(current_metadata, hour_key)
      end)

    %{
      summary:
        metadata_diff_summary(
          previous_metadata,
          current_metadata,
          added_hours,
          removed_hours,
          changed_hours
        ),
      added_hours: added_hours,
      removed_hours: removed_hours,
      changed_hours: changed_hours,
      current_metadata: current_metadata
    }
  end

  defp recent_metadata_grace_active?(
         %{recent_mtime_grace_ms: grace_ms},
         %{
           added_hours: added_hours,
           removed_hours: [],
           changed_hours: [_first_changed | _rest_changed] = changed_hours,
           current_metadata: current_metadata
         }
       )
       when is_integer(grace_ms) and grace_ms > 0 do
    now_ms = System.os_time(:millisecond)
    affected_hours = Enum.uniq(added_hours ++ changed_hours)

    Enum.all?(affected_hours, fn hour_key ->
      current_metadata
      |> Map.get(hour_key)
      |> metadata_mtime_fresh?(now_ms, grace_ms)
    end)
  end

  defp recent_metadata_grace_active?(_state, _reason), do: false

  defp log_recent_reconciliation_needed(state, reason) do
    {level, event, message} =
      if recent_hour_added_only?(reason) do
        {
          :info,
          "segment_index_recent_hour_added",
          "Segment index recent hour appeared; reconciling: #{state.camera.name}; reason=#{reason.summary}"
        }
      else
        {
          :warning,
          "segment_index_recent_reconcile_needed",
          "Segment index recent metadata changed without segment event; reconciling: #{state.camera.name}; reason=#{reason.summary}"
        }
      end

    EventLogStore.append(
      level,
      message,
      %{
        source: "segment_index",
        event: event,
        camera: state.camera.name,
        reason: reason.summary,
        addedHours: reason.added_hours,
        removedHours: reason.removed_hours,
        changedHours: reason.changed_hours
      }
    )
  end

  defp recent_hour_added_only?(%{
         added_hours: [_first | _rest],
         removed_hours: [],
         changed_hours: []
       }) do
    true
  end

  defp recent_hour_added_only?(_reason), do: false

  defp metadata_diff_summary(
         previous_metadata,
         current_metadata,
         added_hours,
         removed_hours,
         changed_hours
       ) do
    [
      diff_part("added", added_hours),
      diff_part("removed", removed_hours),
      changed_diff_part(previous_metadata, current_metadata, changed_hours)
    ]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("; ")
  end

  defp diff_part(_label, []), do: ""

  defp diff_part(label, hours) do
    "#{label} #{limited_join(hours)}"
  end

  defp changed_diff_part(_previous_metadata, _current_metadata, []), do: ""

  defp changed_diff_part(previous_metadata, current_metadata, changed_hours) do
    details =
      changed_hours
      |> Enum.map(fn hour_key ->
        previous = Map.fetch!(previous_metadata, hour_key)
        current = Map.fetch!(current_metadata, hour_key)
        "#{hour_key} (#{metadata_change_summary(previous, current)})"
      end)

    "changed #{limited_join(details)}"
  end

  defp metadata_change_summary(previous, current) do
    [
      metadata_size_change(previous, current),
      metadata_mtime_change(previous, current)
    ]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join(", ")
  end

  defp metadata_size_change(%{size: size}, %{size: size}), do: ""

  defp metadata_size_change(previous, current) do
    "size #{Map.get(previous, :size, "-")} -> #{Map.get(current, :size, "-")}"
  end

  defp metadata_mtime_change(%{mtime: mtime}, %{mtime: mtime}), do: ""

  defp metadata_mtime_change(previous, current) do
    "mtime #{format_mtime(Map.get(previous, :mtime))} -> #{format_mtime(Map.get(current, :mtime))}"
  end

  defp metadata_mtime_fresh?(%{mtime: mtime}, now_ms, grace_ms) do
    case mtime_to_unix_ms(mtime) do
      mtime_ms when is_integer(mtime_ms) -> now_ms - mtime_ms <= grace_ms
      nil -> false
    end
  end

  defp metadata_mtime_fresh?(_metadata, _now_ms, _grace_ms), do: false

  defp mtime_to_unix_ms({{year, month, day}, {hour, minute, second}}) do
    with {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, minute, second),
         {:ok, datetime} <- DateTime.from_naive(naive, "Etc/UTC") do
      DateTime.to_unix(datetime, :millisecond)
    else
      _other -> nil
    end
  end

  defp mtime_to_unix_ms(_value), do: nil

  defp format_mtime({{year, month, day}, {hour, minute, second}}) do
    "#{pad_int(year, 4)}-#{pad_int(month)}-#{pad_int(day)} #{pad_int(hour)}:#{pad_int(minute)}:#{pad_int(second)}"
  end

  defp format_mtime(value), do: inspect(value)

  defp pad_int(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end

  defp limited_join(items, limit \\ 4) do
    shown = Enum.take(items, limit)
    suffix = if length(items) > limit, do: ", +#{length(items) - limit} more", else: ""
    Enum.join(shown, ", ") <> suffix
  end

  defp reconcile_work_metadata(camera_name, {:scan, %{hour_key: hour_key, path: path}}) do
    %{camera: camera_name, mode: "scan", hour: hour_key, path: path}
  end

  defp reconcile_work_metadata(camera_name, {:missing, hour_key}) do
    %{camera: camera_name, mode: "missing", hour: hour_key}
  end

  defp reconcile_work_stage({:scan, _hour_dir}), do: :work_scan
  defp reconcile_work_stage({:missing, _hour_key}), do: :work_missing

  defp reconcile_apply_stage({:scan, _hour_dir}), do: :apply_scan
  defp reconcile_apply_stage({:missing, _hour_key}), do: :apply_missing

  defp reconciliation_work_summary(queue) do
    scan_hours = scan_work_hours(queue)
    missing_hours = missing_work_hours(queue)

    [
      work_part("scan", scan_hours),
      work_part("missing", missing_hours)
    ]
    |> Enum.reject(&(&1 == ""))
    |> Enum.join("; ")
  end

  defp work_part(_label, []), do: ""

  defp work_part(label, hours) do
    "#{label} #{length(hours)} hour(s): #{limited_join(hours)}"
  end

  defp scan_work_hours(queue) do
    queue
    |> Enum.flat_map(fn
      {:scan, %{hour_key: hour_key}} -> [hour_key]
      _other -> []
    end)
    |> Enum.sort()
  end

  defp missing_work_hours(queue) do
    queue
    |> Enum.flat_map(fn
      {:missing, hour_key} -> [hour_key]
      _other -> []
    end)
    |> Enum.sort()
  end

  defp reconcile_reason_suffix(nil), do: ""
  defp reconcile_reason_suffix(""), do: ""
  defp reconcile_reason_suffix(reason), do: "; reason=#{reason}"

  defp perform_serial_reconcile_work(camera_name, camera_path, work) do
    :global.trans(
      {__MODULE__, :reconcile_work},
      fn -> perform_reconcile_work(camera_name, camera_path, work) end,
      [node()],
      :infinity
    )
  end

  defp perform_reconcile_work(camera_name, camera_path, {:scan, hour_dir}) do
    entries = scan_hour_entries(camera_name, camera_path, hour_dir.hour_key, hour_dir.path)

    {:ok, hour_dir.hour_key, entries, hour_dir.metadata}
  end

  defp perform_reconcile_work(_camera_name, _camera_path, {:missing, hour_key}) do
    {:missing, hour_key}
  end

  defp apply_reconcile_result_profiled(state, work, result) do
    ReconciliationProfiler.span(
      reconcile_apply_stage(work),
      reconcile_work_metadata(state.camera.name, work),
      fn -> apply_reconcile_result(state, work, result) end
    )
  end

  defp apply_reconcile_result(state, _work, {:ok, hour_key, entries, metadata}) do
    state
    |> replace_hour_entries(hour_key, entries)
    |> Map.update!(:hour_metadata, &Map.put(&1, hour_key, metadata))
    |> Map.update!(:hour_metadata_dirty_keys, &MapSet.delete(&1, hour_key))
  end

  defp apply_reconcile_result(state, _work, {:missing, hour_key}) do
    state
    |> replace_hour_entries(hour_key, [])
    |> Map.update!(:hour_metadata, &Map.delete(&1, hour_key))
    |> Map.update!(:hour_metadata_dirty_keys, &MapSet.delete(&1, hour_key))
  end

  defp apply_reconcile_result(state, _work, _unexpected), do: state

  defp refresh_context(state) do
    %{
      camera_name: state.camera.name,
      camera_path: state.camera_path,
      segment_duration: state.segment_duration,
      full_refresh_interval_ms: state.full_refresh_interval_ms,
      last_full_refresh_ms: state.last_full_refresh_ms
    }
  end

  defp full_refresh_due?(%{last_full_refresh_ms: 0}, _now_ms), do: true

  defp full_refresh_due?(state, now_ms) do
    now_ms - state.last_full_refresh_ms >= state.full_refresh_interval_ms
  end

  defp perform_full_refresh(context, now_ms) do
    recent_hour_keys = recent_hour_keys()

    hour_entries =
      scan_all_hour_entries(context.camera_name, context.camera_path)

    {recent_hour_entries, historical_hour_entries} =
      Profiling.span(
        "dvr.segment_index.split_hour_entries",
        %{camera: context.camera_name, recent_hour_count: length(recent_hour_keys)},
        fn -> split_hour_entries(hour_entries, recent_hour_keys) end
      )

    historical_entries =
      Profiling.span(
        "dvr.segment_index.flatten_historical_entries",
        %{camera: context.camera_name},
        fn ->
          flatten_hour_entries(historical_hour_entries)
        end
      )

    historical_ranges =
      Profiling.span(
        "dvr.segment_index.build_historical_ranges",
        fn ->
          %{
            camera: context.camera_name,
            historical_entries_count: length(historical_entries)
          }
        end,
        fn -> RangeBuilder.from_entries(historical_entries, context.segment_duration) end
      )

    {:full,
     %{
       historical_entries: historical_entries,
       historical_ranges: historical_ranges,
       recent_hour_entries: recent_hour_entries,
       recent_hour_keys: recent_hour_keys,
       last_full_refresh_ms: now_ms
     }}
  end

  defp perform_incremental_refresh(context, now_ms) do
    recent_hour_keys = recent_hour_keys()

    recent_hour_entries =
      scan_recent_hour_entries(context.camera_name, context.camera_path, recent_hour_keys)

    {:incremental,
     %{
       recent_hour_entries: recent_hour_entries,
       recent_hour_keys: recent_hour_keys,
       refreshed_at_ms: now_ms
     }}
  end

  defp apply_full_refresh(state, data) do
    state = sync_recent_hour_entries(state)
    recent_hour_entries = merge_refresh_recent_hour_entries(data.recent_hour_entries, state)

    combined =
      Profiling.span(
        "dvr.segment_index.apply_full_refresh",
        fn ->
          %{
            camera: state.camera.name,
            historical_entries_count: length(data.historical_entries),
            recent_hour_count: map_size(recent_hour_entries)
          }
        end,
        fn ->
          combine_entries_and_ranges(
            data.historical_entries,
            data.historical_ranges,
            recent_hour_entries,
            state.segment_duration
          )
        end
      )

    %{
      state
      | historical_ranges: data.historical_ranges,
        historical_entries: data.historical_entries,
        recent_hour_entries: recent_hour_entries,
        recent_hour_entries_dirty: false,
        recent_hour_keys: data.recent_hour_keys,
        hour_metadata: current_hour_metadata(state.camera_path),
        hour_metadata_dirty_keys: MapSet.new(),
        dirty_segment_count: 0,
        entries_array: combined.entries_array,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges,
        last_full_refresh_ms: data.last_full_refresh_ms
    }
    |> maybe_rebuild_native_resource()
  end

  defp apply_incremental_refresh(state, data) do
    state = sync_recent_hour_entries(state)
    recent_hour_entries = merge_refresh_recent_hour_entries(data.recent_hour_entries, state)

    dropped_hour_entries =
      Profiling.span(
        "dvr.segment_index.flatten_dropped_hour_entries",
        %{camera: state.camera.name},
        fn ->
          state.recent_hour_entries
          |> Map.take(state.recent_hour_keys -- data.recent_hour_keys)
          |> flatten_hour_entries()
        end
      )

    historical_entries = merge_sorted_entries(state.historical_entries, dropped_hour_entries)

    historical_ranges =
      Profiling.span(
        "dvr.segment_index.merge_historical_ranges",
        fn ->
          %{
            camera: state.camera.name,
            dropped_entries_count: length(dropped_hour_entries)
          }
        end,
        fn ->
          merge_ranges(state.historical_ranges, dropped_hour_entries, state.segment_duration)
        end
      )

    combined =
      Profiling.span(
        "dvr.segment_index.apply_incremental_refresh",
        fn ->
          %{
            camera: state.camera.name,
            historical_entries_count: length(historical_entries),
            recent_hour_count: map_size(recent_hour_entries)
          }
        end,
        fn ->
          combine_entries_and_ranges(
            historical_entries,
            historical_ranges,
            recent_hour_entries,
            state.segment_duration
          )
        end
      )

    %{
      state
      | historical_ranges: historical_ranges,
        historical_entries: historical_entries,
        recent_hour_entries: recent_hour_entries,
        recent_hour_entries_dirty: false,
        recent_hour_keys: data.recent_hour_keys,
        entries_array: combined.entries_array,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges
    }
    |> maybe_rebuild_native_resource()
  end

  defp merge_refresh_recent_hour_entries(refreshed_entries, state) do
    current_entries = Map.take(state.recent_hour_entries, state.recent_hour_keys)

    Map.merge(refreshed_entries, current_entries, fn _hour_key, refreshed, current ->
      merge_sorted_entries(refreshed, current)
    end)
  end

  defp rebuild_from_entries(state, entries) do
    recent_hour_keys = recent_hour_keys()
    hour_entries = group_entries_by_hour(entries)

    {recent_hour_entries, historical_hour_entries} =
      split_hour_entries(hour_entries, recent_hour_keys)

    historical_entries = flatten_hour_entries(historical_hour_entries)
    historical_ranges = RangeBuilder.from_entries(historical_entries, state.segment_duration)

    combined =
      combine_entries_and_ranges(
        historical_entries,
        historical_ranges,
        recent_hour_entries,
        state.segment_duration
      )

    %{
      state
      | historical_ranges: historical_ranges,
        historical_entries: historical_entries,
        recent_hour_entries: recent_hour_entries,
        recent_hour_entries_dirty: false,
        recent_hour_keys: recent_hour_keys,
        entries_array: combined.entries_array,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges
    }
    |> maybe_rebuild_native_resource()
  end

  defp replace_hour_entries(state, hour_key, entries) do
    state = sync_recent_hour_entries(state)
    entries = canonical_entries(entries)

    if hour_key in state.recent_hour_keys do
      recent_hour_entries = put_hour_entries(state.recent_hour_entries, {hour_key, entries})

      rebuild_recent_entries(
        state,
        state.historical_entries,
        state.historical_ranges,
        recent_hour_entries
      )
    else
      historical_entries =
        state.historical_entries
        |> Enum.reject(&(entry_hour_key(&1) == hour_key))
        |> merge_sorted_entries(entries)

      historical_ranges = RangeBuilder.from_entries(historical_entries, state.segment_duration)

      rebuild_recent_entries(
        state,
        historical_entries,
        historical_ranges,
        state.recent_hour_entries
      )
    end
  end

  defp apply_pending_segment_paths(%{pending_segment_paths: pending_segment_paths} = state) do
    pending_segment_paths
    |> Enum.sort_by(fn {full_path, _metadata} -> full_path end)
    |> Enum.reduce(
      %{state | pending_segment_paths: %{}, segment_apply_scheduled: false},
      fn {full_path, metadata}, acc ->
        apply_segment_path(acc, full_path, metadata)
      end
    )
  end

  defp apply_pending_segment_path_batch(%{pending_segment_paths: pending_segment_paths} = state) do
    {batch, remaining} =
      pending_segment_paths
      |> Enum.sort_by(fn {full_path, _metadata} -> full_path end)
      |> Enum.split(@segment_apply_batch_size)

    Enum.reduce(batch, %{state | pending_segment_paths: Map.new(remaining)}, fn {full_path,
                                                                                 metadata},
                                                                                acc ->
      apply_segment_path(acc, full_path, metadata)
    end)
  end

  defp enqueue_segment_path(state, full_path, metadata) do
    state
    |> put_pending_segment_path(full_path, metadata)
    |> schedule_segment_apply()
  end

  defp put_pending_segment_path(state, full_path, metadata) do
    metadata = segment_metadata(metadata)

    Map.update!(state, :pending_segment_paths, fn pending ->
      Map.update(pending, full_path, metadata, &merge_segment_metadata(&1, metadata))
    end)
  end

  defp merge_segment_metadata(existing, metadata) do
    Map.merge(segment_metadata(existing), segment_metadata(metadata))
  end

  defp schedule_segment_apply(%{segment_apply_scheduled: true} = state), do: state

  defp schedule_segment_apply(state) do
    schedule_segment_apply_message(state, SesameDvr.segment_index_apply_delay_ms())
    %{state | segment_apply_scheduled: true}
  end

  defp schedule_segment_apply_message(state, delay_ms)
       when is_integer(delay_ms) and delay_ms > 0 do
    schedule_segment_index_message(state, :apply_pending_segment_paths, delay_ms)
  end

  defp schedule_segment_apply_message(state, _delay_ms) do
    send_segment_index_message(state, :apply_pending_segment_paths)
  end

  defp defer_segment_apply(%{pending_segment_paths: pending_segment_paths} = state)
       when map_size(pending_segment_paths) > 0 do
    schedule_segment_index_message(state, :apply_pending_segment_paths, 25)
    %{state | segment_apply_scheduled: true}
  end

  defp defer_segment_apply(state), do: %{state | segment_apply_scheduled: false}

  defp segment_apply_reply(%{pending_segment_paths: pending_segment_paths} = state)
       when map_size(pending_segment_paths) > 0 do
    {:noreply, state}
  end

  defp segment_apply_reply(%{catalog_storage_mode: true, runtime_active: true} = state) do
    {:noreply, state}
  end

  defp segment_apply_reply(state) do
    {:noreply, state}
  end

  defp apply_segment_path(state, full_path, metadata) do
    Profiling.span(
      "dvr.segment_index.apply_segment_path",
      %{camera: state.camera.name, path: full_path},
      fn ->
        case segment_entry_from_path(state, full_path, metadata) do
          {:ok, entry} ->
            if valid_segment_entry?(entry, state.camera_path, metadata) do
              entry =
                entry
                |> apply_segment_metadata(state, full_path, metadata)
                |> compact_entry()

              add_segment_entry(state, entry)
            else
              state
            end

          :ignore ->
            state
        end
      end
    )
  end

  defp apply_segment_metadata(entry, state, full_path, metadata) do
    case segment_metadata(metadata) do
      %{duration: duration} = metadata ->
        entry
        |> apply_storage_metadata(metadata)
        |> apply_mp4_metadata(metadata)
        |> Map.put(:duration, duration)
        |> maybe_mark_exact_metadata(metadata)

      metadata ->
        entry
        |> apply_storage_metadata(metadata)
        |> apply_mp4_metadata(metadata)
        |> maybe_put_mp4_duration(state, full_path)
    end
  end

  defp segment_entry_from_path(
         _state,
         full_path,
         %{writer_committed: true, relative: relative, unix: unix, hour_key: hour_key} = metadata
       )
       when is_binary(relative) and is_integer(unix) and is_binary(hour_key) do
    {:ok,
     %{
       unix: unix,
       relative: relative,
       hour_key: hour_key,
       layout: Map.get(metadata, :layout, :archive_fmp4),
       full_path: full_path
     }
     |> maybe_put_entry_integer(:unix_ms, Map.get(metadata, :unix_ms))
     |> apply_storage_metadata(metadata)
     |> apply_mp4_metadata(metadata)}
  end

  defp segment_entry_from_path(
         _state,
         full_path,
         %{writer_committed: true, relative: relative} = metadata
       )
       when is_binary(relative) do
    metadata = segment_metadata(metadata)

    with {:ok, entry} <- StorageLayout.segment_entry_from_relative(relative) do
      {:ok,
       entry
       |> Map.put(:full_path, full_path)
       |> apply_storage_metadata(metadata)
       |> apply_mp4_metadata(metadata)}
    else
      _other -> :ignore
    end
  end

  defp segment_entry_from_path(state, full_path, metadata) do
    case segment_entry_from_path(state.camera_path, full_path) do
      {:ok, entry} ->
        {:ok, entry}

      :ignore ->
        segment_entry_from_metadata(full_path, metadata)
    end
  end

  defp segment_entry_from_metadata(full_path, metadata) do
    metadata = segment_metadata(metadata)

    with relative when is_binary(relative) <- Map.get(metadata, :relative),
         true <- RawFileIO.regular?(full_path, source: :segment_index_metadata_file_regular),
         {:ok, entry} <- StorageLayout.segment_entry_from_relative(relative) do
      {:ok,
       entry
       |> Map.put(:full_path, full_path)
       |> apply_storage_metadata(metadata)
       |> apply_mp4_metadata(metadata)}
    else
      _other -> :ignore
    end
  end

  defp apply_storage_metadata(entry, metadata) do
    entry
    |> maybe_put_entry_string(:volume_id, Map.get(metadata, :volume_id))
    |> maybe_put_entry_string(:relative, Map.get(metadata, :relative))
    |> maybe_put_entry_layout(Map.get(metadata, :layout))
  end

  defp apply_mp4_metadata(entry, metadata) do
    entry
    |> maybe_put_entry_integer(:base_decode_time, Map.get(metadata, :base_decode_time))
    |> maybe_put_entry_integer(:fragment_count, Map.get(metadata, :fragment_count))
    |> maybe_put_entry_integer(:payload_bytes, Map.get(metadata, :payload_bytes))
    |> maybe_put_entry_string(:init_signature, Map.get(metadata, :init_signature))
    |> maybe_put_entry_string(:payload_ref, Map.get(metadata, :payload_ref))
    |> maybe_put_entry_binary(:payload, Map.get(metadata, :payload))
    |> maybe_put_entry_byterange(:init_byterange, Map.get(metadata, :init_byterange))
    |> maybe_put_entry_byterange(:segment_byterange, Map.get(metadata, :segment_byterange))
  end

  defp maybe_put_entry_string(entry, key, value) when is_binary(value),
    do: Map.put(entry, key, value)

  defp maybe_put_entry_string(entry, _key, _value), do: entry

  defp maybe_put_entry_integer(entry, key, value) when is_integer(value),
    do: Map.put(entry, key, value)

  defp maybe_put_entry_integer(entry, _key, _value), do: entry

  defp maybe_put_entry_binary(entry, key, value) when is_binary(value) and byte_size(value) > 0,
    do: Map.put(entry, key, value)

  defp maybe_put_entry_binary(entry, _key, _value), do: entry

  defp maybe_put_entry_byterange(entry, key, %{offset: offset, length: length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    Map.put(entry, key, %{offset: offset, length: length})
  end

  defp maybe_put_entry_byterange(entry, _key, _value), do: entry

  defp maybe_put_entry_layout(entry, value) when is_atom(value) and not is_nil(value),
    do: Map.put(entry, :layout, value)

  defp maybe_put_entry_layout(entry, _value), do: entry

  defp maybe_mark_exact_metadata(entry, %{duration_exact: true}) do
    Map.put(entry, :duration_exact, true)
  end

  defp maybe_mark_exact_metadata(entry, _metadata), do: entry

  defp maybe_put_mp4_duration(%{layout: :archive_fmp4} = entry, _state, full_path) do
    case MP4SegmentInfo.duration(full_path) do
      {:ok, duration} ->
        entry
        |> Map.put(:duration, duration)
        |> Map.put(:duration_exact, true)

      {:error, _reason} ->
        entry
    end
  end

  defp maybe_put_mp4_duration(entry, _state, _full_path), do: entry

  defp add_segment_entry(%{catalog_storage_mode: true} = state, entry) do
    entry = entry_with_default_duration(entry, state.segment_duration)
    hour_key = entry_hour_key(entry)

    case fast_append_segment_entry(state, hour_key, entry) do
      {:ok, next_state} ->
        next_state
        |> maybe_trim_catalog_hot_overlay()
        |> finalize_segment_entry(entry)

      :fallback ->
        state.entries_array
        |> entries_array_to_list()
        |> Kernel.++([entry])
        |> canonical_entries()
        |> trim_catalog_hot_overlay(state)
        |> then(&rebuild_from_entries(state, &1))
        |> finalize_segment_entry(entry)
    end
  end

  defp add_segment_entry(state, entry) do
    state = rotate_recent_hours(state)
    hour_key = entry_hour_key(entry)

    case fast_append_segment_entry(state, hour_key, entry) do
      {:ok, next_state} ->
        finalize_segment_entry(next_state, entry)

      :fallback ->
        cond do
          preferred_existing_entry?(state, entry) ->
            state

          replaced_state = replace_same_unix_entry(state, entry) ->
            replaced_state

          true ->
            put_segment_entry(state, hour_key, entry)
        end
    end
  end

  defp trim_catalog_hot_overlay(entries, state) when is_list(entries) do
    limit = catalog_hot_overlay_limit(state)

    if length(entries) > limit do
      Enum.take(entries, -limit)
    else
      entries
    end
  end

  defp maybe_trim_catalog_hot_overlay(state) do
    limit = catalog_hot_overlay_limit(state)
    hard_limit = limit * @catalog_hot_overlay_trim_multiplier

    if state.total_count > hard_limit do
      state.entries_array
      |> take_last_entries(state.total_count, limit)
      |> then(&rebuild_from_entries(state, &1))
    else
      state
    end
  end

  defp catalog_hot_overlay_limit(state) do
    live_window =
      case Map.get(state, :live_window, 0) do
        value when is_integer(value) -> max(value, 0)
        _value -> 0
      end

    max(
      @catalog_hot_overlay_min_entries,
      live_window * @catalog_hot_overlay_live_window_multiplier
    )
  end

  defp rotate_recent_hours(state) do
    recent_hour_keys = recent_hour_keys()

    if recent_hour_keys == state.recent_hour_keys do
      state
    else
      state = sync_recent_hour_entries(state)

      dropped_hour_entries =
        state.recent_hour_entries
        |> Map.take(state.recent_hour_keys -- recent_hour_keys)
        |> flatten_hour_entries()

      historical_entries = merge_sorted_entries(state.historical_entries, dropped_hour_entries)

      historical_ranges =
        merge_ranges(state.historical_ranges, dropped_hour_entries, state.segment_duration)

      recent_hour_entries = Map.take(state.recent_hour_entries, recent_hour_keys)

      combined =
        combine_entries_and_ranges(
          historical_entries,
          historical_ranges,
          recent_hour_entries,
          state.segment_duration
        )

      %{
        state
        | historical_ranges: historical_ranges,
          historical_entries: historical_entries,
          recent_hour_entries: recent_hour_entries,
          recent_hour_entries_dirty: false,
          recent_hour_keys: recent_hour_keys,
          entries_array: combined.entries_array,
          total_count: combined.total_count,
          latest_entry: combined.latest_entry,
          ranges: combined.ranges
      }
      |> maybe_rebuild_native_resource()
    end
  end

  defp put_segment_entry(state, hour_key, entry) do
    if hour_key in state.recent_hour_keys do
      state
      |> put_recent_segment_entry(hour_key, entry)
      |> finalize_segment_entry(entry)
    else
      put_historical_segment_entry(state, hour_key)
    end
  end

  defp finalize_segment_entry(%{catalog_storage_mode: true} = state, entry) do
    update_hour_metadata_for_entry(state, entry)
  end

  defp finalize_segment_entry(state, entry) do
    state
    |> update_hour_metadata_for_entry(entry)
    |> maybe_sync_dirty_hour_metadata()
  end

  defp fast_append_segment_entry(state, hour_key, entry) do
    cond do
      hour_key not in state.recent_hour_keys ->
        :fallback

      state.total_count == 0 ->
        entry = entry_with_default_duration(entry, state.segment_duration)

        next_state = %{
          state
          | recent_hour_entries_dirty: true,
            entries_array: state.entries_array |> array_resize(1) |> array_set(0, entry),
            total_count: 1,
            latest_entry: entry,
            ranges: RangeBuilder.from_entries([entry], state.segment_duration)
        }

        {:ok, maybe_upsert_native_entries(next_state, [entry])}

      is_nil(state.latest_entry) ->
        :fallback

      not recent_hour_entry?(state, state.latest_entry) ->
        :fallback

      StorageLayout.entry_sort_key(state.latest_entry) >= StorageLayout.entry_sort_key(entry) ->
        :fallback

      true ->
        previous_entry =
          previous_entry_for_monotonic_append(state.latest_entry, entry, state.segment_duration)

        entry = entry_with_default_duration(entry, state.segment_duration)

        case append_ranges_for_monotonic(
               state.ranges,
               state.latest_entry,
               previous_entry,
               entry,
               state.segment_duration
             ) do
          {:ok, ranges} ->
            entries_array =
              state.entries_array
              |> array_resize(state.total_count + 1)
              |> array_set(state.total_count - 1, previous_entry)
              |> array_set(state.total_count, entry)

            next_state = %{
              state
              | recent_hour_entries_dirty: true,
                entries_array: entries_array,
                total_count: state.total_count + 1,
                latest_entry: entry,
                ranges: ranges
            }

            {:ok, maybe_upsert_native_entries(next_state, [previous_entry, entry])}

          :fallback ->
            :fallback
        end
    end
  end

  defp put_recent_segment_entry(state, hour_key, entry) do
    state = sync_recent_hour_entries(state)
    old_hour_entries = Map.get(state.recent_hour_entries, hour_key, [])

    new_hour_entries =
      old_hour_entries
      |> insert_sorted_entry(entry)
      |> RangeBuilder.with_inferred_durations(state.segment_duration)

    recent_hour_entries =
      put_hour_entries(state.recent_hour_entries, {hour_key, new_hour_entries})

    case replace_recent_hour_entries_in_array(state, old_hour_entries, new_hour_entries) do
      {:ok, entries_array, total_count} ->
        state
        |> rebuild_recent_views(recent_hour_entries, entries_array, total_count)
        |> maybe_replace_native_hour_entries(hour_key, new_hour_entries)

      :fallback ->
        rebuild_recent_entries(
          state,
          state.historical_entries,
          state.historical_ranges,
          recent_hour_entries
        )
    end
  end

  defp put_historical_segment_entry(state, hour_key) do
    start_reconciliation_for_hour(state, hour_key, "historical segment event: #{hour_key}")
  end

  defp rebuild_recent_views(state, recent_hour_entries, entries_array, total_count) do
    recent_entries = flatten_hour_entries(recent_hour_entries)

    %{
      state
      | recent_hour_entries: recent_hour_entries,
        recent_hour_entries_dirty: false,
        entries_array: entries_array,
        total_count: total_count,
        latest_entry: latest_entry(state.historical_entries, recent_entries),
        ranges: merge_ranges(state.historical_ranges, recent_entries, state.segment_duration)
    }
  end

  defp replace_recent_hour_entries_in_array(state, old_entries, new_entries) do
    old_count = length(old_entries)
    new_count = length(new_entries)

    with {:ok, start_index} <- recent_hour_slice_start(state, old_entries, new_entries),
         true <- entries_array_slice_matches?(state.entries_array, start_index, old_entries) do
      entries_array =
        replace_entries_array_slice(
          state.entries_array,
          state.total_count,
          start_index,
          old_count,
          new_entries
        )

      {:ok, entries_array, state.total_count + new_count - old_count}
    else
      _other -> :fallback
    end
  end

  defp recent_hour_slice_start(state, [], [first_entry | _rest]) do
    {:ok, lower_bound(state.entries_array, state.total_count, first_entry.unix)}
  end

  defp recent_hour_slice_start(state, [first_old | _rest], _new_entries) do
    {:ok, lower_bound(state.entries_array, state.total_count, first_old.unix)}
  end

  defp recent_hour_slice_start(_state, [], []), do: :error

  defp entries_array_slice_matches?(_entries_array, _start_index, []), do: true

  defp entries_array_slice_matches?(entries_array, start_index, old_entries) do
    old_entries
    |> Enum.with_index(start_index)
    |> Enum.all?(fn {old_entry, index} ->
      entries_array_entry_matches?(entries_array, index, old_entry)
    end)
  end

  defp entries_array_entry_matches?(entries_array, index, old_entry) do
    same_entry_identity?(array_get(entries_array, index), old_entry)
  rescue
    _exception -> false
  catch
    _kind, _reason -> false
  end

  defp replace_entries_array_slice(
         entries_array,
         total_count,
         start_index,
         old_count,
         new_entries
       ) do
    new_count = length(new_entries)
    delta = new_count - old_count

    entries_array =
      cond do
        delta > 0 ->
          entries_array
          |> array_resize(total_count + delta)
          |> shift_entries_right(start_index + old_count, total_count - 1, delta)

        delta < 0 ->
          entries_array
          |> shift_entries_left(start_index + old_count, total_count - 1, -delta)
          |> array_resize(total_count + delta)

        true ->
          entries_array
      end

    set_entries(entries_array, start_index, new_entries)
  end

  defp shift_entries_right(entries_array, first_index, last_index, _delta)
       when first_index > last_index do
    entries_array
  end

  defp shift_entries_right(entries_array, first_index, last_index, delta) do
    Enum.reduce(last_index..first_index, entries_array, fn index, acc ->
      array_set(acc, index + delta, array_get(acc, index))
    end)
  end

  defp shift_entries_left(entries_array, first_index, last_index, _delta)
       when first_index > last_index do
    entries_array
  end

  defp shift_entries_left(entries_array, first_index, last_index, delta) do
    Enum.reduce(first_index..last_index, entries_array, fn index, acc ->
      array_set(acc, index - delta, array_get(acc, index))
    end)
  end

  defp set_entries(entries_array, start_index, entries) do
    entries
    |> Enum.with_index(start_index)
    |> Enum.reduce(entries_array, fn {entry, index}, acc ->
      array_set(acc, index, entry)
    end)
  end

  defp same_entry_identity?(left, right) do
    entry_identity(left) == entry_identity(right)
  end

  defp entry_identity(entry) do
    Map.take(entry, [:layout, :relative, :unix, :unix_ms])
  end

  defp rebuild_recent_entries(state, historical_entries, historical_ranges, recent_hour_entries) do
    combined =
      combine_entries_and_ranges(
        historical_entries,
        historical_ranges,
        recent_hour_entries,
        state.segment_duration
      )

    %{
      state
      | historical_ranges: historical_ranges,
        historical_entries: historical_entries,
        recent_hour_entries: recent_hour_entries,
        recent_hour_entries_dirty: false,
        entries_array: combined.entries_array,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges
    }
    |> maybe_rebuild_native_resource()
  end

  defp sync_recent_hour_entries(%{recent_hour_entries_dirty: true} = state) do
    recent_hour_entries =
      state.entries_array
      |> collect_recent_entries_from_array(state.total_count, MapSet.new(state.recent_hour_keys))
      |> group_entries_by_hour()

    %{state | recent_hour_entries: recent_hour_entries, recent_hour_entries_dirty: false}
  end

  defp sync_recent_hour_entries(state), do: state

  defp collect_recent_entries_from_array(_entries_array, 0, _recent_hour_keys), do: []

  defp collect_recent_entries_from_array(entries_array, total_count, recent_hour_keys) do
    collect_recent_entries_from_array(entries_array, total_count - 1, recent_hour_keys, [])
  end

  defp collect_recent_entries_from_array(_entries_array, index, _recent_hour_keys, acc)
       when index < 0 do
    acc
  end

  defp collect_recent_entries_from_array(entries_array, index, recent_hour_keys, acc) do
    entry = array_get(entries_array, index)
    hour_key = entry_hour_key(entry)

    if MapSet.member?(recent_hour_keys, hour_key) do
      collect_recent_entries_from_array(entries_array, index - 1, recent_hour_keys, [entry | acc])
    else
      acc
    end
  end

  defp recent_hour_entry?(state, entry) do
    entry_hour_key(entry) in state.recent_hour_keys
  end

  defp normal_append_delta?(previous_entry, entry, segment_duration) do
    delta = entry.unix - previous_entry.unix
    delta > 0 and delta <= segment_duration * 1.5
  end

  defp entry_with_inferred_duration(previous_entry, entry) do
    if exact_duration?(previous_entry) do
      previous_entry
    else
      Map.put(previous_entry, :duration, entry.unix - previous_entry.unix)
    end
  end

  defp previous_entry_for_monotonic_append(previous_entry, entry, segment_duration) do
    if normal_append_delta?(previous_entry, entry, segment_duration) do
      entry_with_inferred_duration(previous_entry, entry)
    else
      entry_with_default_duration(previous_entry, segment_duration)
    end
  end

  defp entry_with_default_duration(entry, segment_duration) do
    Map.put_new(entry, :duration, max(segment_duration, 1))
  end

  defp exact_duration?(%{duration: duration}) when is_float(duration) and duration > 0, do: true
  defp exact_duration?(_entry), do: false

  defp append_ranges_for_monotonic(
         nil,
         _latest_entry,
         _previous_entry,
         _entry,
         _segment_duration
       ),
       do: :fallback

  defp append_ranges_for_monotonic([], _latest_entry, _previous_entry, _entry, _segment_duration),
    do: :fallback

  defp append_ranges_for_monotonic(
         [last_range],
         latest_entry,
         previous_entry,
         entry,
         segment_duration
       ) do
    if entry_in_range?(last_range, latest_entry) do
      {:ok, ranges_for_monotonic_append(last_range, previous_entry, entry, segment_duration)}
    else
      :fallback
    end
  end

  defp append_ranges_for_monotonic(
         [range | ranges],
         latest_entry,
         previous_entry,
         entry,
         segment_duration
       ) do
    case append_ranges_for_monotonic(
           ranges,
           latest_entry,
           previous_entry,
           entry,
           segment_duration
         ) do
      {:ok, ranges} -> {:ok, [range | ranges]}
      :fallback -> :fallback
    end
  end

  defp entry_in_range?(range, entry) do
    range_end = range.from + range.duration
    entry.unix >= range.from and entry.unix <= range_end
  end

  defp ranges_for_monotonic_append(last_range, previous_entry, entry, segment_duration) do
    if continuous_append?(previous_entry, entry, segment_duration) do
      [extend_range_for_append(last_range, previous_entry, entry)]
    else
      [last_range, %{from: entry.unix, duration: entry.duration}]
    end
  end

  defp continuous_append?(previous_entry, entry, segment_duration) do
    previous_end = previous_entry.unix + previous_entry.duration
    allowed_gap = max(max(entry.duration, segment_duration) * 0.5, 2)

    entry.unix - previous_end <= allowed_gap
  end

  defp extend_range_for_append(range, previous_entry, entry) do
    previous_end = previous_entry.unix + previous_entry.duration
    entry_end = entry.unix + entry.duration

    %{range | duration: max(range.duration, max(previous_end, entry_end) - range.from)}
  end

  defp entry_hour_key(%{hour_key: hour_key}) when is_binary(hour_key), do: hour_key

  defp entry_hour_key(%{relative: relative}) do
    StorageLayout.hour_key_from_relative(relative)
  end

  defp update_hour_metadata_for_entry(%{catalog_storage_mode: true} = state, _entry), do: state

  defp update_hour_metadata_for_entry(state, entry) do
    case entry_hour_key(entry) do
      nil ->
        state

      hour_key ->
        Map.update!(state, :hour_metadata_dirty_keys, &MapSet.put(&1, hour_key))
    end
  end

  defp maybe_sync_dirty_hour_metadata(%{catalog_storage_mode: true} = state), do: state

  defp maybe_sync_dirty_hour_metadata(%{dirty_segment_count: count} = state) do
    count = count + 1
    state = %{state | dirty_segment_count: count}

    if count >= @metadata_sync_segment_count do
      sync_dirty_hour_metadata(state)
    else
      state
    end
  end

  defp sync_dirty_hour_metadata(%{hour_metadata_dirty_keys: dirty_keys} = state) do
    if MapSet.size(dirty_keys) == 0 do
      %{state | dirty_segment_count: 0}
    else
      hour_metadata =
        Enum.reduce(dirty_keys, state.hour_metadata, fn hour_key, acc ->
          case hour_metadata_for_key(
                 state.camera_path,
                 hour_key,
                 :segment_index_dirty_hour_metadata
               ) do
            {:ok, metadata} -> Map.put(acc, hour_key, metadata)
            :error -> Map.delete(acc, hour_key)
          end
        end)

      %{
        state
        | hour_metadata: hour_metadata,
          hour_metadata_dirty_keys: MapSet.new(),
          dirty_segment_count: 0
      }
    end
  end

  defp maybe_rebuild_native_resource(%{catalog_storage_mode: true} = state) do
    %{state | native_resource: nil}
  end

  defp maybe_rebuild_native_resource(state) do
    if NativeSegmentIndex.enabled?() do
      entries = entries_array_to_list(state.entries_array)

      case NativeSegmentIndex.from_entries(
             state.camera.name,
             state.dvr_root,
             state.segment_duration,
             entries
           ) do
        {:ok, resource} -> %{state | native_resource: resource}
        :error -> %{state | native_resource: nil}
      end
    else
      %{state | native_resource: nil}
    end
  end

  defp maybe_upsert_native_entries(%{catalog_storage_mode: true} = state, _entries), do: state

  defp maybe_upsert_native_entries(%{native_resource: nil} = state, _entries), do: state

  defp maybe_upsert_native_entries(%{native_resource: resource} = state, entries)
       when is_list(entries) do
    case NativeSegmentIndex.apply_entries(resource, entries) do
      {:ok, _applied} -> state
      :error -> maybe_rebuild_native_resource(state)
    end
  end

  defp maybe_replace_native_hour_entries(
         %{catalog_storage_mode: true} = state,
         _hour_key,
         _entries
       ),
       do: state

  defp maybe_replace_native_hour_entries(%{native_resource: nil} = state, _hour_key, _entries) do
    state
  end

  defp maybe_replace_native_hour_entries(%{native_resource: resource} = state, hour_key, entries)
       when is_binary(hour_key) and is_list(entries) do
    case NativeSegmentIndex.replace_hour_entries(resource, hour_key, entries) do
      {:ok, _applied} -> state
      :error -> maybe_rebuild_native_resource(state)
    end
  end

  defp combine_entries_and_ranges(
         historical_entries,
         historical_ranges,
         recent_hour_entries,
         segment_duration
       ) do
    recent_entries = flatten_hour_entries(recent_hour_entries)
    entries = merge_canonical_entries(historical_entries, recent_entries)

    %{
      entries_array: :array.from_list(entries),
      total_count: length(entries),
      latest_entry: latest_entry(historical_entries, recent_entries),
      ranges: merge_ranges(historical_ranges, recent_entries, segment_duration)
    }
  end

  defp latest_entry(_historical_entries, recent_entries) when recent_entries != [] do
    List.last(recent_entries)
  end

  defp latest_entry(historical_entries, _recent_entries), do: List.last(historical_entries)

  defp merge_ranges(nil, entries, segment_duration),
    do: RangeBuilder.from_entries(entries, segment_duration)

  defp merge_ranges(ranges, [], _segment_duration), do: ranges

  defp merge_ranges(ranges, entries, segment_duration) do
    recent_ranges = RangeBuilder.from_entries(entries, segment_duration)
    RangeBuilder.merge(ranges, recent_ranges, segment_duration)
  end

  defp merge_sorted_entries(entries, []), do: entries

  defp merge_sorted_entries([], new_entries), do: canonical_entries(new_entries)

  defp merge_sorted_entries(entries, new_entries) do
    merge_canonical_entries(entries, canonical_entries(new_entries))
  end

  defp merge_canonical_entries([], entries), do: entries
  defp merge_canonical_entries(entries, []), do: entries

  defp merge_canonical_entries(left_entries, right_entries) do
    left_entries
    |> do_merge_canonical_entries(right_entries, [])
    |> Enum.reverse()
  end

  defp do_merge_canonical_entries([], right_entries, acc) do
    finish_merge_entries(right_entries, acc)
  end

  defp do_merge_canonical_entries(left_entries, [], acc) do
    finish_merge_entries(left_entries, acc)
  end

  defp do_merge_canonical_entries(
         [left | left_tail] = left_entries,
         [right | right_tail] = right_entries,
         acc
       ) do
    cond do
      same_entry_unix?(left, right) ->
        do_merge_canonical_entries(
          left_tail,
          right_tail,
          prepend_merged_entry(preferred_entry(left, right), acc)
        )

      StorageLayout.entry_sort_key(left) <= StorageLayout.entry_sort_key(right) ->
        do_merge_canonical_entries(
          left_tail,
          right_entries,
          prepend_merged_entry(left, acc)
        )

      true ->
        do_merge_canonical_entries(
          left_entries,
          right_tail,
          prepend_merged_entry(right, acc)
        )
    end
  end

  defp finish_merge_entries([], acc), do: acc

  defp finish_merge_entries([entry | rest], acc) do
    finish_merge_entries(rest, prepend_merged_entry(entry, acc))
  end

  defp prepend_merged_entry(%{unix: unix} = entry, [%{unix: unix} = existing | rest])
       when is_integer(unix) do
    [preferred_entry(existing, entry) | rest]
  end

  defp prepend_merged_entry(entry, acc), do: [entry | acc]

  defp same_entry_unix?(%{unix: unix}, %{unix: unix}) when is_integer(unix), do: true
  defp same_entry_unix?(_left, _right), do: false

  defp insert_sorted_entry([], entry), do: [entry]

  defp insert_sorted_entry(entries, entry) do
    if StorageLayout.entry_sort_key(List.last(entries)) < StorageLayout.entry_sort_key(entry) do
      entries ++ [entry]
    else
      do_insert_sorted_entry(entries, entry, [])
    end
  end

  defp do_insert_sorted_entry([], entry, acc), do: Enum.reverse([entry | acc])

  defp do_insert_sorted_entry([head | tail], entry, acc) do
    if StorageLayout.entry_sort_key(entry) < StorageLayout.entry_sort_key(head) do
      Enum.reverse(acc, [entry, head | tail])
    else
      do_insert_sorted_entry(tail, entry, [head | acc])
    end
  end

  defp scan_all_hour_entries(camera_name, camera_path) do
    Profiling.span(
      "dvr.segment_index.scan_all_hour_entries",
      %{camera: camera_name, path: camera_path},
      fn ->
        camera_path
        |> StorageLayout.list_hour_dirs()
        |> Enum.reduce(%{}, fn hour_dir, acc ->
          put_hour_entries(acc, scan_hour_dir(camera_name, camera_path, hour_dir))
        end)
      end
    )
  end

  defp scan_recent_hour_entries(camera_name, camera_path, recent_hour_keys) do
    Profiling.span(
      "dvr.segment_index.scan_recent_hour_entries",
      fn ->
        %{
          camera: camera_name,
          path: camera_path,
          recent_hour_count: length(recent_hour_keys)
        }
      end,
      fn ->
        recent_hour_keys
        |> Enum.reduce(%{}, fn hour_key, acc ->
          put_hour_entries(acc, scan_hour_dir(camera_name, camera_path, hour_key))
        end)
      end
    )
  end

  defp split_hour_entries(hour_entries, selected_keys) do
    selected = MapSet.new(selected_keys)

    Enum.reduce(hour_entries, {%{}, %{}}, fn {hour_key, entries}, {selected_acc, rest_acc} ->
      if MapSet.member?(selected, hour_key) do
        {Map.put(selected_acc, hour_key, entries), rest_acc}
      else
        {selected_acc, Map.put(rest_acc, hour_key, entries)}
      end
    end)
  end

  defp group_entries_by_hour(entries) do
    entries
    |> Enum.reduce(%{}, fn entry, acc ->
      case entry_hour_key(entry) do
        nil ->
          acc

        hour_key ->
          entry = Map.put(entry, :hour_key, hour_key)

          Map.update(
            acc,
            hour_key,
            [entry],
            &[entry | &1]
          )
      end
    end)
    |> Map.new(fn {hour_key, hour_entries} ->
      {hour_key, canonical_entries(hour_entries)}
    end)
  end

  defp flatten_hour_entries(hour_entries) do
    hour_entries
    |> Map.values()
    |> List.flatten()
    |> canonical_entries()
  end

  defp put_hour_entries(acc, {hour_key, []}), do: Map.delete(acc, hour_key)
  defp put_hour_entries(acc, {hour_key, entries}), do: Map.put(acc, hour_key, entries)

  defp current_hour_metadata(camera_path) do
    camera_path
    |> StorageLayout.list_hour_dirs()
    |> Map.new(&{&1.hour_key, &1.metadata})
  end

  defp recent_hour_metadata(camera_path, recent_hour_keys) do
    recent_hour_keys
    |> Enum.reduce(%{}, fn hour_key, acc ->
      case hour_metadata_for_key(camera_path, hour_key, :segment_index_recent_hour_metadata) do
        {:ok, metadata} -> Map.put(acc, hour_key, metadata)
        :error -> acc
      end
    end)
  end

  defp hour_metadata_for_key(camera_path, hour_key, source) do
    case StorageLayout.hour_dir_for_key(camera_path, hour_key, source: source) do
      {:ok, %{metadata: metadata}} -> {:ok, metadata}
      :error -> :error
    end
  end

  defp scan_hour_dir(camera_name, camera_path, %{hour_key: hour_key, path: hour_path}) do
    entries =
      if RawFileIO.dir?(hour_path, source: :segment_index_hour_dir) do
        scan_hour_entries(camera_name, camera_path, hour_key, hour_path)
      else
        []
      end

    {hour_key, entries}
  end

  defp scan_hour_dir(camera_name, camera_path, hour_key) when is_binary(hour_key) do
    case StorageLayout.hour_dir_for_key(camera_path, hour_key,
           source: :segment_index_scan_hour_dir
         ) do
      {:ok, hour_dir} -> scan_hour_dir(camera_name, camera_path, hour_dir)
      :error -> {hour_key, []}
    end
  end

  defp scan_hour_entries(camera_name, camera_path, hour_key, hour_path) do
    Profiling.span(
      "dvr.segment_index.scan_hour_entries",
      %{camera: camera_name, hour: hour_key, path: hour_path},
      fn ->
        case NativeSegmentIndex.scan_hour_entries(camera_path, hour_key, hour_path) do
          {:ok, entries} ->
            entries

          :error ->
            scan_hour_entries_elixir(camera_path, hour_path)
        end
      end
    )
  end

  defp scan_hour_entries_elixir(camera_path, hour_path) do
    hour_path
    |> safe_ls()
    |> Enum.reduce([], fn filename, acc ->
      full_path = Path.join(hour_path, filename)

      case StorageLayout.segment_entry_from_path(camera_path, full_path) do
        {:ok, entry} ->
          if valid_segment_entry?(entry, camera_path, %{}) do
            [compact_entry(entry) | acc]
          else
            acc
          end

        :ignore ->
          acc
      end
    end)
    |> canonical_entries()
  end

  defp segment_entry_from_path(camera_path, full_path) do
    case NativeSegmentIndex.entry_from_path(camera_path, full_path) do
      {:ok, entry} -> {:ok, entry}
      :ignore -> :ignore
      :error -> StorageLayout.segment_entry_from_path(camera_path, full_path)
    end
  end

  defp recent_hour_keys do
    StorageLayout.recent_hour_keys()
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :segment_index_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp compact_entry(%{volume_id: volume_id} = entry) when is_binary(volume_id) do
    if volume_id == LiveBuffer.memory_volume_id() do
      entry
    else
      Map.delete(entry, :payload)
    end
  end

  defp compact_entry(entry) when is_map(entry) do
    Map.drop(entry, [:full_path])
  end

  defp valid_segment_entry?(%{layout: :archive_fmp4}, _camera_path, %{writer_committed: true}) do
    true
  end

  defp valid_segment_entry?(%{layout: :archive_fmp4} = entry, camera_path, _metadata) do
    entry
    |> full_path_for_entry(camera_path)
    |> case do
      path when is_binary(path) -> match?({:ok, _info}, MP4SegmentInfo.for_file(path))
      _other -> false
    end
  end

  defp valid_segment_entry?(_entry, _camera_path, _metadata), do: true

  defp full_path_for_entry(%{full_path: full_path}, _camera_path) when is_binary(full_path) do
    full_path
  end

  defp full_path_for_entry(%{relative: relative}, camera_path)
       when is_binary(relative) and is_binary(camera_path) do
    Path.join(camera_path, relative)
  end

  defp full_path_for_entry(_entry, _camera_path), do: nil

  defp hydrate_entries(entries, state) do
    Enum.map(entries, &hydrate_entry(&1, state))
  end

  defp hydrate_entry(nil, _state), do: nil

  defp hydrate_entry(%{full_path: _full_path} = entry, _state), do: entry

  defp hydrate_entry(%{relative: relative} = entry, %{camera_path: camera_path})
       when is_binary(relative) do
    Map.put(entry, :full_path, Path.join(camera_path, relative))
  end

  defp hydrate_entry(entry, _state), do: entry

  defp hot_segment_payload_reply(%{payload: payload} = entry, state) when is_binary(payload) do
    {:ok, hydrate_entry(entry, state)}
  end

  defp hot_segment_payload_reply(%{payload_ref: payload_ref} = entry, state)
       when is_binary(payload_ref) do
    case FFmpegIngest.live_buffer_payload_get(payload_ref) do
      {:ok, payload} when is_binary(payload) ->
        {:ok, entry |> hydrate_entry(state) |> Map.put(:payload, payload)}

      _other ->
        :error
    end
  end

  defp hot_segment_payload_reply(_entry, _state), do: :error

  defp release_live_buffer_payload_refs(entries) when is_list(entries) do
    Enum.each(entries, &release_live_buffer_payload_ref/1)
  end

  defp release_runtime_live_buffer_payloads(state) do
    entries = entries_array_to_list(state.entries_array)
    release_live_buffer_payload_refs(entries)

    case prune_runtime_live_buffer_entries(entries) do
      {:changed, pruned_entries} -> rebuild_from_entries(state, pruned_entries)
      :unchanged -> state
    end
  end

  defp prune_runtime_live_buffer_entries(entries) do
    {pruned_entries, changed?} =
      Enum.reduce(entries, {[], false}, fn entry, {acc, changed?} ->
        cond do
          live_buffer_memory_entry?(entry) ->
            {acc, true}

          live_buffer_payload_entry?(entry) ->
            {[Map.drop(entry, [:payload, :payload_ref]) | acc], true}

          true ->
            {[entry | acc], changed?}
        end
      end)

    if changed? do
      {:changed, Enum.reverse(pruned_entries)}
    else
      :unchanged
    end
  end

  defp live_buffer_memory_entry?(%{volume_id: volume_id}) when is_binary(volume_id) do
    volume_id == LiveBuffer.memory_volume_id()
  end

  defp live_buffer_memory_entry?(_entry), do: false

  defp live_buffer_payload_entry?(%{payload: payload}) when is_binary(payload), do: true

  defp live_buffer_payload_entry?(%{payload_ref: payload_ref}) when is_binary(payload_ref),
    do: true

  defp live_buffer_payload_entry?(_entry), do: false

  defp release_live_buffer_payload_ref(%{payload_ref: payload_ref}) when is_binary(payload_ref) do
    FFmpegIngest.live_buffer_payload_release(payload_ref)
  end

  defp release_live_buffer_payload_ref(_entry), do: :ok

  defp entries_array_to_list(entries_array) do
    :array.to_list(entries_array)
  end

  defp take_last_entries(_entries_array, _total_count, 0), do: []
  defp take_last_entries(_entries_array, 0, _window), do: []

  defp take_last_entries(entries_array, total_count, window) do
    start_index = max(total_count - window, 0)
    array_slice(entries_array, start_index, total_count - start_index)
  end

  defp entries_in_range(_entries_array, 0, _from_unix, _to_unix), do: []

  defp entries_in_range(entries_array, total_count, from_unix, to_unix) do
    start_index = lower_bound(entries_array, total_count, from_unix)
    end_index = upper_bound(entries_array, total_count, to_unix)
    array_slice(entries_array, start_index, end_index - start_index)
  end

  defp array_slice(_entries_array, _start_index, count) when count <= 0, do: []

  defp array_slice(entries_array, start_index, count) do
    do_array_slice(entries_array, start_index, start_index + count - 1, [])
  end

  defp do_array_slice(_entries_array, index, last_index, acc) when index > last_index do
    Enum.reverse(acc)
  end

  defp do_array_slice(entries_array, index, last_index, acc) do
    do_array_slice(entries_array, index + 1, last_index, [:array.get(index, entries_array) | acc])
  end

  defp lower_bound(entries_array, total_count, target_unix) do
    do_lower_bound(entries_array, 0, total_count, target_unix)
  end

  defp do_lower_bound(_entries_array, left, right, _target_unix) when left >= right, do: left

  defp do_lower_bound(entries_array, left, right, target_unix) do
    mid = div(left + right, 2)

    if entries_array |> array_get(mid) |> Map.fetch!(:unix) < target_unix do
      do_lower_bound(entries_array, mid + 1, right, target_unix)
    else
      do_lower_bound(entries_array, left, mid, target_unix)
    end
  end

  defp upper_bound(entries_array, total_count, target_unix) do
    do_upper_bound(entries_array, 0, total_count, target_unix)
  end

  defp do_upper_bound(_entries_array, left, right, _target_unix) when left >= right, do: left

  defp do_upper_bound(entries_array, left, right, target_unix) do
    mid = div(left + right, 2)

    if entries_array |> array_get(mid) |> Map.fetch!(:unix) <= target_unix do
      do_upper_bound(entries_array, mid + 1, right, target_unix)
    else
      do_upper_bound(entries_array, left, mid, target_unix)
    end
  end

  defp schedule_next_refresh(%{runtime_active: false}) do
    :ok
  end

  defp schedule_next_refresh(%{polling_enabled: true} = state) do
    schedule_refresh(state, state.refresh_interval_ms)
  end

  defp schedule_next_refresh(state) do
    schedule_refresh(state, state.full_refresh_interval_ms)
  end

  defp schedule_refresh(state, interval_ms) do
    schedule_segment_index_message(state, :refresh, interval_ms)
  end

  defp schedule_reconcile_check(
         %{runtime_active: true, recent_reconciliation_enabled: true} = state
       ) do
    if SesameDvr.segment_index_recent_reconciliation_enabled?() do
      schedule_segment_index_message(
        state.camera.name,
        :reconcile_check,
        state.reconcile_check_interval_ms
      )
    end
  end

  defp schedule_reconcile_check(_state) do
    :ok
  end

  defp send_segment_index_message(%{camera: %{name: camera_name}}, message) do
    send_segment_index_message(self(), camera_name, message)
  end

  defp send_segment_index_message(pid, camera_name, message)
       when is_pid(pid) and is_binary(camera_name) do
    send(pid, {:segment_index_message, camera_name, message})
  end

  defp schedule_segment_index_message(%{camera: %{name: camera_name}}, message, delay_ms) do
    schedule_segment_index_message(camera_name, message, delay_ms)
  end

  defp schedule_segment_index_message(camera_name, message, delay_ms)
       when is_binary(camera_name) and is_integer(delay_ms) and delay_ms > 0 do
    Process.send_after(self(), {:segment_index_message, camera_name, message}, delay_ms)
  end

  defp schedule_segment_index_message(camera_name, message, _delay_ms)
       when is_binary(camera_name) do
    send_segment_index_message(self(), camera_name, message)
  end

  defp preferred_existing_entry?(state, %{unix: unix} = entry) when is_integer(unix) do
    case entry_for_unix(state, unix) do
      nil -> false
      existing -> preferred_entry(existing, entry) == existing
    end
  end

  defp preferred_existing_entry?(_state, _entry), do: false

  defp replace_same_unix_entry(state, %{unix: unix} = entry) when is_integer(unix) do
    case entry_for_unix_with_index(state, unix) do
      nil ->
        false

      {index, existing} ->
        if historical_replacement?(state, existing, entry) do
          replacement = carry_replacement_metadata(existing, entry)

          state
          |> replace_historical_entry(index, existing, replacement)
          |> update_hour_metadata_for_entry(replacement)
          |> sync_dirty_hour_metadata()
        else
          state.entries_array
          |> entries_array_to_list()
          |> Enum.reject(&(&1.unix == unix))
          |> insert_sorted_entry(entry)
          |> then(&rebuild_from_entries(state, &1))
          |> update_hour_metadata_for_entry(entry)
          |> sync_dirty_hour_metadata()
        end
    end
  end

  defp replace_same_unix_entry(_state, _entry), do: false

  defp entry_for_unix(%{entries_array: entries_array, total_count: total_count}, unix) do
    index = lower_bound(entries_array, total_count, unix)

    if index < total_count do
      entry = array_get(entries_array, index)
      if entry.unix == unix, do: entry, else: nil
    else
      nil
    end
  end

  defp entry_for_unix_with_index(
         %{entries_array: entries_array, total_count: total_count},
         unix
       ) do
    index = lower_bound(entries_array, total_count, unix)

    if index < total_count do
      entry = array_get(entries_array, index)
      if entry.unix == unix, do: {index, entry}, else: nil
    else
      nil
    end
  end

  defp historical_replacement?(state, existing, replacement) do
    existing_hour_key = entry_hour_key(existing)
    replacement_hour_key = entry_hour_key(replacement)

    existing_hour_key not in state.recent_hour_keys and
      replacement_hour_key not in state.recent_hour_keys
  end

  defp carry_replacement_metadata(existing, replacement) do
    case existing do
      %{duration: duration} ->
        replacement
        |> Map.put(:duration, duration)
        |> maybe_carry_duration_exact(existing)

      _other ->
        replacement
    end
  end

  defp maybe_carry_duration_exact(replacement, %{duration_exact: true}) do
    Map.put(replacement, :duration_exact, true)
  end

  defp maybe_carry_duration_exact(replacement, _existing), do: replacement

  defp replace_historical_entry(state, index, existing, replacement) do
    historical_entries =
      Enum.map(state.historical_entries, fn
        %{unix: unix} when unix == existing.unix -> replacement
        entry -> entry
      end)

    latest_entry =
      case state.latest_entry do
        %{unix: unix} when unix == existing.unix -> replacement
        latest -> latest
      end

    %{
      state
      | historical_entries: historical_entries,
        entries_array: :array.set(index, replacement, state.entries_array),
        latest_entry: latest_entry
    }
    |> maybe_rebuild_native_resource()
  end

  defp canonical_entries(entries) do
    entries
    |> Enum.reduce(%{}, fn
      %{unix: unix} = entry, acc when is_integer(unix) ->
        entry = compact_entry(entry)
        Map.update(acc, unix, entry, &preferred_entry(&1, entry))

      _entry, acc ->
        acc
    end)
    |> Map.values()
    |> Enum.sort_by(&StorageLayout.entry_sort_key/1)
  end

  defp preferred_entry(left, right) do
    cond do
      entry_priority(right) > entry_priority(left) -> right
      entry_priority(left) > entry_priority(right) -> left
      exact_duration?(right) and not exact_duration?(left) -> right
      true -> left
    end
  end

  defp entry_priority(%{layout: :archive_fmp4}), do: 2

  defp entry_priority(%{relative: relative}) when is_binary(relative) do
    if String.ends_with?(String.downcase(relative), ".fmp4"), do: 2, else: 1
  end

  defp entry_priority(_entry), do: 1

  defp array_resize(entries_array, size), do: :array.resize(size, entries_array)
  defp array_set(entries_array, index, value), do: :array.set(index, value, entries_array)

  defp array_get(entries_array, index), do: :array.get(index, entries_array)
end
