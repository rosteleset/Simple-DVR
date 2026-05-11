defmodule SesameDvr.Ingest.HLSFragmentCommitter do
  @moduledoc false

  use GenServer

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract

  @scan_interval_ms 1_000
  @compact_memory_threshold_bytes 1_000_000

  def start_link(%Config{} = config, %Camera{} = camera, producer_dir, init_filename, opts \\ [])
      when is_binary(producer_dir) and is_binary(init_filename) do
    GenServer.start_link(__MODULE__, {config, camera, producer_dir, init_filename, opts})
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
        init_filename,
        committed \\ MapSet.new(),
        opts \\ []
      )
      when is_binary(producer_dir) and is_binary(init_filename) do
    playlist_path = Path.join(producer_dir, "index.m3u8")
    init_path = Path.join(producer_dir, init_filename)

    if File.regular?(init_path) do
      playlist_path
      |> playlist_segments(producer_dir)
      |> Enum.reduce({committed, []}, fn segment, {committed_acc, events_acc} ->
        if MapSet.member?(committed_acc, segment.path) do
          {committed_acc, events_acc}
        else
          case commit_segment(config, camera, init_path, segment, opts) do
            {:ok, event} ->
              {maybe_remember_committed_path(committed_acc, segment.path), [event | events_acc]}

            {:skip, event} ->
              {maybe_remember_committed_path(committed_acc, segment.path), [event | events_acc]}

            {:error, event} ->
              {committed_acc, [event | events_acc]}
          end
        end
      end)
      |> then(fn {committed_acc, events} -> {committed_acc, Enum.reverse(events)} end)
    else
      {committed, []}
    end
  end

  @impl true
  def init({config, camera, producer_dir, init_filename, opts}) do
    Process.flag(:fullsweep_after, 10)

    state = %{
      config: compact_config(config),
      camera: compact_camera(camera),
      producer_dir: producer_dir,
      init_filename: init_filename,
      opts: opts,
      committed: MapSet.new(),
      source_fingerprint: nil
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
    source_fingerprint = source_fingerprint(state.producer_dir, state.init_filename)

    if source_fingerprint == state.source_fingerprint do
      state
    else
      scan_changed_source(state, source_fingerprint)
    end
  end

  defp scan_changed_source(state, source_fingerprint) do
    {committed, events} =
      commit_once(
        state.config,
        state.camera,
        state.producer_dir,
        state.init_filename,
        state.committed,
        Keyword.put(state.opts, :register_index, false)
      )

    next_fingerprint =
      if Enum.any?(events, &match?(%{status: :error}, &1)) do
        nil
      else
        source_fingerprint
      end

    state
    |> Map.merge(%{committed: committed, source_fingerprint: next_fingerprint})
    |> append_index_registrations(events)
  end

  defp source_fingerprint(producer_dir, init_filename) do
    %{
      playlist: file_fingerprint(Path.join(producer_dir, "index.m3u8")),
      init: file_fingerprint(Path.join(producer_dir, init_filename))
    }
  end

  defp file_fingerprint(path) do
    case File.stat(path) do
      {:ok, stat} -> {stat.size, stat.mtime, stat.ctime}
      {:error, reason} -> {:missing, reason}
    end
  end

  defp playlist_segments(playlist_path, producer_dir) do
    with {:ok, body} <- File.read(playlist_path) do
      body
      |> String.split(["\r\n", "\n", "\r"], trim: true)
      |> Enum.reduce({nil, []}, fn line, {pending_duration, segments} ->
        cond do
          String.starts_with?(line, "#EXTINF:") ->
            {parse_extinf(line), segments}

          String.starts_with?(line, "#") ->
            {pending_duration, segments}

          is_number(pending_duration) ->
            case segment_path(producer_dir, line) do
              path when is_binary(path) ->
                {nil, [%{path: path, duration: pending_duration} | segments]}

              nil ->
                {nil, segments}
            end

          true ->
            {pending_duration, segments}
        end
      end)
      |> elem(1)
      |> Enum.reverse()
    else
      _other -> []
    end
  end

  defp parse_extinf(line) do
    line
    |> String.trim_leading("#EXTINF:")
    |> String.split(",", parts: 2)
    |> List.first()
    |> Float.parse()
    |> case do
      {duration, _rest} when duration > 0 -> duration
      _other -> nil
    end
  end

  defp segment_path(producer_dir, uri) do
    decoded = URI.decode(uri)
    expanded_root = Path.expand(producer_dir)

    candidate =
      case Path.type(decoded) do
        :absolute -> Path.expand(decoded)
        _relative -> Path.expand(Path.join(expanded_root, decoded))
      end

    if String.ends_with?(String.downcase(candidate), ".m4s") and
         inside_root?(candidate, expanded_root) and File.regular?(candidate) do
      candidate
    end
  end

  defp inside_root?(path, root) do
    path == root or String.starts_with?(path, root <> "/")
  end

  defp commit_segment(config, camera, init_path, %{path: path, duration: duration}, opts) do
    segment_metadata = segment_metadata(camera, path, duration, opts)

    with {:ok, unix_ms} <- segment_unix_ms(path),
         {:ok, target} <- FileContract.archive_segment_target(config, camera, unix_ms, opts),
         {:ok, init_data} <- File.read(init_path),
         {:ok, segment_data} <- File.read(path),
         {:ok, committed_target} <-
           FileContract.write_archive_segment(target, [init_data, segment_data],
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

  defp segment_unix_ms(path) do
    case path |> Path.basename() |> Timestamps.parse_segment_filename_unix_ms() do
      {:ok, unix_ms} -> {:ok, unix_ms}
      {:error, _reason} = error -> error
    end
  end

  defp segment_metadata(camera, source_path, duration, opts) do
    metadata = %{
      duration: duration,
      duration_exact: true,
      source_timing: %{
        source: "hls_extinf",
        source_segment: source_path
      },
      debug: %{committer: "hls_fragment"}
    }

    case segment_codecs(camera, opts) do
      codecs when is_map(codecs) and map_size(codecs) > 0 -> Map.put(metadata, :codecs, codecs)
      _other -> metadata
    end
  end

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

  defp cleanup_completed_staging(%{
         producer_dir: producer_dir,
         init_filename: init_filename,
         committed: committed
       }) do
    playlist_path = Path.join(producer_dir, "index.m3u8")
    init_path = Path.join(producer_dir, init_filename)

    pending? =
      playlist_path
      |> playlist_segments(producer_dir)
      |> Enum.any?(fn segment ->
        not MapSet.member?(committed, segment.path) and File.exists?(segment.path)
      end)

    if not pending? do
      _ = File.rm(playlist_path)
      _ = File.rm(init_path)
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
