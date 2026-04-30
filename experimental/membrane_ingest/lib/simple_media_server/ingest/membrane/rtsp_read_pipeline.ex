defmodule SimpleMediaServer.Ingest.Membrane.RtspReadPipeline do
  @moduledoc false

  use Membrane.Pipeline

  require Logger

  alias Membrane.Pad
  alias SimpleMediaServer.Ingest.Membrane.BlackholeStorage
  alias SimpleMediaServer.Ingest.Membrane.ArchiveFmp4Storage
  alias SimpleMediaServer.Ingest.Membrane.TrackFingerprint

  @doc false
  def start_link(opts) when is_map(opts) do
    Membrane.Pipeline.start_link(__MODULE__, opts)
  end

  @impl true
  def handle_init(_ctx, opts) do
    stream_url = Map.fetch!(opts, :stream_url)
    stream_id = Map.fetch!(opts, :stream_id)
    parent = Map.fetch!(opts, :parent)
    audio_mode = Map.get(opts, :audio_mode, :asis)
    h265_repeat_parameter_sets? = Map.get(opts, :h265_repeat_parameter_sets?, true)

    allowed_media_types =
      case audio_mode do
        :off -> [:video]
        _other -> [:video, :audio]
      end

    segment_duration = Map.fetch!(opts, :segment_duration)
    chunk_target_duration = Map.get(opts, :chunk_target_duration)
    rtmp_url = normalize_rtmp_url(Map.get(opts, :rtmp_url))

    storage = storage(opts, parent)

    spec = [
      child(:source, %Membrane.RTSP.Source{
        stream_uri: stream_url,
        transport: :tcp,
        allowed_media_types: allowed_media_types,
        allowed_media_encodings: allowed_media_encodings(audio_mode),
        keep_alive_interval: Membrane.Time.seconds(45),
        parse_tracks?: false,
        on_connection_closed: :send_eos
      }),
      child(:sink, %Membrane.HTTPAdaptiveStream.SinkBin{
        manifest_module: Membrane.HTTPAdaptiveStream.HLS,
        mode: :live,
        target_window_duration: Membrane.Time.seconds(120),
        h265_repeat_parameter_sets?: h265_repeat_parameter_sets?,
        storage: storage
      })
    ]

    state = %{
      stream_id: stream_id,
      parent: parent,
      segment_duration: segment_duration,
      chunk_target_duration: chunk_target_duration,
      rtmp_url: rtmp_url
    }

    {[spec: spec], state}
  end

  @impl true
  def handle_child_notification({:set_up_tracks, tracks}, :source, _ctx, state) do
    supported =
      tracks
      |> Enum.uniq_by(& &1.control_path)
      |> Enum.filter(&track_supported?/1)

    if supported == [] do
      send(state.parent, {:sms_membrane, :no_supported_tracks, state.stream_id})
      {[terminate: :shutdown], state}
    else
      fingerprint = TrackFingerprint.build(supported)
      summaries = Enum.map(supported, &track_summary/1)

      send(state.parent, {:sms_membrane, :tracks_ready, state.stream_id, fingerprint, summaries})

      rtmp_tracks = rtmp_tracks(supported, state)
      notify_rtmp_status(rtmp_tracks, summaries, state)

      track_specs = hls_track_specs(supported, rtmp_tracks, state)
      rtmp_sink_spec = rtmp_sink_spec(rtmp_tracks, state)

      {[spec: rtmp_sink_spec ++ track_specs], state}
    end
  end

  @impl true
  def handle_child_notification({:track_playable, _ref}, :sink, _ctx, state) do
    send(state.parent, {:sms_membrane, :track_playable, state.stream_id})
    {[], state}
  end

  @impl true
  def handle_child_notification(notification, element, _ctx, state) do
    Logger.debug(
      "Membrane notification for #{state.stream_id}: #{inspect(element)} #{inspect(notification)}"
    )

    {[], state}
  end

  @impl true
  def handle_child_playing(_child, _ctx, state), do: {[], state}

  defp track_supported?(%{type: :video} = track), do: h26x?(track)
  defp track_supported?(%{type: :audio} = track), do: aac?(track)
  defp track_supported?(_track), do: false

  defp allowed_media_encodings(:off), do: video_encodings()
  defp allowed_media_encodings(_audio_mode), do: video_encodings() ++ aac_encodings()

  defp video_encodings, do: ["H264", "H265", "HEVC", "AVC"]
  defp aac_encodings, do: ["MPEG4-GENERIC", "MP4A-LATM", "AAC"]

  defp h26x?(track) do
    encoding = encoding_upper(track)
    encoding in ["H264", "H265", "HEVC", "AVC"]
  end

  defp aac?(track) do
    encoding = encoding_upper(track)
    String.contains?(encoding, "AAC") or encoding in ["MP4A-LATM", "MPEG4-GENERIC"]
  end

  defp encoding_upper(track) do
    case track.rtpmap do
      %{encoding: name} when is_binary(name) -> String.upcase(name)
      _other -> ""
    end
  end

  defp sink_encoding(%{type: :audio}), do: :AAC

  defp sink_encoding(%{type: :video} = track) do
    encoding = encoding_upper(track)
    if encoding in ["H265", "HEVC"], do: :H265, else: :H264
  end

  defp track_summary(track) do
    %{
      type: track.type,
      encoding: encoding_upper(track),
      control_path: track.control_path
    }
  end

  defp safe_track_name(track) do
    hash =
      :sha256
      |> :crypto.hash("#{track.type}:#{track.control_path}")
      |> Base.encode16(case: :lower)
      |> binary_part(0, 12)

    "#{track.type}_#{hash}"
  end

  defp hls_track_specs(supported, rtmp_tracks, state) do
    Enum.flat_map(supported, fn track ->
      in_opts = hls_input_options(track, state)

      case rtmp_pad(track, rtmp_tracks) do
        nil ->
          [
            get_child(:source)
            |> via_out(Pad.ref(:output, track.control_path))
            |> via_in(:input, options: in_opts)
            |> get_child(:sink)
          ]

        rtmp_pad ->
          tee = {:rtmp_tee, safe_track_name(track)}

          [
            child(tee, Membrane.Tee.Parallel),
            get_child(:source)
            |> via_out(Pad.ref(:output, track.control_path))
            |> get_child(tee),
            get_child(tee)
            |> via_out(Pad.ref(:output, :hls))
            |> via_in(:input, options: in_opts)
            |> get_child(:sink),
            get_child(tee)
            |> via_out(Pad.ref(:output, :rtmp))
            |> rtmp_parser(track)
            |> via_in(rtmp_pad)
            |> get_child(:rtmp_sink)
          ]
      end
    end)
  end

  defp rtmp_parser(link_builder, %{type: :video}) do
    child(link_builder, {:rtmp_h264_parser, make_ref()}, %Membrane.H264.Parser{
      output_stream_structure: :avc1
    })
  end

  defp rtmp_parser(link_builder, _track), do: link_builder

  defp hls_input_options(track, state) do
    [
      encoding: sink_encoding(track),
      segment_duration: state.segment_duration,
      track_name: safe_track_name(track)
    ]
    |> maybe_put_partial(state.chunk_target_duration, state.segment_duration)
  end

  defp rtmp_sink_spec([], _state), do: []

  defp rtmp_sink_spec(rtmp_tracks, state) do
    track_types = rtmp_tracks |> Enum.map(& &1.type) |> Enum.uniq()

    [
      child(:rtmp_sink, %Membrane.RTMP.Sink{
        rtmp_url: state.rtmp_url,
        tracks: track_types,
        max_attempts: 5
      })
    ]
  end

  defp storage(%{storage_mode: "blackhole"}, parent), do: %BlackholeStorage{destination: parent}

  defp storage(opts, parent) do
    %ArchiveFmp4Storage{
      destination: parent,
      config: Map.fetch!(opts, :config),
      camera: Map.fetch!(opts, :camera)
    }
  end

  defp rtmp_tracks(_supported, %{rtmp_url: nil}), do: []

  defp rtmp_tracks(supported, _state) do
    case Enum.find(supported, &rtmp_video_track?/1) do
      nil ->
        []

      video ->
        audio = Enum.find(supported, &rtmp_audio_track?/1)
        [video | List.wrap(audio)]
    end
  end

  defp rtmp_pad(track, rtmp_tracks) do
    if Enum.any?(rtmp_tracks, &same_track?(&1, track)) do
      Pad.ref(track.type, 0)
    end
  end

  defp same_track?(left, right),
    do: left.control_path == right.control_path and left.type == right.type

  defp rtmp_video_track?(%{type: :video} = track) do
    encoding_upper(track) in ["H264", "AVC"]
  end

  defp rtmp_video_track?(_track), do: false

  defp rtmp_audio_track?(%{type: :audio} = track), do: aac?(track)
  defp rtmp_audio_track?(_track), do: false

  defp notify_rtmp_status([], _summaries, %{rtmp_url: nil}), do: :ok

  defp notify_rtmp_status([], summaries, state) do
    send(state.parent, {:sms_membrane, :rtmp_publish_skipped, state.stream_id, summaries})
  end

  defp notify_rtmp_status(rtmp_tracks, _summaries, state) do
    track_types = rtmp_tracks |> Enum.map(& &1.type) |> Enum.uniq()
    send(state.parent, {:sms_membrane, :rtmp_publish_enabled, state.stream_id, track_types})
  end

  defp normalize_rtmp_url(url) when is_binary(url) do
    url = String.trim(url)

    if String.match?(url, ~r/^rtmps?:\/\//i) do
      url
    end
  end

  defp normalize_rtmp_url(_url), do: nil

  defp maybe_put_partial(opts, nil, _segment), do: opts

  defp maybe_put_partial(opts, partial, segment)
       when is_integer(partial) and is_integer(segment) and partial > 0 and segment > 0 do
    if partial <= segment do
      Keyword.put(opts, :partial_segment_duration, partial)
    else
      opts
    end
  end
end
