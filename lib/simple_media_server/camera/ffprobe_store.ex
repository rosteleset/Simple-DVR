defmodule SimpleMediaServer.Camera.FFprobeStore do
  @moduledoc false

  use GenServer

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def reserve(camera_name, source, ffmpeg_input_args, min_interval_ms)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_integer(min_interval_ms) do
    GenServer.call(
      __MODULE__,
      {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms}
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

  def cancel(camera_name, source, ffmpeg_input_args)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) do
    GenServer.call(__MODULE__, {:cancel, camera_name, source, ffmpeg_input_args})
  end

  def get(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:get, camera_name})
  end

  def summary(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:summary, camera_name})
  end

  def summaries(camera_names) when is_list(camera_names) do
    GenServer.call(__MODULE__, {:summaries, camera_names})
  end

  def clear(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:clear, camera_name})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call(
        {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms},
        _from,
        state
      ) do
    entry = Map.get(state, camera_name, %{})
    now_ms = System.monotonic_time(:millisecond)

    cond do
      same_probe?(entry, source, ffmpeg_input_args) and Map.get(entry, :running) ->
        {:reply, {:skip, :running}, state}

      same_probe?(entry, source, ffmpeg_input_args) and
          recent?(Map.get(entry, :completed_at_ms), now_ms, min_interval_ms) ->
        {:reply, {:skip, :recent}, state}

      true ->
        next_entry =
          entry
          |> Map.put(:source, source)
          |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
          |> Map.put(:running, true)
          |> Map.put(:started_at_ms, now_ms)

        {:reply, :ok, Map.put(state, camera_name, next_entry)}
    end
  end

  @impl true
  def handle_call({:put, camera_name, info}, _from, state) do
    next_entry =
      state
      |> Map.get(camera_name, %{})
      |> Map.put(:info, info)
      |> Map.put(:running, false)
      |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

    {:reply, :ok, Map.put(state, camera_name, next_entry)}
  end

  @impl true
  def handle_call({:complete, camera_name, source, ffmpeg_input_args, info}, _from, state) do
    entry = Map.get(state, camera_name, %{})

    if entry == %{} or same_probe?(entry, source, ffmpeg_input_args) do
      next_entry =
        entry
        |> Map.put(:source, source)
        |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
        |> Map.put(:info, info)
        |> Map.put(:running, false)
        |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

      {:reply, :ok, Map.put(state, camera_name, next_entry)}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:cancel, camera_name, source, ffmpeg_input_args}, _from, state) do
    entry = Map.get(state, camera_name, %{})

    if same_probe?(entry, source, ffmpeg_input_args) do
      {:reply, :ok, Map.put(state, camera_name, Map.put(entry, :running, false))}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:get, camera_name}, _from, state) do
    entry = Map.get(state, camera_name, %{})
    {:reply, Map.get(entry, :info), state}
  end

  @impl true
  def handle_call({:summary, camera_name}, _from, state) do
    entry = Map.get(state, camera_name, %{})
    {:reply, summarize_info(Map.get(entry, :info)), state}
  end

  @impl true
  def handle_call({:summaries, camera_names}, _from, state) do
    summaries =
      camera_names
      |> Enum.filter(&is_binary/1)
      |> Map.new(fn camera_name ->
        entry = Map.get(state, camera_name, %{})
        {camera_name, summarize_info(Map.get(entry, :info))}
      end)

    {:reply, summaries, state}
  end

  @impl true
  def handle_call({:clear, camera_name}, _from, state) do
    {:reply, :ok, Map.delete(state, camera_name)}
  end

  defp same_probe?(entry, source, ffmpeg_input_args) do
    Map.get(entry, :source) == source and Map.get(entry, :ffmpeg_input_args) == ffmpeg_input_args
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
end
