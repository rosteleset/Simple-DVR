defmodule SesameDvr.Storage.CameraIndexDirtyJournal do
  @moduledoc false

  use GenServer

  import Bitwise, only: [band: 2]

  require Logger

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.RawFileIO

  @dir ".sesame-dvr/camera-index-dirty"
  @call_timeout_ms 5_000
  @default_flush_interval_ms 500
  @cidx_recovery_hint_version 3
  @cidx_recovery_hint_cleanup_source :cidx_recovery_hint_cleanup
  @compact_put_version 2
  @compact_put_version_v1 1
  @nil_int -1

  def start_link(opts \\ []) do
    if enabled?(opts),
      do: GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__)),
      else: :ignore
  end

  def put_entry(entry, opts \\ [])

  def put_entry(entry, opts) when is_map(entry) do
    if enabled?(opts) do
      case pid() do
        nil -> put_entry_direct(entry, opts)
        _pid -> safe_call({:put_entry, entry, opts}, fn -> :ok end)
      end
    else
      :ok
    end
  end

  def put_entry(_entry, _opts), do: :ok

  # Cycle-file journal is a best-effort crash recovery checkpoint. Runtime
  # materialization batches are still selected from the live pending cache.
  def ack_delta(_delta, _opts \\ []), do: :ok

  def rotate_cycle(volumes, opts \\ [])

  def rotate_cycle(volumes, opts) when is_list(volumes) do
    if enabled?(opts) do
      case pid() do
        nil -> empty_cycle()
        _pid -> safe_call({:rotate_cycle, volumes, opts}, fn -> empty_cycle() end)
      end
    else
      empty_cycle()
    end
  end

  def rotate_cycle(_volumes, _opts), do: empty_cycle()

  def begin_cycle(volumes, opts \\ [])

  def begin_cycle(volumes, opts) when is_list(volumes) do
    if enabled?(opts) do
      case pid() do
        nil -> begin_cycle_direct(volumes, opts)
        _pid -> safe_call({:begin_cycle, volumes, opts}, fn -> empty_cycle() end)
      end
    else
      empty_cycle()
    end
  end

  def begin_cycle(_volumes, _opts), do: empty_cycle()

  def finish_cycle(cycle, opts \\ [])

  def finish_cycle(%{files: files}, opts) when is_list(files) do
    if enabled?(opts) do
      case pid() do
        nil -> finish_cycle_direct(files, opts)
        _pid -> safe_call({:finish_cycle, files, opts}, fn -> :ok end)
      end
    else
      :ok
    end
  end

  def finish_cycle(_cycle, _opts), do: :ok

  def replay_volumes(volumes, opts \\ []) when is_list(volumes) do
    if enabled?(opts) do
      started_ms = monotonic_ms()

      Logger.info(
        "camera index recovery hint replay starting volumes=#{length(volumes)} native_cidx_materializer=#{native_cidx_materializer_enabled?(opts)}"
      )

      Enum.reduce(volumes, replay_empty_stats(), fn volume, stats ->
        merge_replay_stats(stats, replay_volume(volume, opts))
      end)
      |> tap(fn stats ->
        Logger.info(
          "camera index recovery hint replay completed volumes=#{length(volumes)} pending_cameras=#{stats.pendingCameras} pending_hours=#{stats.pendingHours} elapsed_ms=#{elapsed_ms(started_ms)}"
        )
      end)
    else
      replay_empty_stats()
    end
  end

  def replay_volume(volume, opts \\ [])

  def replay_volume(%Volume{} = volume, opts) do
    if enabled?(opts) do
      case pid() do
        nil ->
          replay_volume_direct(volume, opts)

        _pid ->
          safe_call({:replay_volume, volume, opts}, fn -> replay_volume_direct(volume, opts) end)
      end
    else
      replay_empty_stats()
    end
  end

  def replay_volume(_volume, _opts), do: replay_empty_stats()

  def rotate_materialization_slice(volumes, opts \\ [])

  def rotate_materialization_slice(volumes, opts) when is_list(volumes) do
    volumes
    |> Enum.flat_map(&rotate_hint_slice_files(&1, opts))
    |> Enum.uniq()
    |> cycle_from_files(opts)
  end

  def rotate_materialization_slice(_volumes, _opts), do: empty_cycle()

  def finish_materialization_slice(slice, opts \\ [])

  def finish_materialization_slice(%{files: files}, opts) when is_list(files) do
    enqueue_hint_delete_tasks(files, opts)
  end

  def finish_materialization_slice(_slice, _opts), do: :ok

  def compact_volume(volume, opts \\ [])

  def compact_volume(%Volume{} = volume, opts) do
    if enabled?(opts) do
      cycle = begin_cycle([volume], opts)

      if dirty_cycle_empty?(cycle) do
        finish_cycle(cycle, opts)
      else
        :ok
      end
    else
      :ok
    end
  end

  def compact_volume(_volume, _opts), do: :ok

  def pid, do: Process.whereis(__MODULE__)

  def stats(timeout \\ 500) do
    case pid() do
      nil ->
        %{
          running: false,
          status: "unavailable",
          enabled: enabled?([]),
          flushIntervalMs: flush_interval_ms([])
        }

      _pid ->
        safe_call(
          :stats,
          fn ->
            %{
              running: true,
              status: "unavailable",
              enabled: enabled?([]),
              flushIntervalMs: flush_interval_ms([])
            }
          end,
          timeout
        )
    end
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       active_paths: %{},
       buffers: %{},
       buffer_io_opts: %{},
       ensured_dirs: MapSet.new(),
       flush_timer: nil,
       flush_interval_ms: flush_interval_ms(opts)
     }}
  end

  @impl true
  def handle_call({:put_entry, entry, opts}, _from, state) do
    case dirty_put_record(entry) do
      nil ->
        {:reply, :ok, state}

      record ->
        {path, state} = active_path_for_entry(entry, state)
        state = enqueue_record(path, record, opts, state)
        {:reply, :ok, state}
    end
  end

  def handle_call({:begin_cycle, volumes, opts}, _from, state) do
    {cycle, state} = begin_cycle_state(volumes, opts, state)
    {:reply, cycle, state}
  end

  def handle_call({:rotate_cycle, volumes, opts}, _from, state) do
    {cycle, state} = rotate_cycle_state(volumes, opts, state)
    {:reply, cycle, state}
  end

  def handle_call({:finish_cycle, files, opts}, _from, state) do
    state = flush_and_close_paths(files, state, opts)
    :ok = finish_cycle_direct(files, opts)
    {:reply, :ok, state}
  end

  def handle_call({:replay_volume, %Volume{} = volume, opts}, _from, state) do
    state = flush_and_close_roots([volume.root], state, opts)
    {:reply, replay_volume_direct(volume, opts), state}
  end

  def handle_call(:stats, _from, state) do
    {:reply, journal_stats(state), state}
  end

  @impl true
  def handle_info(:flush, state) do
    state =
      %{state | flush_timer: nil}
      |> flush_buffers()

    {:noreply, state}
  end

  defp put_entry_direct(entry, opts) do
    with record when not is_nil(record) <- dirty_put_record(entry),
         %{volume_root: root} when is_binary(root) <- entry do
      root
      |> fallback_active_path()
      |> append_record(record, opts)
    else
      _missing -> :ok
    end
  end

  defp begin_cycle_direct(volumes, opts) do
    volumes
    |> Enum.flat_map(&cycle_files_for_volume(&1, opts))
    |> cycle_from_files(opts)
  end

  defp begin_cycle_state(volumes, opts, state) do
    roots =
      volumes
      |> Enum.flat_map(fn
        %Volume{root: root} when is_binary(root) -> [root]
        _volume -> []
      end)

    state = flush_and_close_roots(roots, state, opts)

    {files, active_paths} =
      Enum.reduce(volumes, {[], state.active_paths}, fn
        %Volume{root: root} = volume, {files, active_paths} when is_binary(root) ->
          old_files = cycle_files_for_volume(volume, opts)
          new_active_path = new_cycle_path(root)
          {files ++ old_files, Map.put(active_paths, root, new_active_path)}

        _volume, acc ->
          acc
      end)

    {cycle_from_files(files, opts), %{state | active_paths: active_paths}}
  end

  defp rotate_cycle_state(volumes, opts, state) do
    roots =
      volumes
      |> Enum.flat_map(fn
        %Volume{root: root} when is_binary(root) -> [root]
        _volume -> []
      end)

    state = flush_and_close_roots(roots, state, opts)

    {files, active_paths} =
      Enum.reduce(volumes, {[], state.active_paths}, fn
        %Volume{root: root} = volume, {files, active_paths} when is_binary(root) ->
          old_files = cycle_files_for_volume(volume, opts)
          new_active_path = new_cycle_path(root)
          {files ++ old_files, Map.put(active_paths, root, new_active_path)}

        _volume, acc ->
          acc
      end)

    cycle = %{empty_cycle() | id: System.unique_integer([:positive]), files: Enum.uniq(files)}
    {cycle, %{state | active_paths: active_paths}}
  end

  defp cycle_from_files(files, opts) when is_list(files) do
    files = Enum.uniq(files)
    records = Enum.flat_map(files, &read_records(&1, opts))
    pending = reduce_records(records)

    %{
      id: System.unique_integer([:positive]),
      files: files,
      keys: pending_keys(pending),
      records: length(records)
    }
  end

  defp active_path_for_entry(%{volume_root: root}, state) when is_binary(root) do
    case Map.fetch(state.active_paths, root) do
      {:ok, path} ->
        {path, state}

      :error ->
        path = new_cycle_path(root)
        {path, %{state | active_paths: Map.put(state.active_paths, root, path)}}
    end
  end

  defp active_path_for_entry(_entry, state), do: {nil, state}

  defp enqueue_record(nil, _record, _opts, state), do: state

  defp enqueue_record(path, record, opts, state) when is_binary(path) do
    frame = encode_frame(record)

    state
    |> update_in([:buffers], fn buffers ->
      Map.update(buffers, path, [frame], &[frame | &1])
    end)
    |> update_in([:buffer_io_opts], fn buffer_io_opts ->
      Map.put_new(buffer_io_opts, path, io_opts(path, opts))
    end)
    |> ensure_flush_timer()
  end

  defp ensure_flush_timer(%{flush_timer: nil, flush_interval_ms: interval_ms} = state) do
    %{state | flush_timer: Process.send_after(self(), :flush, interval_ms)}
  end

  defp ensure_flush_timer(state), do: state

  defp append_record(nil, _record, _opts), do: :ok

  defp append_record(path, record, opts) when is_binary(path) do
    frame = encode_frame(record)

    with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(path, opts)),
         :ok <- RawFileIO.append(path, frame, io_opts(path, opts)) do
      :ok
    else
      _error -> :ok
    end
  catch
    _kind, _reason -> :ok
  end

  defp encode_frame(record) do
    payload = encode_payload(record)
    <<byte_size(payload)::32, payload::binary>>
  end

  defp encode_payload({:put, fields} = record) when is_map(fields) do
    with {:ok, state_byte} <- compact_state_byte(Map.get(fields, :state)),
         {:ok, generation} <- compact_int(Map.get(fields, :generation)),
         {:ok, hour_generation} <- compact_optional_int(Map.get(fields, :hour_generation)),
         {:ok, queued_ms} <- compact_optional_int(Map.get(fields, :queued_ms)),
         {:ok, strings} <- compact_strings(fields),
         {:ok, hour_index_payload} <- compact_hour_index_payload(Map.get(fields, :hour_index)) do
      flags = if Map.get(fields, :skip_volume_index?, false), do: 1, else: 0
      [volume_id, volume_root, camera, hour_key, hour_path] = strings

      <<
        @compact_put_version,
        state_byte,
        flags,
        generation::signed-64,
        hour_generation::signed-64,
        queued_ms::signed-64,
        byte_size(volume_id)::16,
        byte_size(volume_root)::16,
        byte_size(camera)::16,
        byte_size(hour_key)::16,
        byte_size(hour_path)::16,
        byte_size(hour_index_payload)::32,
        volume_id::binary,
        volume_root::binary,
        camera::binary,
        hour_key::binary,
        hour_path::binary,
        hour_index_payload::binary
      >>
    else
      _fallback -> :erlang.term_to_binary(record)
    end
  end

  defp encode_payload(record), do: :erlang.term_to_binary(record)

  defp compact_state_byte(:present), do: {:ok, 1}
  defp compact_state_byte(:deleted), do: {:ok, 2}
  defp compact_state_byte(_state), do: :error

  defp compact_state(1), do: {:ok, :present}
  defp compact_state(2), do: {:ok, :deleted}
  defp compact_state(_state), do: :error

  defp compact_int(value) when is_integer(value), do: {:ok, value}
  defp compact_int(_value), do: :error

  defp compact_optional_int(value) when is_integer(value), do: {:ok, value}
  defp compact_optional_int(nil), do: {:ok, @nil_int}
  defp compact_optional_int(_value), do: :error

  defp expand_optional_int(@nil_int), do: nil
  defp expand_optional_int(value), do: value

  defp compact_hour_index_payload(%{} = hour_index) do
    payload =
      hour_index
      |> Map.drop([:segments])
      |> :erlang.term_to_binary()

    if byte_size(payload) <= 4_294_967_295 do
      {:ok, payload}
    else
      :error
    end
  end

  defp compact_hour_index_payload(_hour_index), do: {:ok, ""}

  defp compact_strings(fields) do
    strings =
      [
        Map.get(fields, :volume_id),
        Map.get(fields, :volume_root),
        Map.get(fields, :camera),
        Map.get(fields, :hour_key),
        Map.get(fields, :hour_path)
      ]

    if Enum.all?(strings, &(is_binary(&1) and byte_size(&1) <= 65_535)) do
      {:ok, strings}
    else
      :error
    end
  end

  defp finish_cycle_direct(files, opts) when is_list(files) do
    Enum.each(files, &RawFileIO.rm(&1, io_opts(&1, opts)))
    :ok
  catch
    _kind, _reason -> :ok
  end

  defp replay_volume_direct(%Volume{} = volume, opts) do
    started_ms = monotonic_ms()
    files = cycle_files_for_volume(volume, opts)
    file_count = length(files)

    Logger.info(
      "camera index recovery hint replay volume started volume_id=#{volume.id} root=#{volume.root} files=#{file_count}"
    )

    read_started_ms = monotonic_ms()
    records = records_from_files(files, opts)

    Logger.info(
      "camera index recovery hint replay volume read volume_id=#{volume.id} files=#{file_count} records=#{length(records)} elapsed_ms=#{elapsed_ms(read_started_ms)}"
    )

    reduce_started_ms = monotonic_ms()
    pending = reduce_records(records)
    expected_pending_hours = pending_hour_count(pending)

    Logger.info(
      "camera index recovery hint replay volume reduced volume_id=#{volume.id} pending_cameras=#{map_size(pending)} pending_hours=#{expected_pending_hours} elapsed_ms=#{elapsed_ms(reduce_started_ms)}"
    )

    restore_started_ms = monotonic_ms()
    stats = restore_pending_entries(pending, volume, opts)

    Logger.info(
      "camera index recovery hint replay volume restored volume_id=#{volume.id} pending_cameras=#{stats.pendingCameras} pending_hours=#{stats.pendingHours} expected_pending_hours=#{expected_pending_hours} elapsed_ms=#{elapsed_ms(restore_started_ms)}"
    )

    if stats.pendingHours >= expected_pending_hours do
      cleanup_started_ms = monotonic_ms()
      finish_cycle_direct(files, opts)

      Logger.info(
        "camera index recovery hint replay volume cleaned volume_id=#{volume.id} files=#{file_count} elapsed_ms=#{elapsed_ms(cleanup_started_ms)}"
      )
    else
      Logger.warning(
        "camera index recovery hint replay volume kept hints volume_id=#{volume.id} restored_pending_hours=#{stats.pendingHours} expected_pending_hours=#{expected_pending_hours}"
      )
    end

    Logger.info(
      "camera index recovery hint replay volume completed volume_id=#{volume.id} elapsed_ms=#{elapsed_ms(started_ms)}"
    )

    stats
  end

  defp flush_and_close_roots(roots, state, opts) when is_list(roots) do
    paths =
      state.active_paths
      |> Enum.flat_map(fn
        {root, path} ->
          if root in roots, do: [path], else: []

        _other ->
          []
      end)

    flush_and_close_paths(paths, state, opts)
  end

  defp flush_and_close_paths(paths, state, opts) when is_list(paths) do
    paths = Enum.uniq(paths)
    flush_buffers(state, paths, opts)
  end

  defp flush_buffers(state, paths \\ nil, opts \\ [])

  defp flush_buffers(%{buffers: buffers} = state, nil, opts) when map_size(buffers) == 0 do
    _ = opts
    state
  end

  defp flush_buffers(%{buffers: buffers} = state, nil, opts) do
    flush_buffers(state, Map.keys(buffers), opts)
  end

  defp flush_buffers(state, paths, opts) when is_list(paths) do
    Enum.reduce(paths, state, fn path, acc ->
      case Map.pop(acc.buffers, path) do
        {nil, _buffers} ->
          acc

        {frames, buffers} when is_list(frames) ->
          {path_io_opts, buffer_io_opts} =
            Map.pop(acc.buffer_io_opts, path, io_opts(path, opts))

          payload = frames |> Enum.reverse() |> IO.iodata_to_binary()

          case write_buffer(path, payload, path_io_opts, acc) do
            {:ok, next} ->
              %{next | buffers: buffers, buffer_io_opts: buffer_io_opts}

            {:error, next} ->
              # Keep the records in memory and retry on the next flush tick.
              %{
                next
                | buffers: Map.put(buffers, path, frames),
                  buffer_io_opts: Map.put(buffer_io_opts, path, path_io_opts)
              }
              |> ensure_flush_timer()
          end
      end
    end)
  end

  defp write_buffer(_path, "", _path_io_opts, state), do: {:ok, state}

  defp write_buffer(path, payload, path_io_opts, state) do
    with {:ok, state} <- ensure_dir(path, state, path_io_opts),
         :ok <- RawFileIO.append(path, payload, path_io_opts) do
      {:ok, state}
    else
      _error -> {:error, state}
    end
  catch
    _kind, _reason -> {:error, state}
  end

  defp ensure_dir(path, %{ensured_dirs: ensured_dirs} = state, path_io_opts) do
    dir = Path.dirname(path)

    if MapSet.member?(ensured_dirs, dir) do
      {:ok, state}
    else
      case RawFileIO.mkdir_p(dir, path_io_opts) do
        :ok -> {:ok, %{state | ensured_dirs: MapSet.put(ensured_dirs, dir)}}
        _error -> {:error, state}
      end
    end
  end

  defp records_from_files(files, opts) when is_list(files),
    do: Enum.flat_map(files, &read_records(&1, opts))

  defp cycle_files_for_volume(%Volume{root: root}, _opts) when is_binary(root) do
    root
    |> journal_paths()
    |> Enum.sort()
  end

  defp cycle_files_for_volume(_volume, _opts), do: []

  defp journal_paths(root) do
    dir = Path.join(root, @dir)

    case RawFileIO.ls_optional(dir) do
      {:ok, entries} ->
        entries
        |> Enum.filter(&String.ends_with?(&1, ".log"))
        |> Enum.map(&Path.join(dir, &1))

      _other ->
        []
    end
  end

  defp rotate_hint_slice_files(%Volume{} = volume, opts) do
    cycle_files_for_volume(volume, opts) ++ rotate_native_hint_files(volume)
  end

  defp rotate_hint_slice_files(_volume, _opts), do: []

  defp rotate_native_hint_files(%Volume{root: root}) when is_binary(root) do
    FFmpegIngest.actual_index_cidx_recovery_hint_rotate(root)
  end

  defp rotate_native_hint_files(_volume), do: []

  defp enqueue_hint_delete_tasks([], _opts), do: :ok

  defp enqueue_hint_delete_tasks(paths, opts) when is_list(paths) do
    tasks =
      Enum.map(paths, fn path ->
        %{
          type: :file,
          path: path,
          bytes: 0,
          metric: @cidx_recovery_hint_cleanup_source,
          source: @cidx_recovery_hint_cleanup_source
        }
      end)

    case Keyword.get(opts, :delete_queue_fun) do
      fun when is_function(fun, 1) ->
        fun.(tasks)

      _other ->
        DeleteQueue.enqueue_many_async(tasks, bypass_queue_limits?: true)
    end
  catch
    _kind, _reason -> :ok
  end

  defp read_records(path, _opts) do
    case RawFileIO.read_optional(path) do
      {:ok, binary} when is_binary(binary) -> decode_frames(binary, [])
      _missing_or_error -> []
    end
  end

  defp decode_frames(<<size::32, rest::binary>>, acc) when byte_size(rest) >= size do
    <<payload::binary-size(size), tail::binary>> = rest

    record = decode_payload(payload)

    decode_frames(tail, maybe_cons(record, acc))
  end

  defp decode_frames(_tail, acc), do: Enum.reverse(acc)

  defp decode_payload(<<
         @cidx_recovery_hint_version,
         state_byte,
         generation::unsigned-64,
         queued_ms::signed-64,
         volume_id_size::16,
         volume_root_size::16,
         camera_size::16,
         hour_key_size::16,
         hour_path_size::16,
         hidx_path_size::16,
         strings::binary
       >>) do
    with {:ok, state} <- compact_state(state_byte),
         {:ok, volume_id, strings} <- take_string(strings, volume_id_size),
         {:ok, volume_root, strings} <- take_string(strings, volume_root_size),
         {:ok, camera, strings} <- take_string(strings, camera_size),
         {:ok, hour_key, strings} <- take_string(strings, hour_key_size),
         {:ok, hour_path, strings} <- take_string(strings, hour_path_size),
         {:ok, hidx_path, <<>>} <- take_string(strings, hidx_path_size) do
      {:put,
       %{
         state: state,
         volume_id: volume_id,
         volume_root: volume_root,
         camera: camera,
         hour_key: hour_key,
         hour_path: hour_path,
         hidx_path: hidx_path,
         generation: generation,
         hour_generation: generation,
         hour_index: nil,
         skip_volume_index?: false,
         queued_ms: queued_ms
       }}
    else
      _invalid -> nil
    end
  end

  defp decode_payload(<<
         @compact_put_version,
         state_byte,
         flags,
         generation::signed-64,
         hour_generation::signed-64,
         queued_ms::signed-64,
         volume_id_size::16,
         volume_root_size::16,
         camera_size::16,
         hour_key_size::16,
         hour_path_size::16,
         hour_index_size::32,
         strings::binary
       >>) do
    with {:ok, state} <- compact_state(state_byte),
         {:ok, volume_id, strings} <- take_string(strings, volume_id_size),
         {:ok, volume_root, strings} <- take_string(strings, volume_root_size),
         {:ok, camera, strings} <- take_string(strings, camera_size),
         {:ok, hour_key, strings} <- take_string(strings, hour_key_size),
         {:ok, hour_path, strings} <- take_string(strings, hour_path_size),
         {:ok, hour_index_payload, <<>>} <- take_string(strings, hour_index_size) do
      {:put,
       %{
         state: state,
         volume_id: volume_id,
         volume_root: volume_root,
         camera: camera,
         hour_key: hour_key,
         hour_path: hour_path,
         generation: generation,
         hour_generation: expand_optional_int(hour_generation),
         hour_index: expand_hour_index_payload(hour_index_payload),
         skip_volume_index?: band(flags, 1) == 1,
         queued_ms: expand_optional_int(queued_ms)
       }}
    else
      _invalid -> nil
    end
  end

  defp decode_payload(<<
         @compact_put_version_v1,
         state_byte,
         flags,
         generation::signed-64,
         hour_generation::signed-64,
         queued_ms::signed-64,
         volume_id_size::16,
         volume_root_size::16,
         camera_size::16,
         hour_key_size::16,
         hour_path_size::16,
         strings::binary
       >>) do
    with {:ok, state} <- compact_state(state_byte),
         {:ok, volume_id, strings} <- take_string(strings, volume_id_size),
         {:ok, volume_root, strings} <- take_string(strings, volume_root_size),
         {:ok, camera, strings} <- take_string(strings, camera_size),
         {:ok, hour_key, strings} <- take_string(strings, hour_key_size),
         {:ok, hour_path, <<>>} <- take_string(strings, hour_path_size) do
      {:put,
       %{
         state: state,
         volume_id: volume_id,
         volume_root: volume_root,
         camera: camera,
         hour_key: hour_key,
         hour_path: hour_path,
         generation: generation,
         hour_generation: expand_optional_int(hour_generation),
         skip_volume_index?: band(flags, 1) == 1,
         queued_ms: expand_optional_int(queued_ms)
       }}
    else
      _invalid -> nil
    end
  end

  defp decode_payload(payload) do
    try do
      :erlang.binary_to_term(payload)
    rescue
      _ -> nil
    end
  end

  defp expand_hour_index_payload(""), do: nil

  defp expand_hour_index_payload(payload) when is_binary(payload) do
    case decode_payload(payload) do
      %{} = hour_index -> Map.drop(hour_index, [:segments])
      _other -> nil
    end
  end

  defp take_string(binary, size)
       when is_integer(size) and size >= 0 and byte_size(binary) >= size do
    <<value::binary-size(size), rest::binary>> = binary
    {:ok, value, rest}
  end

  defp take_string(_binary, _size), do: :error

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

      # Backward compatibility with the first sharded put/ack journal.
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

  defp pending_keys(pending) when is_map(pending) do
    pending
    |> Enum.flat_map(fn
      {{volume_id, camera}, %{entries: entries}} when map_size(entries) > 0 ->
        [{volume_id, camera}]

      _other ->
        []
    end)
    |> Enum.sort()
  end

  defp pending_hour_count(pending) when is_map(pending) do
    Enum.reduce(pending, 0, fn
      {_key, %{entries: entries}}, acc when is_map(entries) -> acc + map_size(entries)
      _other, acc -> acc
    end)
  end

  defp restore_pending_entries(pending, %Volume{} = volume, opts) when is_map(pending) do
    if native_cidx_materializer_enabled?(opts) do
      restore_hidx_pointers(pending, volume, opts)
    else
      restore_legacy_pending_entries(pending, volume, opts)
    end
  end

  defp restore_legacy_pending_entries(pending, %Volume{} = volume, opts) when is_map(pending) do
    Enum.reduce(pending, replay_empty_stats(), fn
      {{volume_id, camera}, %{entries: entries}}, stats ->
        restored_entries =
          entries
          |> Map.values()
          |> Enum.flat_map(&restore_entry(&1, volume, opts))
          |> Enum.map(&put_restore_writer_id(&1, volume))

        if restored_entries == [] do
          stats
        else
          :ok = restore_camera_delta(volume_id, camera, restored_entries, volume, opts)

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

  defp restore_hidx_pointers(pending, %Volume{} = volume, opts) when is_map(pending) do
    Enum.reduce(pending, replay_empty_stats(), fn
      {{_volume_id, _camera}, %{entries: entries}}, stats ->
        restored =
          entries
          |> Map.values()
          |> Enum.count(&restore_hidx_pointer(&1, volume, opts))

        if restored > 0 do
          %{
            stats
            | pendingCameras: stats.pendingCameras + 1,
              pendingHours: stats.pendingHours + restored
          }
        else
          stats
        end

      _other, stats ->
        stats
    end)
  end

  defp restore_entry(%{state: :deleted} = entry, _volume, _opts), do: [entry]

  defp restore_entry(%{state: :present, hour_index: %{} = hour_index} = entry, _volume, _opts) do
    [
      entry
      |> Map.put(:hour_index, Map.drop(hour_index, [:segments]))
      |> Map.put(:hour_generation, Map.get(hour_index, :generation))
    ]
  end

  defp restore_entry(
         %{state: :present, camera: camera, hour_key: hour_key, hour_path: hour_path} = entry,
         %Volume{} = volume,
         opts
       )
       when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    snapshot_opts =
      opts
      |> Keyword.put(:persist_cidx_journal?, false)
      |> maybe_put_hidx_path(Map.get(entry, :hidx_path))

    case ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path, snapshot_opts) do
      {:ok,
       %{hour_index: %{} = hour_index, generation: generation, hour_path: snapshot_hour_path}} ->
        [
          entry
          |> Map.put(:hour_path, snapshot_hour_path)
          |> Map.put(:generation, max(Map.get(entry, :generation, 0), generation))
          |> Map.put(:hour_generation, Map.get(hour_index, :generation))
          |> Map.put(:hour_index, Map.drop(hour_index, [:segments]))
        ]

      {:deleted, _deleted} ->
        [Map.put(entry, :state, :deleted)]

      _not_found_or_error ->
        []
    end
  end

  defp restore_entry(_entry, _volume, _opts), do: []

  defp restore_hidx_pointer(
         %{camera: camera, hour_key: hour_key, hour_path: hour_path} = entry,
         %Volume{} = volume,
         opts
       )
       when is_binary(camera) and is_binary(hour_key) and is_binary(hour_path) do
    snapshot_opts =
      opts
      |> Keyword.put(:persist_cidx_journal?, false)
      |> Keyword.put(:hidx_absent_as_deleted?, true)
      |> maybe_put_hidx_path(Map.get(entry, :hidx_path))

    case ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path, snapshot_opts) do
      {:ok, %{hour_index: %{} = _hour_index}} -> true
      {:deleted, _deleted} -> true
      _not_found_or_error -> false
    end
  end

  defp restore_hidx_pointer(_entry, _volume, _opts), do: false

  defp maybe_put_hidx_path(opts, path) when is_binary(path) and path != "",
    do: Keyword.put_new(opts, :hidx_path, path)

  defp maybe_put_hidx_path(opts, _path), do: opts

  defp put_restore_writer_id(entry, %Volume{} = volume) when is_map(entry) do
    Map.put_new(entry, :writer_id, HourIndex.writer_id_for_volume(volume))
  end

  defp restore_camera_delta(volume_id, camera, entries, volume, opts) do
    case restore_native_camera_delta(entries, opts) do
      :ok ->
        :ok

      {:fallback, fallback_entries} ->
        HourIndexCache.restore_camera_delta(
          volume_id,
          camera,
          fallback_entries,
          restore_opts(volume, opts)
        )
    end
  end

  defp restore_native_camera_delta(entries, opts) when is_list(entries) do
    if native_cidx_materializer_enabled?(opts) do
      restore_native_actual_camera_delta(entries)
    else
      {:fallback, entries}
    end
  end

  defp restore_native_actual_camera_delta(entries) do
    case ActualIndexState.restore_cidx_actual_entries(entries) do
      {:ok, restored} when restored > 0 ->
        :ok

      {:ok, _restored} ->
        {:fallback, entries}

      _unavailable ->
        restore_native_intent_camera_delta(entries)
    end
  end

  defp restore_native_intent_camera_delta(entries) do
    case CameraIndexCidx.native_intent_stats() do
      {:ok, _stats} ->
        fallback_entries =
          Enum.reduce(entries, [], fn entry, acc ->
            case CameraIndexCidx.enqueue_native_intent(entry) do
              :ok -> acc
              _unavailable -> [entry | acc]
            end
          end)

        if fallback_entries == [] do
          :ok
        else
          {:fallback, Enum.reverse(fallback_entries)}
        end

      _unavailable ->
        {:fallback, entries}
    end
  end

  defp native_cidx_materializer_enabled?(opts) do
    Keyword.get_lazy(opts, :native_cidx_materializer, fn ->
      RuntimeEnv.app_env_bool(:native_cidx_materializer_enabled, false)
    end)
  end

  defp monotonic_ms, do: System.monotonic_time(:millisecond)

  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)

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
        hour_index: Map.get(entry, :hour_index),
        skip_volume_index?: Map.get(entry, :skip_volume_index?, false),
        queued_ms: Map.get(entry, :queued_ms)
      }
    else
      _missing -> nil
    end
  end

  defp enabled?(opts) do
    Keyword.get_lazy(opts, :camera_index_dirty_journal, fn ->
      RuntimeEnv.app_env_bool(:camera_index_dirty_journal_enabled, false)
    end)
  end

  defp flush_interval_ms(opts) do
    opts
    |> Keyword.get(:camera_index_dirty_journal_flush_interval_ms)
    |> normalize_flush_interval_ms()
    |> case do
      nil ->
        RuntimeEnv.app_env_int(
          :camera_index_dirty_journal_flush_interval_ms,
          @default_flush_interval_ms,
          1
        )

      value ->
        value
    end
  end

  defp normalize_flush_interval_ms(value) when is_integer(value) and value >= 1, do: value
  defp normalize_flush_interval_ms(_value), do: nil

  defp journal_stats(%{buffers: buffers, active_paths: active_paths} = state) do
    %{
      running: true,
      enabled: enabled?([]),
      flushIntervalMs: state.flush_interval_ms,
      bufferedPaths: map_size(buffers),
      bufferedBytes: buffered_bytes(buffers),
      bufferedIoPaths: map_size(state.buffer_io_opts),
      activePaths: map_size(active_paths),
      ensuredDirs: MapSet.size(state.ensured_dirs)
    }
  end

  defp buffered_bytes(buffers) when is_map(buffers) do
    Enum.reduce(buffers, 0, fn {_path, frames}, total ->
      total + IO.iodata_length(frames)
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

  defp new_cycle_path(root) do
    Path.join([root, @dir, "cycle-#{cycle_id()}.log"])
  end

  defp fallback_active_path(root), do: Path.join([root, @dir, "cycle-fallback.log"])

  defp cycle_id do
    system_ms = System.system_time(:millisecond)
    unique = System.unique_integer([:positive])
    "#{system_ms}-#{unique}"
  end

  defp io_opts(path, opts) do
    opts
    |> Keyword.take([:io_lane, :io_volume, :source])
    |> case do
      [] ->
        [source: :camera_index_dirty_journal]

      io_opts ->
        io_opts
        |> Keyword.put_new(:io_volume, {:path, path})
        |> Keyword.put_new(:source, :camera_index_dirty_journal)
    end
  end

  defp replay_empty_stats do
    %{pendingCameras: 0, pendingHours: 0}
  end

  defp empty_cycle do
    %{id: nil, files: [], keys: [], records: 0}
  end

  defp dirty_cycle_empty?(%{keys: keys, records: records}) when is_list(keys) do
    keys == [] and records == 0
  end

  defp dirty_cycle_empty?(_cycle), do: true

  defp merge_replay_stats(left, right) do
    %{
      pendingCameras: Map.get(left, :pendingCameras, 0) + Map.get(right, :pendingCameras, 0),
      pendingHours: Map.get(left, :pendingHours, 0) + Map.get(right, :pendingHours, 0)
    }
  end

  defp safe_call(message, fallback, timeout \\ @call_timeout_ms) do
    GenServer.call(__MODULE__, message, timeout)
  catch
    :exit, _reason -> fallback.()
  end
end
