defmodule SimpleMediaServer.Camera.FFprobeStore do
  @moduledoc false

  use GenServer

  require Logger

  alias SimpleMediaServer.Config.Camera

  @cache_version 1
  @running_stale_ms :timer.minutes(5)
  @persist_debounce_ms 1_000
  @top_level_info_keys [
    :status,
    :timestamp,
    :source,
    :args,
    :exitStatus,
    :timeoutMs,
    :streams,
    :programs,
    :chapters,
    :format,
    :stderr,
    :output,
    :error
  ]

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def reserve(camera_name, source, ffmpeg_input_args, min_interval_ms)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_integer(min_interval_ms) do
    reserve(camera_name, source, ffmpeg_input_args, min_interval_ms, :infinity)
  end

  def reserve(camera_name, source, ffmpeg_input_args, min_interval_ms, max_concurrency)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_integer(min_interval_ms) and
             (max_concurrency == :infinity or
                (is_integer(max_concurrency) and max_concurrency > 0)) do
    GenServer.call(
      __MODULE__,
      {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms, max_concurrency}
    )
  end

  def put(camera_name, info) when is_binary(camera_name) and is_map(info) do
    GenServer.call(__MODULE__, {:put, camera_name, info})
  end

  def complete(camera_name, source, ffmpeg_input_args, info)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_map(info) do
    GenServer.call(__MODULE__, {:complete, camera_name, source, ffmpeg_input_args, info})
  end

  def put_runtime_metadata(camera_name, source, ffmpeg_input_args, metadata)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_map(metadata) do
    GenServer.call(
      __MODULE__,
      {:put_runtime_metadata, camera_name, source, ffmpeg_input_args, metadata}
    )
  end

  def cancel(camera_name, source, ffmpeg_input_args)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) do
    GenServer.call(__MODULE__, {:cancel, camera_name, source, ffmpeg_input_args})
  end

  def get(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:get, camera_name})
  end

  def get_current(%Camera{} = camera) do
    GenServer.call(__MODULE__, {:get_current, camera})
  end

  def summary(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:summary, camera_name})
  end

  def summary_current(%Camera{} = camera) do
    GenServer.call(__MODULE__, {:summary_current, camera})
  end

  def summaries(camera_names) when is_list(camera_names) do
    GenServer.call(__MODULE__, {:summaries, camera_names})
  end

  def summaries_current(cameras) when is_list(cameras) do
    GenServer.call(__MODULE__, {:summaries_current, cameras})
  end

  def clear(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:clear, camera_name})
  end

  @impl true
  def init(_opts) do
    path = SimpleMediaServer.ffprobe_cache_path()
    {:ok, %{entries: load_entries(path), path: path, persist_timer: nil, dirty: false}}
  end

  @impl true
  def handle_call(
        {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms, max_concurrency},
        _from,
        state
      ) do
    now_ms = System.monotonic_time(:millisecond)
    state = clear_stale_running(state, now_ms)
    entry = Map.get(state.entries, camera_name, %{})

    cond do
      same_probe?(entry, source, ffmpeg_input_args) and Map.get(entry, :running) ->
        {:reply, {:skip, :running}, state}

      same_probe?(entry, source, ffmpeg_input_args) and
          recent?(Map.get(entry, :completed_at_ms), now_ms, min_interval_ms) ->
        {:reply, {:skip, :recent}, state}

      max_concurrency_reached?(state, max_concurrency) ->
        {:reply, {:skip, :busy}, state}

      true ->
        next_entry =
          entry
          |> Map.put(:source, source)
          |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
          |> Map.put(:running, true)
          |> Map.put(:started_at_ms, now_ms)

        {:reply, :ok, put_entry(state, camera_name, next_entry, persist?: false)}
    end
  end

  @impl true
  def handle_call({:put, camera_name, info}, _from, state) do
    next_entry =
      state.entries
      |> Map.get(camera_name, %{})
      |> Map.put(:info, normalize_info(info))
      |> Map.put(:running, false)
      |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

    {:reply, :ok, put_entry(state, camera_name, next_entry)}
  end

  @impl true
  def handle_call({:complete, camera_name, source, ffmpeg_input_args, info}, _from, state) do
    entry = Map.get(state.entries, camera_name, %{})

    if entry == %{} or same_probe?(entry, source, ffmpeg_input_args) do
      next_entry =
        entry
        |> Map.put(:source, source)
        |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
        |> Map.put(:info, normalize_info(info))
        |> Map.put(:running, false)
        |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

      {:reply, :ok, put_entry(state, camera_name, next_entry)}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call(
        {:put_runtime_metadata, camera_name, source, ffmpeg_input_args, metadata},
        _from,
        state
      ) do
    info = runtime_metadata_info(source, metadata)
    entry = Map.get(state.entries, camera_name, %{})

    cond do
      is_nil(info) ->
        {:reply, :unavailable, state}

      current_info_sufficient?(entry, source, ffmpeg_input_args) ->
        {:reply, :current, state}

      true ->
        next_entry =
          entry
          |> Map.put(:source, source)
          |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
          |> Map.put(:info, normalize_info(info))
          |> Map.put(:running, false)
          |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

        {:reply, :stored, put_entry(state, camera_name, next_entry, persist?: :deferred)}
    end
  end

  @impl true
  def handle_call({:cancel, camera_name, source, ffmpeg_input_args}, _from, state) do
    entry = Map.get(state.entries, camera_name, %{})

    if same_probe?(entry, source, ffmpeg_input_args) do
      {:reply, :ok, put_entry(state, camera_name, Map.put(entry, :running, false))}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:get, camera_name}, _from, state) do
    entry = Map.get(state.entries, camera_name, %{})
    {:reply, Map.get(entry, :info), state}
  end

  @impl true
  def handle_call({:get_current, %Camera{} = camera}, _from, state) do
    entry = Map.get(state.entries, camera.name, %{})
    {:reply, current_info(entry, camera), state}
  end

  @impl true
  def handle_call({:summary, camera_name}, _from, state) do
    entry = Map.get(state.entries, camera_name, %{})
    {:reply, summarize_info(Map.get(entry, :info)), state}
  end

  @impl true
  def handle_call({:summary_current, %Camera{} = camera}, _from, state) do
    entry = Map.get(state.entries, camera.name, %{})
    {:reply, summarize_info(current_info(entry, camera)), state}
  end

  @impl true
  def handle_call({:summaries, camera_names}, _from, state) do
    summaries =
      camera_names
      |> Enum.filter(&is_binary/1)
      |> Map.new(fn camera_name ->
        entry = Map.get(state.entries, camera_name, %{})
        {camera_name, summarize_info(Map.get(entry, :info))}
      end)

    {:reply, summaries, state}
  end

  @impl true
  def handle_call({:summaries_current, cameras}, _from, state) do
    summaries =
      cameras
      |> Enum.filter(&match?(%Camera{}, &1))
      |> Map.new(fn %Camera{} = camera ->
        entry = Map.get(state.entries, camera.name, %{})
        {camera.name, summarize_info(current_info(entry, camera))}
      end)

    {:reply, summaries, state}
  end

  @impl true
  def handle_call({:clear, camera_name}, _from, state) do
    next_state = %{state | entries: Map.delete(state.entries, camera_name)}
    {:reply, :ok, persist_now(next_state)}
  end

  @impl true
  def handle_info(:persist_entries, state) do
    persist_entries(state)
    {:noreply, %{state | persist_timer: nil, dirty: false}}
  end

  defp put_entry(state, camera_name, entry, opts \\ []) do
    next_state = %{state | entries: Map.put(state.entries, camera_name, entry)}

    case Keyword.get(opts, :persist?, true) do
      true -> persist_now(next_state)
      :deferred -> schedule_persist(next_state)
      false -> next_state
    end
  end

  defp persist_now(state) do
    if state.persist_timer, do: Process.cancel_timer(state.persist_timer)
    persist_entries(state)
    %{state | persist_timer: nil, dirty: false}
  end

  defp schedule_persist(%{persist_timer: nil} = state) do
    %{
      state
      | persist_timer: Process.send_after(self(), :persist_entries, @persist_debounce_ms),
        dirty: true
    }
  end

  defp schedule_persist(state), do: %{state | dirty: true}

  defp max_concurrency_reached?(_state, :infinity), do: false

  defp max_concurrency_reached?(state, max_concurrency) do
    running_count(state) >= max_concurrency
  end

  defp running_count(%{entries: entries}) do
    Enum.count(entries, fn {_camera_name, entry} -> Map.get(entry, :running) == true end)
  end

  defp clear_stale_running(%{entries: entries} = state, now_ms) do
    next_entries =
      Map.new(entries, fn {camera_name, entry} ->
        if stale_running?(entry, now_ms) do
          {camera_name, Map.put(entry, :running, false)}
        else
          {camera_name, entry}
        end
      end)

    %{state | entries: next_entries}
  end

  defp stale_running?(%{running: true, started_at_ms: started_at_ms}, now_ms)
       when is_integer(started_at_ms) do
    now_ms - started_at_ms > @running_stale_ms
  end

  defp stale_running?(%{running: true}, _now_ms), do: true
  defp stale_running?(_entry, _now_ms), do: false

  defp current_info(entry, %Camera{} = camera) do
    cond do
      entry == %{} ->
        nil

      not Map.has_key?(entry, :source) ->
        Map.get(entry, :info)

      same_probe?(entry, camera.source, camera.ffmpeg_input_args) ->
        Map.get(entry, :info)

      true ->
        nil
    end
  end

  defp current_info_sufficient?(entry, source, ffmpeg_input_args) do
    with true <- same_probe?(entry, source, ffmpeg_input_args),
         %{status: "ok", videoCodec: codec, videoWidth: width, videoHeight: height}
         when is_binary(codec) and is_integer(width) and width > 0 and is_integer(height) and
                height > 0 <- summarize_info(Map.get(entry, :info)) do
      true
    else
      _other -> false
    end
  end

  defp same_probe?(entry, source, ffmpeg_input_args) do
    Map.get(entry, :source) == source and Map.get(entry, :ffmpeg_input_args) == ffmpeg_input_args
  end

  defp runtime_metadata_info(source, metadata) do
    streams =
      metadata
      |> map_value(:streams, "streams")
      |> normalize_runtime_streams()

    format =
      metadata
      |> map_value(:format, "format")
      |> normalize_runtime_format()

    if runtime_video_stream?(streams) do
      %{
        status: "ok",
        timestamp: DateTime.utc_now() |> DateTime.to_iso8601(),
        source: source,
        args: ["libavformat"],
        streams: streams,
        programs: [],
        chapters: [],
        format: format
      }
    end
  end

  defp normalize_runtime_streams(streams) when is_list(streams) do
    streams
    |> Enum.filter(&is_map/1)
    |> Enum.map(&normalize_runtime_stream/1)
    |> Enum.reject(&(&1 == %{}))
  end

  defp normalize_runtime_streams(_streams), do: []

  defp normalize_runtime_stream(stream) do
    [
      {"index", [:index, "index"], &integer_value/1},
      {"codec_type", [:codec_type, "codec_type"], &binary_value/1},
      {"codec_name", [:codec_name, "codec_name"], &binary_value/1},
      {"profile", [:profile, "profile"], &binary_value/1},
      {"level", [:level, "level"], &integer_value/1},
      {"width", [:width, "width"], &integer_value/1},
      {"height", [:height, "height"], &integer_value/1},
      {"avg_frame_rate", [:avg_frame_rate, "avg_frame_rate"], &binary_value/1},
      {"r_frame_rate", [:r_frame_rate, "r_frame_rate"], &binary_value/1},
      {"bit_rate", [:bit_rate, "bit_rate"], &integer_value/1},
      {"sample_rate", [:sample_rate, "sample_rate"], &integer_value/1}
    ]
    |> Enum.reduce(%{}, fn {target_key, source_keys, normalizer}, acc ->
      case normalizer.(first_map_value(stream, source_keys)) do
        nil -> acc
        value -> Map.put(acc, target_key, value)
      end
    end)
  end

  defp normalize_runtime_format(format) when is_map(format) do
    case integer_value(map_value(format, :bit_rate, "bit_rate")) do
      nil -> %{}
      bit_rate -> %{"bit_rate" => bit_rate}
    end
  end

  defp normalize_runtime_format(_format), do: %{}

  defp runtime_video_stream?(streams) do
    Enum.any?(streams, fn stream ->
      Map.get(stream, "codec_type") == "video" and
        not is_nil(binary_value(Map.get(stream, "codec_name")))
    end)
  end

  defp recent?(nil, _now_ms, _min_interval_ms), do: false

  defp recent?(completed_at_ms, now_ms, min_interval_ms),
    do: now_ms - completed_at_ms < min_interval_ms

  defp summarize_info(nil), do: nil

  defp summarize_info(%{status: "error"} = info) do
    %{
      status: "error",
      timestamp: Map.get(info, :timestamp),
      error: Map.get(info, :error)
    }
  end

  defp summarize_info(%{status: "ok"} = info) do
    streams = Map.get(info, :streams, [])
    format = Map.get(info, :format, %{})
    video = find_stream(streams, "video")
    audio = find_stream(streams, "audio")

    %{
      status: "ok",
      timestamp: Map.get(info, :timestamp),
      videoCodec: stream_codec(video),
      videoWidth: stream_int(video, "width"),
      videoHeight: stream_int(video, "height"),
      videoFps: stream_fps(video),
      audioCodec: stream_codec(audio),
      bitRate: bitrate(format, streams)
    }
  end

  defp summarize_info(_info), do: nil

  defp find_stream(streams, codec_type) when is_list(streams) do
    Enum.find(streams, &(Map.get(&1, "codec_type") == codec_type))
  end

  defp find_stream(_streams, _codec_type), do: nil

  defp stream_codec(nil), do: nil
  defp stream_codec(stream), do: blank_to_nil(Map.get(stream, "codec_name"))

  defp stream_int(nil, _key), do: nil
  defp stream_int(stream, key), do: parse_int(Map.get(stream, key))

  defp stream_fps(nil), do: nil

  defp stream_fps(stream) do
    stream
    |> Map.get("avg_frame_rate")
    |> parse_ratio()
  end

  defp bitrate(format, streams) do
    parse_int(Map.get(format, "bit_rate")) || stream_bitrate(streams)
  end

  defp stream_bitrate(streams) when is_list(streams) do
    streams
    |> Enum.map(&parse_int(Map.get(&1, "bit_rate")))
    |> Enum.reject(&is_nil/1)
    |> case do
      [] -> nil
      values -> Enum.sum(values)
    end
  end

  defp stream_bitrate(_streams), do: nil

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp parse_ratio(value) when is_binary(value) do
    case String.split(value, "/", parts: 2) do
      [numerator, denominator] ->
        with {num, ""} <- Float.parse(numerator),
             {den, ""} <- Float.parse(denominator),
             true <- den > 0 do
          Float.round(num / den, 2)
        else
          _other -> nil
        end

      [number] ->
        case Float.parse(number) do
          {fps, ""} when fps > 0 -> Float.round(fps, 2)
          _other -> nil
        end
    end
  end

  defp parse_ratio(_value), do: nil

  defp blank_to_nil(nil), do: nil
  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp first_map_value(map, keys) do
    Enum.find_value(keys, &map_value(map, &1, &1))
  end

  defp map_value(map, atom_key, string_key) when is_map(map) do
    Map.get(map, atom_key) || Map.get(map, string_key)
  end

  defp map_value(_map, _atom_key, _string_key), do: nil

  defp integer_value(value) when is_integer(value), do: value

  defp integer_value(value) when is_binary(value) do
    case Integer.parse(value) do
      {number, ""} -> number
      _other -> nil
    end
  end

  defp integer_value(_value), do: nil

  defp binary_value(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp binary_value(_value), do: nil

  defp load_entries(path) do
    case File.read(path) do
      {:ok, raw} ->
        case Jason.decode(raw) do
          {:ok, %{"entries" => entries}} when is_map(entries) ->
            Map.new(entries, fn {camera_name, entry} ->
              {camera_name, normalize_entry(entry)}
            end)

          {:ok, entries} when is_map(entries) ->
            Map.new(entries, fn {camera_name, info} ->
              {camera_name, %{info: normalize_info(info), running: false}}
            end)

          {:ok, _other} ->
            %{}

          {:error, reason} ->
            Logger.warning("failed to decode ffprobe cache #{path}: #{Exception.message(reason)}")
            %{}
        end

      {:error, :enoent} ->
        %{}

      {:error, reason} ->
        Logger.warning("failed to read ffprobe cache #{path}: #{inspect(reason)}")
        %{}
    end
  end

  defp persist_entries(%{entries: entries, path: path}) do
    serializable_entries =
      entries
      |> Enum.reject(fn {_camera_name, entry} -> is_nil(Map.get(entry, :info)) end)
      |> Map.new(fn {camera_name, entry} -> {camera_name, serializable_entry(entry)} end)

    payload = %{
      "version" => @cache_version,
      "entries" => serializable_entries
    }

    path = Path.expand(path)
    dir = Path.dirname(path)
    tmp_path = Path.join(dir, ".#{Path.basename(path)}.#{System.unique_integer([:positive])}.tmp")

    with :ok <- File.mkdir_p(dir),
         {:ok, json} <- Jason.encode(payload, pretty: true),
         :ok <- File.write(tmp_path, json <> "\n"),
         :ok <- File.rename(tmp_path, path) do
      :ok
    else
      {:error, reason} ->
        _ = File.rm(tmp_path)
        Logger.warning("failed to persist ffprobe cache #{path}: #{inspect(reason)}")
        :ok
    end
  end

  defp normalize_entry(entry) when is_map(entry) do
    %{
      source: string_key(entry, "source"),
      ffmpeg_input_args: string_list_key(entry, "ffmpegInputArgs"),
      info: normalize_info(map_key(entry, "info")),
      running: false,
      completed_at_ms: System.monotonic_time(:millisecond)
    }
    |> drop_nil_entry_fields()
  end

  defp normalize_entry(_entry), do: %{}

  defp drop_nil_entry_fields(entry) do
    Enum.reduce(entry, %{}, fn
      {_key, nil}, acc -> acc
      {key, value}, acc -> Map.put(acc, key, value)
    end)
  end

  defp serializable_entry(entry) do
    %{
      "source" => Map.get(entry, :source),
      "ffmpegInputArgs" => Map.get(entry, :ffmpeg_input_args, []),
      "info" => Map.get(entry, :info)
    }
  end

  defp normalize_info(info) when is_map(info) do
    Enum.reduce(@top_level_info_keys, %{}, fn key, acc ->
      case info_value(info, key) do
        nil -> acc
        value -> Map.put(acc, key, value)
      end
    end)
  end

  defp normalize_info(_info), do: nil

  defp info_value(info, key) do
    Map.get(info, key) || Map.get(info, Atom.to_string(key))
  end

  defp map_key(map, key), do: Map.get(map, key) || Map.get(map, String.to_atom(key))

  defp string_key(map, key) do
    case map_key(map, key) do
      value when is_binary(value) -> value
      _other -> nil
    end
  end

  defp string_list_key(map, key) do
    case map_key(map, key) do
      values when is_list(values) -> Enum.filter(values, &is_binary/1)
      _other -> []
    end
  end
end
