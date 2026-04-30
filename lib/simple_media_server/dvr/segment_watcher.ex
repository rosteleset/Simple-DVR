defmodule SimpleMediaServer.DVR.SegmentWatcher do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.EmsLiteLegacyPrune
  alias SimpleMediaServer.DVR.EmsLiteMirror
  alias SimpleMediaServer.DVR.EmsLiteMirrorStats
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Ingest.FileContract

  @ready_check_ms 1_000
  @retry_initial_ms 1_000
  @retry_max_ms 60_000
  @segment_ready_retry_ms 250
  @segment_ready_retries 8
  @startup_mirror_hours 3
  @startup_mirror_max_segments_per_camera 60
  @segment_write_events [:moved_to, :closed]
  @hour_dir_events [:created, :moved_to]
  @event_sep <<1>>
  @inotify_events ["close_write", "moved_to", "create"]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def stats do
    try do
      GenServer.call(__MODULE__, :stats, 250)
    catch
      :exit, _reason ->
        %{pendingSegments: 0, staleMessageDrops: 0}
    end
  end

  def route_segment_event(dvr_root, path, events)
      when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    with true <- segment_event?(dvr_root, path, events),
         {:ok, camera_name} <- camera_name_from_path(dvr_root, path) do
      {:ok, camera_name, Path.expand(path)}
    else
      _other -> :ignore
    end
  end

  def route_segment_event(_dvr_root, _path, _events), do: :ignore

  def route_file_event(dvr_root, path, events)
      when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    case route_segment_event(dvr_root, path, events) do
      {:ok, camera_name, segment_path} ->
        {:segment, camera_name, segment_path}

      :ignore ->
        route_hour_dir_event(dvr_root, path, events)
    end
  end

  def route_file_event(_dvr_root, _path, _events), do: :ignore

  @impl true
  def init(_state) do
    Process.flag(:trap_exit, true)

    config = Store.get()
    dvr_root = Path.expand(Config.segments_root(config))

    state = %{
      dvr_root: dvr_root,
      watcher_port: nil,
      watcher_ready?: false,
      retry_ms: @retry_initial_ms,
      pending_segments: %{},
      stale_message_drops: 0
    }

    send(self(), :start_watcher)
    {:ok, state}
  end

  @impl true
  def handle_info(:start_watcher, state) do
    case start_inotify(state.dvr_root) do
      {:ok, watcher_port} ->
        Process.send_after(self(), {:confirm_watcher, watcher_port}, @ready_check_ms)
        {:noreply, %{state | watcher_port: watcher_port, watcher_ready?: false}}

      {:error, reason} ->
        {:noreply, mark_unavailable_and_retry(state, reason)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, watcher_port}, %{watcher_port: watcher_port} = state) do
    if File.dir?(state.dvr_root) and watcher_alive?(watcher_port) do
      mark_all_indexes_available()
      Logger.info("Root segment watcher started for #{state.dvr_root}")

      EventLogStore.append(:info, "Root segment watcher started: #{state.dvr_root}", %{
        source: "segment_watcher",
        event: "segment_watcher_started",
        path: state.dvr_root
      })

      send(self(), :mirror_recent_legacy)
      {:noreply, %{state | watcher_ready?: true, retry_ms: @retry_initial_ms}}
    else
      {:noreply, mark_unavailable_and_retry(state, :watcher_backend_not_ready)}
    end
  end

  @impl true
  def handle_info({:confirm_watcher, _watcher_port}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({watcher_port, {:data, {:eol, line}}}, %{watcher_port: watcher_port} = state) do
    if state.watcher_ready? do
      case parse_inotify_line(line) do
        {:ok, path, events} -> handle_watcher_event(path, events, state)
        :ignore -> {:noreply, state}
      end
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info({watcher_port, {:data, {:noeol, _line}}}, %{watcher_port: watcher_port} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({watcher_port, {:exit_status, status}}, %{watcher_port: watcher_port} = state) do
    {:noreply, mark_unavailable_and_retry(state, {:inotify_exit_status, status})}
  end

  @impl true
  def handle_info({:EXIT, watcher_port, reason}, %{watcher_port: watcher_port} = state) do
    {:noreply, mark_unavailable_and_retry(state, {:watcher_exit, reason})}
  end

  @impl true
  def handle_info({:EXIT, _pid, _reason}, state) do
    {:noreply, state}
  end

  @impl true
  def handle_info({:segment_ready, camera_name, path, retries_left, token}, state) do
    key = {camera_name, path}

    case Map.get(state.pending_segments, key) do
      {_, ^token} ->
        cond do
          not camera_known?(camera_name) ->
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}

          File.regular?(path) ->
            index_ready_segment(camera_name, path)
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}

          retries_left > 0 ->
            timer_ref =
              Process.send_after(
                self(),
                {:segment_ready, camera_name, path, retries_left - 1, token},
                @segment_ready_retry_ms
              )

            {:noreply,
             %{state | pending_segments: Map.put(state.pending_segments, key, {timer_ref, token})}}

          true ->
            Logger.debug("Root segment watcher ignored missing segment #{path}")
            {:noreply, %{state | pending_segments: Map.delete(state.pending_segments, key)}}
        end

      _ ->
        {:noreply, %{state | stale_message_drops: state.stale_message_drops + 1}}
    end
  end

  @impl true
  def handle_info(:mirror_recent_legacy, state) do
    mirror_recent_legacy_segments()
    {:noreply, state}
  end

  @impl true
  def handle_info(_message, state) do
    {:noreply, state}
  end

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       pendingSegments: map_size(state.pending_segments),
       staleMessageDrops: state.stale_message_drops
     }, state}
  end

  def handle_call(_message, _from, state) do
    {:reply, :ok, state}
  end

  defp handle_watcher_event(path, events, state) do
    case route_file_event(state.dvr_root, path, events) do
      {:segment, camera_name, segment_path} ->
        {:noreply, schedule_segment(camera_name, segment_path, state)}

      {:hour_dir, camera_name, hour_key} ->
        notify_hour_dir(camera_name, hour_key)
        {:noreply, state}

      :ignore ->
        {:noreply, state}
    end
  end

  defp mark_unavailable_and_retry(state, reason) do
    stop_watcher(state.watcher_port)
    mark_all_indexes_unavailable(reason)
    Logger.warning("Root segment watcher unavailable for #{state.dvr_root}: #{inspect(reason)}")

    EventLogStore.append(
      :warning,
      "Root segment watcher unavailable for #{state.dvr_root}: #{inspect(reason)}",
      %{
        source: "segment_watcher",
        event: "segment_watcher_unavailable",
        path: state.dvr_root,
        reason: inspect(reason),
        retryMs: state.retry_ms
      }
    )

    Process.send_after(self(), :start_watcher, state.retry_ms)

    %{
      state
      | watcher_port: nil,
        watcher_ready?: false,
        retry_ms: min(state.retry_ms * 2, @retry_max_ms),
        pending_segments: clear_pending_segments(state.pending_segments)
    }
  end

  defp start_inotify(dvr_root) do
    with :ok <- File.mkdir_p(dvr_root),
         true <- File.dir?(dvr_root),
         {:ok, executable} <- inotifywait_executable(),
         watcher_port <- open_inotify_port(executable, dvr_root) do
      {:ok, watcher_port}
    else
      false ->
        {:error, :dvr_root_missing}

      {:error, reason} ->
        {:error, reason}

      unexpected ->
        {:error, unexpected}
    end
  end

  defp inotifywait_executable do
    case System.find_executable("inotifywait") do
      nil -> {:error, :inotifywait_not_found}
      executable -> {:ok, executable}
    end
  end

  defp open_inotify_port(executable, dvr_root) do
    format = Enum.join(["%w", "%e", "%f"], @event_sep)

    event_args =
      @inotify_events
      |> Enum.flat_map(&["-e", &1])

    inotify_args =
      event_args ++
        [
          "--format",
          format,
          "--quiet",
          "-m",
          "-r",
          Path.absname(dvr_root)
        ]

    Port.open(
      {:spawn_executable, ~c"/bin/sh"},
      [
        :binary,
        :stream,
        :exit_status,
        {:line, 16_384},
        {:args,
         [
           "-c",
           "#{executable} \"$0\" \"$@\" & PID=$!; read _; kill -KILL $PID 2>/dev/null"
           | inotify_args
         ]}
      ]
    )
  end

  defp watcher_alive?(watcher_port) when is_port(watcher_port) do
    Port.info(watcher_port) != nil
  end

  defp stop_watcher(nil), do: :ok

  defp stop_watcher(watcher_port) when is_port(watcher_port) do
    Port.close(watcher_port)
  catch
    :exit, _reason -> :ok
  end

  defp segment_event?(dvr_root, path, events)
       when is_binary(dvr_root) and is_binary(path) and is_list(events) do
    StorageLayout.segment_file?(path) and
      not self_indexed_archive_segment?(dvr_root, path) and
      Enum.any?(events, &segment_write_event?/1)
  end

  defp segment_event?(_dvr_root, _path, _events), do: false

  defp self_indexed_archive_segment?(dvr_root, path) do
    with true <- String.ends_with?(String.downcase(Path.basename(path)), ".fmp4"),
         expanded_root = Path.expand(dvr_root),
         expanded_path = Path.expand(path),
         true <- inside_root?(expanded_path, expanded_root),
         relative = Path.relative_to(expanded_path, expanded_root),
         false <- transient_relative?(relative),
         {:ok, %{layout: :ems_lite_fmp4}} <- ems_lite_suffix_entry(relative) do
      true
    else
      _other -> false
    end
  end

  defp transient_relative?(relative) do
    case Path.split(relative) do
      [first | _rest] -> first == FileContract.transient_dir_name()
      _other -> false
    end
  end

  defp ems_lite_suffix_entry(relative) do
    relative
    |> Path.split()
    |> Enum.take(-5)
    |> case do
      [year, month, day, hour, filename] ->
        StorageLayout.segment_entry_from_relative(Path.join([year, month, day, hour, filename]))

      _other ->
        :ignore
    end
  end

  defp segment_write_event?(event), do: event in @segment_write_events

  defp parse_inotify_line(line) when is_binary(line) do
    case String.split(line, @event_sep, trim: true) do
      [dir, flags, file] -> {:ok, Path.join(dir, file), parse_inotify_flags(flags)}
      [path, flags] -> {:ok, path, parse_inotify_flags(flags)}
      _other -> :ignore
    end
  end

  defp parse_inotify_flags(flags) do
    flags
    |> String.split(",", trim: true)
    |> Enum.map(&inotify_flag/1)
  end

  defp inotify_flag("CREATE"), do: :created
  defp inotify_flag("MOVED_TO"), do: :moved_to
  defp inotify_flag("ISDIR"), do: :isdir
  defp inotify_flag("CLOSE_WRITE"), do: :closed
  defp inotify_flag("CLOSE"), do: :closed
  defp inotify_flag(_flag), do: :undefined

  defp route_hour_dir_event(dvr_root, path, events) do
    with true <- hour_dir_event?(path, events),
         {:ok, camera_name, hour_key} <- camera_hour_from_path(dvr_root, path) do
      {:hour_dir, camera_name, hour_key}
    else
      _other -> :ignore
    end
  end

  defp hour_dir_event?(path, events) when is_binary(path) and is_list(events) do
    Enum.member?(events, :isdir) and Enum.any?(events, &hour_dir_write_event?/1)
  end

  defp hour_dir_event?(_path, _events), do: false

  defp hour_dir_write_event?(event), do: event in @hour_dir_events

  defp camera_name_from_path(dvr_root, full_path) do
    expanded_root = Path.expand(dvr_root)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_root),
         relative = Path.relative_to(expanded_full_path, expanded_root),
         {:ok, camera_name, segment_parts} <- camera_segment_parts(Path.split(relative)),
         true <- segment_path_shape?(segment_parts) do
      {:ok, camera_name}
    else
      _other -> :error
    end
  end

  defp camera_segment_parts([first_part, second_part | rest]) do
    if first_part == FileContract.transient_dir_name() do
      {:ok, second_part, rest}
    else
      {:ok, first_part, [second_part | rest]}
    end
  end

  defp camera_segment_parts([camera_name | segment_parts]),
    do: {:ok, camera_name, segment_parts}

  defp camera_segment_parts(_parts), do: :error

  defp segment_path_shape?([day_name, hour_name, filename]) do
    StorageLayout.valid_hour_key?(Path.join([day_name, hour_name])) and
      StorageLayout.segment_file?(filename)
  end

  defp segment_path_shape?([year, month, day, hour_name, filename]) do
    StorageLayout.valid_hour_key?(Path.join([year, month, day, hour_name])) and
      StorageLayout.segment_file?(filename)
  end

  defp segment_path_shape?(_parts), do: false

  defp camera_hour_from_path(dvr_root, full_path) do
    expanded_root = Path.expand(dvr_root)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_root),
         relative = Path.relative_to(expanded_full_path, expanded_root),
         {:ok, camera_name, hour_parts} <- camera_segment_parts(Path.split(relative)),
         true <- hour_parts != [],
         hour_key = Path.join(hour_parts),
         true <- StorageLayout.valid_hour_key?(hour_key) do
      {:ok, camera_name, hour_key}
    else
      _other -> :error
    end
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end

  defp schedule_segment(camera_name, path, state) do
    key = {camera_name, path}
    timer_id = :erlang.unique_integer([:positive, :monotonic])

    if Map.has_key?(state.pending_segments, key) do
      {timer_ref, _token} = Map.get(state.pending_segments, key)
      Process.cancel_timer(timer_ref)
    end

    timer_ref =
      Process.send_after(
        self(),
        {:segment_ready, camera_name, path, @segment_ready_retries, timer_id},
        SimpleMediaServer.segment_watcher_debounce_ms()
      )

    %{state | pending_segments: Map.put(state.pending_segments, key, {timer_ref, timer_id})}
  end

  defp clear_pending_segments(pending_segments) do
    pending_segments
    |> Enum.each(fn {_key, {timer_ref, _token}} -> Process.cancel_timer(timer_ref) end)

    %{}
  end

  defp mark_all_indexes_available do
    Store.cameras()
    |> Enum.each(fn camera ->
      SegmentIndex.watcher_available(camera.name)
      SegmentIndex.archive_changed(camera.name, :watcher_started)
    end)
  end

  defp mark_all_indexes_unavailable(reason) do
    Store.cameras()
    |> Enum.each(fn camera -> SegmentIndex.watcher_unavailable(camera.name, reason) end)
  end

  defp mirror_recent_legacy_segments do
    config = Store.get()

    config.cameras
    |> Enum.filter(&Config.ems_lite_mirror_enabled?(config, &1))
    |> Enum.each(&mirror_recent_legacy_segments(config, &1))
  end

  defp mirror_recent_legacy_segments(config, camera) do
    summary =
      config
      |> FileContract.legacy_input_camera_paths(camera)
      |> Enum.flat_map(&recent_legacy_segment_paths/1)
      |> Enum.reduce(%{mirrored: 0, indexed: 0, errors: 0}, fn path, summary ->
        mirror_or_index_recent_legacy_segment(config, camera, path, summary)
      end)

    if summary.mirrored > 0 or summary.indexed > 0 or summary.errors > 0 do
      EventLogStore.append(
        :info,
        "EMS-lite startup mirror reconciled recent legacy segments: #{camera.name}",
        %{
          source: "ems_lite_mirror",
          event: "ems_lite_startup_reconcile",
          camera: camera.name,
          mirrored: summary.mirrored,
          indexed: summary.indexed,
          errors: summary.errors
        }
      )
    end
  end

  defp recent_legacy_segment_paths(camera_path) do
    camera_path
    |> StorageLayout.list_hour_dirs()
    |> Enum.filter(&legacy_hour?/1)
    |> Enum.sort_by(& &1.hour_key, :desc)
    |> Enum.take(@startup_mirror_hours)
    |> Enum.flat_map(fn %{path: hour_path} ->
      hour_path
      |> safe_ls()
      |> Enum.sort(:desc)
      |> Enum.map(&Path.join(hour_path, &1))
      |> Enum.filter(&legacy_segment?(camera_path, &1))
    end)
    |> Enum.take(@startup_mirror_max_segments_per_camera)
    |> Enum.reverse()
  end

  defp mirror_or_index_recent_legacy_segment(config, camera, path, summary) do
    case mirrored_path_for_legacy(config, camera, path) do
      {:ok, mirrored_path} ->
        if File.regular?(mirrored_path) do
          SegmentIndex.segment_created(camera.name, mirrored_path)
          Map.update!(summary, :indexed, &(&1 + 1))
        else
          mirror_recent_legacy_segment(config, camera, path, summary)
        end

      :error ->
        summary
    end
  end

  defp mirror_recent_legacy_segment(config, camera, path, summary) do
    case EmsLiteMirror.mirror_segment(config, camera, path) do
      {:ok, mirrored_path} ->
        EmsLiteMirrorStats.record_success(camera.name, path, mirrored_path)
        SegmentIndex.segment_created(camera.name, mirrored_path)
        prune_mirrored_legacy(config, camera, path)
        Map.update!(summary, :mirrored, &(&1 + 1))

      {:error, reason} ->
        EmsLiteMirrorStats.record_failure(camera.name, path, reason)

        Logger.warning(
          "EMS-lite startup mirror failed for #{camera.name} segment #{path}: #{inspect(reason)}"
        )

        Map.update!(summary, :errors, &(&1 + 1))

      _other ->
        summary
    end
  end

  defp mirrored_path_for_legacy(config, camera, path) do
    archive_camera_path = FileContract.archive_camera_path(config, camera)

    with {:ok, %{entry: %{unix: unix}}} <- FileContract.legacy_input_segment(config, camera, path),
         {:ok, relative} <- StorageLayout.ems_lite_relative_for_unix(unix) do
      {:ok, Path.join(archive_camera_path, relative)}
    else
      _other -> :error
    end
  end

  defp legacy_hour?(%{hour_key: hour_key}) do
    match?([_day, _hour], String.split(hour_key, "/", trim: true))
  end

  defp legacy_segment?(camera_path, path) do
    match?(
      {:ok, %{layout: :legacy_m4s}},
      StorageLayout.segment_entry_from_path(camera_path, path)
    )
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end

  defp notify_hour_dir(camera_name, hour_key) do
    if camera_known?(camera_name) do
      SegmentIndex.archive_changed(camera_name, "hour directory appeared: #{hour_key}")
    end
  end

  defp prune_mirrored_legacy(config, camera, path) do
    if config.ems_lite_prune_mirrored_legacy_enabled do
      case EmsLiteLegacyPrune.prune_path(config, camera, path) do
        :deleted ->
          :ok

        :kept ->
          :ok

        {:error, reason} ->
          Logger.warning(
            "EMS-lite immediate legacy prune failed for #{camera.name} segment #{path}: #{inspect(reason)}"
          )
      end
    else
      :ok
    end
  end

  defp index_ready_segment(camera_name, path) do
    config = Store.get()

    with {:ok, camera} <- Config.fetch_camera(config, camera_name) do
      case EmsLiteMirror.mirror_segment(config, camera, path) do
        {:ok, mirrored_path} ->
          EmsLiteMirrorStats.record_success(camera_name, path, mirrored_path)
          SegmentIndex.segment_created(camera_name, mirrored_path)
          prune_mirrored_legacy(config, camera, path)

        :disabled ->
          SegmentIndex.segment_created(camera_name, path)

        :ignore ->
          SegmentIndex.segment_created(camera_name, path)

        {:error, reason} ->
          EmsLiteMirrorStats.record_failure(camera_name, path, reason)

          Logger.warning(
            "EMS-lite mirror failed for #{camera_name} segment #{path}: #{inspect(reason)}"
          )

          EventLogStore.append(
            :warning,
            "EMS-lite mirror failed for #{camera_name}: #{inspect(reason)}",
            %{
              source: "ems_lite_mirror",
              event: "ems_lite_mirror_failed",
              camera: camera_name,
              path: path,
              reason: inspect(reason)
            }
          )

          SegmentIndex.segment_created(camera_name, path)
      end
    end
  end

  defp camera_known?(camera_name) do
    match?({:ok, _camera}, Store.fetch_camera(camera_name))
  end
end
