defmodule SimpleMediaServer.Ingest.Membrane.HttpMpegTsRtmpPublishPipeline do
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

    spec = [
      child(:source, %Membrane.Hackney.Source{
        location: stream_url,
        hackney_opts: [follow_redirect: true],
        max_retries: :infinity,
        retry_delay: Membrane.Time.seconds(1),
        is_live: true
      })
      |> child(:demuxer, %Membrane.MPEG.TS.Demuxer{drop_until_video_rai?: true})
    ]

    state = %{
      stream_id: stream_id,
      parent: parent,
      audio_mode: audio_mode,
      rtmp_url: rtmp_url,
      tracks_started?: false
    }

    {[spec: spec], state}
  end

  @impl true
  def handle_child_notification({:pmt, pmt}, :demuxer, _ctx, state) do
    if state.tracks_started? do
      {[], state}
    else
      rtmp_tracks =
        pmt.streams
        |> Enum.map(fn {pid, stream} -> track_from_stream(pid, stream) end)
        |> Enum.reject(&is_nil/1)
        |> maybe_drop_audio(state.audio_mode)
        |> rtmp_tracks()

      case rtmp_tracks do
        [] ->
          send(state.parent, {:sms_membrane, :rtmp_publish_skipped, state.stream_id, []})
          {[terminate: :shutdown], state}

        tracks ->
          notify_rtmp_status(tracks, state)
          spec = rtmp_sink_spec(tracks, state) ++ track_specs(tracks)
          {[spec: spec], %{state | tracks_started?: true}}
      end
    end
  end

  @impl true
  def handle_child_notification(notification, element, _ctx, state) do
    Logger.debug(
      "Membrane HTTP MPEG-TS RTMP publisher notification for #{state.stream_id}: #{inspect(element)} #{inspect(notification)}"
    )

    {[], state}
  end

  @impl true
  def handle_child_playing(_child, _ctx, state), do: {[], state}

  defp track_specs(tracks) do
    Enum.map(tracks, fn track ->
      get_child(:demuxer)
      |> via_out(Pad.ref(:output, track.pid), options: [pid: track.pid])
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

  defp rtmp_parser(link_builder, %{type: :audio}) do
    child(link_builder, {:aac_parser, make_ref()}, %Membrane.AAC.Parser{
      output_config: :esds,
      out_encapsulation: :none
    })
  end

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
    case Enum.find(tracks, &(&1.type == :video and &1.stream_type == :H264_AVC)) do
      nil ->
        []

      video ->
        audio = Enum.find(tracks, &(&1.type == :audio and &1.stream_type == :AAC_ADTS))
        [video | List.wrap(audio)]
    end
  end

  defp maybe_drop_audio(tracks, :off), do: Enum.reject(tracks, &(&1.type == :audio))
  defp maybe_drop_audio(tracks, _audio_mode), do: tracks

  defp rtmp_pad(%{type: type}), do: Pad.ref(type, 0)

  defp track_from_stream(pid, %{stream_type: :H264_AVC}) do
    %{type: :video, stream_type: :H264_AVC, pid: pid}
  end

  defp track_from_stream(pid, %{stream_type: :AAC_ADTS}) do
    %{type: :audio, stream_type: :AAC_ADTS, pid: pid}
  end

  defp track_from_stream(_pid, _stream), do: nil

  defp notify_rtmp_status(rtmp_tracks, state) do
    track_types = rtmp_tracks |> Enum.map(& &1.type) |> Enum.uniq()
    send(state.parent, {:sms_membrane, :rtmp_publish_enabled, state.stream_id, track_types})
  end
end
