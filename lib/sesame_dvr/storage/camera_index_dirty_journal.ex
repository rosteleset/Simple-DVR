defmodule SesameDvr.Storage.CameraIndexDirtyJournal do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.RuntimeEnv
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.RawFileIO

  @dir ".sesame-dvr/camera-index-dirty"
  @call_timeout_ms 5_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def put_entry(entry, opts \\ [])

  def put_entry(entry, opts) when is_map(entry) do
    if enabled?(opts) do
      case pid() do
        nil -> put_entry_direct(entry, opts)
        _pid -> safe_call({:put_entry, entry, opts}, :ok)
      end
    else
      :ok
    end
  end

  def put_entry(_entry, _opts), do: :ok

  # Cycle-file journal does not need per-camera ack records. The materializer
  # deletes an entire frozen cycle file only after the cycle has been applied.
  def ack_delta(_delta, _opts \\ []), do: :ok

  def begin_cycle(volumes, opts \\ [])

  def begin_cycle(volumes, opts) when is_list(volumes) do
    if enabled?(opts) do
      case pid() do
        nil -> begin_cycle_direct(volumes, opts)
        _pid -> safe_call({:begin_cycle, volumes, opts}, empty_cycle())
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
        _pid -> safe_call({:finish_cycle, files, opts}, :ok)
      end
    else
      :ok
    end
  end

  def finish_cycle(_cycle, _opts), do: :ok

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

  @impl true
  def init(_opts) do
    {:ok, %{active_paths: %{}}}
  end

  @impl true
  def handle_call({:put_entry, entry, opts}, _from, state) do
    case dirty_put_record(entry) do
      nil ->
        {:reply, :ok, state}

      record ->
        {path, state} = active_path_for_entry(entry, state)
        :ok = append_record(path, record, opts)
        {:reply, :ok, state}
    end
  end

  def handle_call({:begin_cycle, volumes, opts}, _from, state) do
    {cycle, state} = begin_cycle_state(volumes, opts, state)
    {:reply, cycle, state}
  end

  def handle_call({:finish_cycle, files, opts}, _from, state) do
    :ok = finish_cycle_direct(files, opts)
    {:reply, :ok, state}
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

  defp append_record(nil, _record, _opts), do: :ok

  defp append_record(path, record, opts) when is_binary(path) do
    payload = :erlang.term_to_binary(record)
    frame = <<byte_size(payload)::32, payload::binary>>

    with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(path, opts)),
         :ok <- RawFileIO.append(path, frame, io_opts(path, opts)) do
      :ok
    else
      _error -> :ok
    end
  catch
    _kind, _reason -> :ok
  end

  defp finish_cycle_direct(files, opts) when is_list(files) do
    Enum.each(files, &RawFileIO.rm(&1, io_opts(&1, opts)))
    :ok
  catch
    _kind, _reason -> :ok
  end

  defp journal_records(%Volume{root: root} = volume, opts) when is_binary(root) do
    volume
    |> cycle_files_for_volume(opts)
    |> Enum.flat_map(&read_records(&1, opts))
  end

  defp journal_records(_volume, _opts), do: []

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

  defp read_records(path, _opts) do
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
    |> Keyword.take([:io_lane, :io_volume])
    |> case do
      [] -> []
      io_opts -> Keyword.put_new(io_opts, :io_volume, {:path, path})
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

  defp safe_call(message, fallback) do
    GenServer.call(__MODULE__, message, @call_timeout_ms)
  catch
    :exit, _reason -> fallback
  end
end
