defmodule SesameDvr.Ingest.ArchiveFMP4Committer do
  @moduledoc false

  use GenServer

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract

  @scan_interval_ms 1_000
  @stable_age_ms 1_500
  @min_ready_segment_bytes 64

  def start_link(%Config{} = config, %Camera{} = camera, producer_dir, opts \\ [])
      when is_binary(producer_dir) do
    GenServer.start_link(__MODULE__, {config, camera, producer_dir, opts})
  end

  def stop(pid, timeout \\ 5_000) when is_pid(pid) do
    GenServer.call(pid, :stop, timeout)
  catch
    :exit, _reason -> :ok
  end

  def commit_once(
        %Config{} = config,
        %Camera{} = camera,
        producer_dir,
        committed \\ MapSet.new(),
        opts \\ []
      )
      when is_binary(producer_dir) do
    producer_dir
    |> candidate_segments(opts)
    |> Enum.reduce({committed, []}, fn {path, duration}, {committed_acc, events_acc} ->
      if MapSet.member?(committed_acc, path) do
        {committed_acc, events_acc}
      else
        case commit_segment(config, camera, path, duration, opts) do
          {:ok, event} ->
            {maybe_remember_committed_path(committed_acc, path), [event | events_acc]}

          {:skip, event} ->
            {maybe_remember_committed_path(committed_acc, path), [event | events_acc]}

          {:error, event} ->
            {committed_acc, [event | events_acc]}
        end
      end
    end)
    |> then(fn {committed_acc, events} -> {committed_acc, Enum.reverse(events)} end)
  end

  @impl true
  def init({config, camera, producer_dir, opts}) do
    state = %{
      config: config,
      camera: camera,
      producer_dir: producer_dir,
      opts: opts,
      committed: MapSet.new()
    }

    send(self(), :scan)
    {:ok, state}
  end

  @impl true
  def handle_call(:stop, _from, state) do
    state = scan(state)
    _ = ArchiveIndexQueue.flush()
    cleanup_completed_staging(state)
    {:stop, :normal, :ok, state}
  end

  @impl true
  def handle_info(:scan, state) do
    state = scan(state)
    Process.send_after(self(), :scan, scan_interval_ms(state.opts))
    {:noreply, state}
  end

  defp scan(state) do
    {committed, events} =
      commit_once(
        state.config,
        state.camera,
        state.producer_dir,
        state.committed,
        state.opts
        |> Keyword.put_new(:min_age_ms, @stable_age_ms)
        |> Keyword.put(:register_index, false)
      )

    state
    |> Map.put(:committed, committed)
    |> append_index_registrations(events)
  end

  defp candidate_segments(producer_dir, opts) do
    min_age_ms = opts |> Keyword.get(:min_age_ms, 0) |> max(0)

    producer_dir
    |> Path.join("*.fmp4")
    |> Path.wildcard()
    |> Enum.filter(&timestamp_segment_name?/1)
    |> Enum.flat_map(&ready_segment_candidate(&1, min_age_ms))
    |> Enum.sort_by(fn {path, _duration} -> path end)
  end

  defp timestamp_segment_name?(path) do
    case Integer.parse(Path.basename(path, ".fmp4")) do
      {_unix_ms, ""} -> true
      _other -> false
    end
  end

  defp ready_segment_candidate(path, min_age_ms) do
    with {:ok, %{type: :regular, size: size, mtime: mtime}}
         when size >= @min_ready_segment_bytes <-
           File.stat(path, time: :posix),
         true <- System.system_time(:millisecond) - mtime * 1_000 >= min_age_ms,
         {:ok, duration} when duration > 0 <- MP4SegmentInfo.duration(path) do
      [{path, duration}]
    else
      _other -> []
    end
  end

  defp commit_segment(config, camera, path, duration, opts) do
    segment_metadata = segment_metadata(config, camera, path, duration, opts)

    with {:ok, unix_ms} <- segment_unix_ms(path),
         {:ok, target} <- FileContract.archive_segment_target(config, camera, unix_ms, opts),
         {:ok, committed_target} <-
           commit_archive_segment(target, path,
             segment_duration: config.segment_duration,
             segment_metadata: segment_metadata,
             register_index: Keyword.get(opts, :register_index, true)
           ) do
      cleanup_source_segment(path)
      notify_segment_index(camera, committed_target, segment_metadata)

      {:ok,
       maybe_put_index_registration(
         %{
           status: :committed,
           source: path,
           target: committed_target.segment_path,
           volume_id: committed_target.volume_id
         },
         opts,
         committed_target,
         segment_metadata,
         config
       )}
    else
      {:error, :target_exists} ->
        cleanup_source_segment(path)
        {:skip, %{status: :exists, source: path}}

      {:error, reason} = error ->
        log_commit_error(camera.name, path, reason)
        {:error, %{status: :error, source: path, reason: inspect(reason), error: error}}
    end
  end

  defp commit_archive_segment(target, path, opts) do
    if Keyword.get(opts, :register_index, true) do
      FileContract.copy_archive_segment(target, path, opts)
    else
      FileContract.move_archive_segment(target, path, opts)
    end
  end

  defp segment_unix_ms(path) do
    path
    |> Path.basename(".fmp4")
    |> Integer.parse()
    |> case do
      {unix_ms, ""} when unix_ms >= 0 -> {:ok, unix_ms}
      _other -> {:error, :bad_segment_filename}
    end
  end

  defp segment_metadata(config, camera, source_path, duration, opts) do
    metadata = %{
      source_timing: %{
        source: "native_archive_fmp4",
        source_segment: source_path
      },
      debug: %{committer: "archive_fmp4"}
    }

    metadata
    |> maybe_put_duration(config, source_path, duration)
    |> maybe_put_codecs(camera, opts)
  end

  defp maybe_put_duration(metadata, _config, _source_path, duration)
       when is_number(duration) and duration > 0 do
    metadata
    |> Map.put(:duration, duration)
    |> Map.put(:duration_exact, true)
  end

  defp maybe_put_duration(metadata, config, source_path, _duration) do
    case MP4SegmentInfo.duration(source_path) do
      {:ok, duration} ->
        metadata
        |> Map.put(:duration, duration)
        |> Map.put(:duration_exact, true)

      {:error, _reason} ->
        Map.put(metadata, :duration, config.segment_duration)
    end
  end

  defp maybe_put_codecs(metadata, camera, opts) do
    case segment_codecs(camera, opts) do
      codecs when is_map(codecs) and map_size(codecs) > 0 -> Map.put(metadata, :codecs, codecs)
      _other -> metadata
    end
  end

  defp segment_codecs(camera, opts) do
    case Keyword.get(opts, :codecs) do
      codecs when is_map(codecs) -> codecs
      _other -> probe_segment_codecs(camera)
    end
  end

  defp probe_segment_codecs(%Camera{} = camera) do
    with %{status: "ok", streams: streams} <- FFprobeStore.get_current(camera),
         codecs when map_size(codecs) > 0 <- codecs_from_streams(streams) do
      codecs
    else
      _other -> nil
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp probe_segment_codecs(_camera), do: nil

  defp codecs_from_streams(streams) when is_list(streams) do
    Enum.reduce(streams, %{}, fn stream, acc ->
      case {Map.get(stream, "codec_type"), Map.get(stream, "codec_name")} do
        {"video", codec} when is_binary(codec) -> Map.put_new(acc, :video, codec)
        {"audio", codec} when is_binary(codec) -> Map.put_new(acc, :audio, codec)
        _other -> acc
      end
    end)
  end

  defp codecs_from_streams(_streams), do: %{}

  defp notify_segment_index(%Camera{name: camera_name}, target, segment_metadata) do
    metadata =
      segment_metadata
      |> Map.take([:duration, :duration_exact])
      |> Map.merge(%{
        relative: target.relative,
        volume_id: target.volume_id,
        layout: target.layout
      })

    SegmentIndex.segment_created(camera_name, target.segment_path, metadata)
  end

  defp maybe_put_index_registration(event, opts, target, segment_metadata, config) do
    if Keyword.get(opts, :register_index, true) do
      event
    else
      Map.put(event, :index_registration, {
        target,
        [
          segment_duration: config.segment_duration,
          segment_metadata: segment_metadata
        ]
      })
    end
  end

  defp append_index_registrations(state, events) do
    registrations =
      events
      |> Enum.flat_map(fn event ->
        case Map.get(event, :index_registration) do
          nil -> []
          registration -> [registration]
        end
      end)

    if registrations != [] do
      ArchiveIndexQueue.enqueue(registrations)
    end

    state
  end

  defp log_commit_error(camera_name, source_path, reason) do
    EventLogStore.append(:warning, "Archive writer failed to commit segment: #{camera_name}", %{
      source: "archive_writer",
      event: "archive_writer_commit_failed",
      camera: camera_name,
      sourceSegment: source_path,
      reason: inspect(reason)
    })
  end

  defp cleanup_source_segment(path) do
    _ = File.rm(path)
    :ok
  end

  defp maybe_remember_committed_path(committed, path) do
    if File.exists?(path), do: MapSet.put(committed, path), else: MapSet.delete(committed, path)
  end

  defp cleanup_completed_staging(%{producer_dir: producer_dir, committed: committed}) do
    pending? =
      producer_dir
      |> Path.join("**/*.fmp4")
      |> Path.wildcard()
      |> Enum.any?(fn path -> not MapSet.member?(committed, path) and File.exists?(path) end)

    if not pending? do
      remove_empty_descendants(producer_dir)
      remove_empty_parents(producer_dir, 2)
    end

    :ok
  end

  defp remove_empty_descendants(root) do
    root
    |> Path.join("**")
    |> Path.wildcard()
    |> Enum.filter(&File.dir?/1)
    |> Enum.sort_by(&path_depth/1, :desc)
    |> Enum.each(fn path -> _ = File.rmdir(path) end)

    :ok
  end

  defp path_depth(path) do
    path
    |> Path.split()
    |> length()
  end

  defp remove_empty_parents(_path, 0), do: :ok

  defp remove_empty_parents(path, depth) do
    case File.rmdir(path) do
      :ok -> remove_empty_parents(Path.dirname(path), depth - 1)
      {:error, _reason} -> :ok
    end
  end

  defp scan_interval_ms(opts) do
    opts
    |> Keyword.get(:scan_interval_ms, @scan_interval_ms)
    |> max(100)
  end
end
