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
  @compact_memory_threshold_bytes 1_000_000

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
    |> candidate_segments(config, opts)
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
    Process.flag(:fullsweep_after, 10)

    state = %{
      config: compact_config(config),
      camera: compact_camera(camera),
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

    if large_process_heap?() do
      {:noreply, state, :hibernate}
    else
      {:noreply, state}
    end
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

  defp candidate_segments(producer_dir, config, opts) do
    min_age_ms = opts |> Keyword.get(:min_age_ms, 0) |> max(0)
    segment_duration = config.segment_duration || 4

    candidates =
      producer_dir
      |> timestamp_segment_candidates()

    playlist_durations = playlist_segment_durations(Path.join(producer_dir, "index.m3u8"))

    candidates
    |> Enum.with_index()
    |> Enum.flat_map(fn {candidate, index} ->
      ready_segment_candidate(
        candidate,
        Enum.at(candidates, index + 1),
        min_age_ms,
        segment_duration,
        playlist_durations
      )
    end)
  end

  defp timestamp_segment_candidates(producer_dir) do
    producer_dir
    |> Path.join("*.fmp4")
    |> Path.wildcard()
    |> Enum.flat_map(fn path ->
      case segment_unix_ms(path) do
        {:ok, unix_ms} -> [%{path: path, unix_ms: unix_ms}]
        {:error, _reason} -> []
      end
    end)
    |> Enum.sort_by(& &1.unix_ms)
  end

  defp ready_segment_candidate(
         candidate,
         next_candidate,
         min_age_ms,
         segment_duration,
         playlist_durations
       ) do
    path = candidate.path

    with {:ok, %{type: :regular, size: size, mtime: mtime}}
         when size >= @min_ready_segment_bytes <-
           File.stat(path, time: :posix),
         true <- System.system_time(:millisecond) - mtime * 1_000 >= min_age_ms,
         true <- probably_mp4_file?(path),
         {:ok, duration} when duration > 0 <-
           segment_duration(
             candidate,
             next_candidate,
             segment_duration,
             playlist_durations
           ) do
      [{path, duration}]
    else
      _other -> []
    end
  end

  defp probably_mp4_file?(path) do
    case File.open(path, [:read, :binary], fn io -> IO.binread(io, 12) end) do
      {:ok, <<size::32, "ftyp", _major_brand::binary-size(4)>>}
      when size >= 8 and size < 128 * 1024 ->
        true

      _other ->
        false
    end
  end

  defp segment_duration(%{path: path} = candidate, next_candidate, fallback, playlist_durations) do
    case Map.get(playlist_durations, Path.expand(path)) ||
           filename_duration(candidate, next_candidate, fallback) do
      {:ok, duration} -> {:ok, duration}
      :fallback -> MP4SegmentInfo.duration(path)
      duration when is_number(duration) and duration > 0 -> {:ok, duration}
      _other -> MP4SegmentInfo.duration(path)
    end
  end

  defp filename_duration(%{unix_ms: unix_ms}, %{unix_ms: next_unix_ms}, fallback)
       when is_integer(unix_ms) and is_integer(next_unix_ms) and next_unix_ms > unix_ms do
    duration = (next_unix_ms - unix_ms) / 1_000
    max_duration = max(fallback * 3, 30)

    if duration <= max_duration do
      {:ok, duration}
    else
      :fallback
    end
  end

  defp filename_duration(_candidate, _next_candidate, _fallback), do: :fallback

  defp playlist_segment_durations(path) when is_binary(path) do
    with {:ok, contents} <- File.read(path) do
      parse_playlist_segment_durations(contents, Path.dirname(path))
    else
      {:error, _reason} -> %{}
    end
  end

  defp parse_playlist_segment_durations(contents, playlist_dir) when is_binary(contents) do
    contents
    |> String.split(["\r\n", "\n", "\r"], trim: true)
    |> Enum.reduce({nil, %{}}, fn line, {pending_duration, durations} ->
      line = String.trim(line)

      cond do
        String.starts_with?(line, "#EXTINF:") ->
          {playlist_extinf_duration(line), durations}

        line == "" or String.starts_with?(line, "#") ->
          {pending_duration, durations}

        is_number(pending_duration) and pending_duration > 0 ->
          {nil, Map.put(durations, playlist_uri_path(line, playlist_dir), pending_duration)}

        true ->
          {nil, durations}
      end
    end)
    |> elem(1)
  end

  defp playlist_extinf_duration(line) do
    line
    |> String.replace_prefix("#EXTINF:", "")
    |> String.split(",", parts: 2)
    |> List.first()
    |> parse_float()
  end

  defp playlist_uri_path(uri, playlist_dir) do
    uri =
      uri
      |> String.split("?", parts: 2)
      |> List.first()

    if Path.type(uri) == :absolute do
      Path.expand(uri)
    else
      Path.expand(Path.join(playlist_dir, uri))
    end
  end

  defp parse_float(value) when is_binary(value) do
    case Float.parse(value) do
      {number, _rest} -> number
      :error -> nil
    end
  end

  defp parse_float(_value), do: nil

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
        layout: target.layout,
        writer_committed: true,
        unix: div(target.unix_ms, 1_000),
        unix_ms: target.unix_ms,
        hour_key: target.hour_key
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

  defp compact_config(%Config{} = config) do
    %Config{config | cameras: [], onvif_devices: []}
  end

  defp compact_camera(%Camera{} = camera) do
    %Camera{
      name: camera.name,
      source: camera.source,
      ffmpeg_input_args: camera.ffmpeg_input_args
    }
  end

  defp large_process_heap? do
    case Process.info(self(), :memory) do
      {:memory, bytes} when bytes >= @compact_memory_threshold_bytes -> true
      _other -> false
    end
  end
end
