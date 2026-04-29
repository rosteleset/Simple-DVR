defmodule SimpleMediaServer.Ingest.Membrane.RtspRtmpPublishPipeline do
  @moduledoc false

  use Membrane.Pipeline

  require Logger

  alias Membrane.Pad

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
    rtmp_url = Map.fetch!(opts, :rtmp_url)

    allowed_media_types =
      case audio_mode do
        :off -> [:video]
        _other -> [:video, :audio]
      end

    spec = [
      child(:source, %Membrane.RTSP.Source{
        stream_uri: stream_url,
        transport: :tcp,
        allowed_media_types: allowed_media_types,
        allowed_media_encodings: allowed_media_encodings(audio_mode),
        keep_alive_interval: Membrane.Time.seconds(45),
        parse_tracks?: false,
        on_connection_closed: :send_eos
      })
    ]

    state = %{stream_id: stream_id, parent: parent, rtmp_url: rtmp_url}

    {[spec: spec], state}
  end

  @impl true
  def handle_child_notification({:set_up_tracks, tracks}, :source, _ctx, state) do
    rtmp_tracks =
      tracks
      |> Enum.uniq_by(& &1.control_path)
      |> rtmp_tracks()

    case rtmp_tracks do
      [] ->
        summaries = Enum.map(tracks, &track_summary/1)
        send(state.parent, {:sms_membrane, :rtmp_publish_skipped, state.stream_id, summaries})
        {[terminate: :shutdown], state}

      tracks ->
        notify_rtmp_status(tracks, state)
        {[spec: rtmp_sink_spec(tracks, state) ++ track_specs(tracks)], state}
    end
  end

  @impl true
  def handle_child_notification(notification, element, _ctx, state) do
    Logger.debug(
      "Membrane RTMP publisher notification for #{state.stream_id}: #{inspect(element)} #{inspect(notification)}"
    )

    {[], state}
  end

  @impl true
  def handle_child_playing(_child, _ctx, state), do: {[], state}

  defp track_specs(tracks) do
    Enum.map(tracks, fn track ->
      get_child(:source)
      |> via_out(Pad.ref(:output, track.control_path))
      |> rtmp_parser(track)
      |> via_in(rtmp_pad(track))
      |> get_child(:rtmp_sink)
    end)
  end

  defp rtmp_parser(link_builder, %{type: :video}) do
    child(link_builder, {:rtmp_h264_parser, make_ref()}, %Membrane.H264.Parser{
      output_stream_structure: :avc1
    })
  end

  defp rtmp_parser(link_builder, _track), do: link_builder

  defp allowed_media_encodings(:off), do: video_encodings()
  defp allowed_media_encodings(_audio_mode), do: video_encodings() ++ aac_encodings()

  defp video_encodings, do: ["H264", "H265", "HEVC", "AVC"]
  defp aac_encodings, do: ["MPEG4-GENERIC", "MP4A-LATM", "AAC"]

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

  defp rtmp_tracks(tracks) do
    case Enum.find(tracks, &rtmp_video_track?/1) do
      nil ->
        []

      video ->
        audio = Enum.find(tracks, &rtmp_audio_track?/1)
        [video | List.wrap(audio)]
    end
  end

  defp rtmp_pad(%{type: type}), do: Pad.ref(type, 0)

  defp rtmp_video_track?(%{type: :video} = track) do
    encoding_upper(track) in ["H264", "AVC"]
  end

  defp rtmp_video_track?(_track), do: false

  defp rtmp_audio_track?(%{type: :audio} = track), do: aac?(track)
  defp rtmp_audio_track?(_track), do: false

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

  defp track_summary(track) do
    %{
      type: track.type,
      encoding: encoding_upper(track),
      control_path: track.control_path
    }
  end

  defp notify_rtmp_status(rtmp_tracks, state) do
    track_types = rtmp_tracks |> Enum.map(& &1.type) |> Enum.uniq()
    send(state.parent, {:sms_membrane, :rtmp_publish_enabled, state.stream_id, track_types})
  end
end
