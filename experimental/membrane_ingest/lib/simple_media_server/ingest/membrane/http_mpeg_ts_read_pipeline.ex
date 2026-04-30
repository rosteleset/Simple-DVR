defmodule SimpleMediaServer.Ingest.Membrane.HttpMpegTsReadPipeline do
  @moduledoc false

  use Membrane.Pipeline

  require Logger

  alias Membrane.Pad
  alias SimpleMediaServer.Ingest.Membrane.BlackholeStorage
  alias SimpleMediaServer.Ingest.Membrane.ArchiveFmp4Storage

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
    segment_duration = Map.fetch!(opts, :segment_duration)
    chunk_target_duration = Map.get(opts, :chunk_target_duration)
    rtmp_url = normalize_rtmp_url(Map.get(opts, :rtmp_url))

    storage = storage(opts, parent)

    spec = [
      child(:source, %Membrane.Hackney.Source{
        location: stream_url,
        hackney_opts: [follow_redirect: true],
        max_retries: :infinity,
        retry_delay: Membrane.Time.seconds(1),
        is_live: true
      })
      |> child(:demuxer, %Membrane.MPEG.TS.Demuxer{drop_until_video_rai?: true}),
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
      audio_mode: audio_mode,
      segment_duration: segment_duration,
      chunk_target_duration: chunk_target_duration,
      rtmp_url: rtmp_url,
      tracks_started?: false,
      fingerprint: nil
    }

    {[spec: spec], state}
  end

  @impl true
  def handle_child_notification({:pmt, pmt}, :demuxer, _ctx, state) do
    tracks = supported_tracks(pmt, state)
    fingerprint = track_fingerprint(tracks)

    cond do
      not Enum.any?(tracks, &(&1.type == :video)) ->
        send(state.parent, {:sms_membrane, :no_supported_tracks, state.stream_id})
        {[terminate: :shutdown], state}

      state.tracks_started? and fingerprint != state.fingerprint ->
        send_tracks_ready(tracks, fingerprint, state)
        {[terminate: :shutdown], %{state | fingerprint: fingerprint}}

      state.tracks_started? ->
        {[], state}

      true ->
        send_tracks_ready(tracks, fingerprint, state)

        rtmp_tracks = rtmp_tracks(tracks, state)
        notify_rtmp_status(rtmp_tracks, tracks, state)

        spec = rtmp_sink_spec(rtmp_tracks, state) ++ track_specs(tracks, rtmp_tracks, state)

        {[spec: spec], %{state | tracks_started?: true, fingerprint: fingerprint}}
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
      "Membrane HTTP MPEG-TS notification for #{state.stream_id}: #{inspect(element)} #{inspect(notification)}"
    )

    {[], state}
  end

  @impl true
  def handle_child_playing(_child, _ctx, state), do: {[], state}

  defp supported_tracks(pmt, state) do
    pmt.streams
    |> Enum.map(fn {pid, stream} -> track_from_stream(pid, stream) end)
    |> Enum.reject(&is_nil/1)
    |> maybe_drop_audio(state.audio_mode)
    |> prefer_first_supported_tracks()
  end

  defp track_from_stream(pid, %{stream_type: :H264_AVC}) do
    %{
      type: :video,
      encoding: "H264",
      stream_type: :H264_AVC,
      pid: pid,
      control_path: "pid-#{pid}",
      track_name: "video_#{pid}"
    }
  end

  defp track_from_stream(pid, %{stream_type: :AAC_ADTS}) do
    %{
      type: :audio,
      encoding: "AAC",
      stream_type: :AAC_ADTS,
      pid: pid,
      control_path: "pid-#{pid}",
      track_name: "audio_#{pid}"
    }
  end

  defp track_from_stream(_pid, _stream), do: nil

  defp maybe_drop_audio(tracks, :off), do: Enum.reject(tracks, &(&1.type == :audio))
  defp maybe_drop_audio(tracks, _audio_mode), do: tracks

  defp prefer_first_supported_tracks(tracks) do
    [
      Enum.find(tracks, &(&1.type == :video)),
      Enum.find(tracks, &(&1.type == :audio))
    ]
    |> Enum.reject(&is_nil/1)
  end

  defp send_tracks_ready(tracks, fingerprint, state) do
    summaries = Enum.map(tracks, &track_summary/1)
    send(state.parent, {:sms_membrane, :tracks_ready, state.stream_id, fingerprint, summaries})
  end

  defp track_summary(track) do
    %{
      type: track.type,
      encoding: track.encoding,
      control_path: track.track_name,
      pid: track.pid,
      stream_type: track.stream_type
    }
  end

  defp track_fingerprint(tracks) do
    tracks
    |> Enum.sort_by(& &1.track_name)
    |> Enum.map(fn track -> {track.type, track.encoding, track.pid, track.stream_type} end)
  end

  defp track_specs(tracks, rtmp_tracks, state) do
    Enum.flat_map(tracks, fn track ->
      case {track.type, rtmp_pad(track, rtmp_tracks)} do
        {:video, nil} ->
          [demuxer_output(track) |> hls_input(track, state)]

        {:video, rtmp_pad} ->
          tee = {:rtmp_tee, track.track_name}

          [
            child(tee, Membrane.Tee.Parallel),
            demuxer_output(track) |> get_child(tee),
            get_child(tee)
            |> via_out(Pad.ref(:output, :hls))
            |> hls_input(track, state),
            get_child(tee)
            |> via_out(Pad.ref(:output, :rtmp))
            |> child({:rtmp_h264_parser, track.track_name}, %Membrane.H264.Parser{
              output_stream_structure: :avc1
            })
            |> via_in(rtmp_pad)
            |> get_child(:rtmp_sink)
          ]

        {:audio, nil} ->
          [
            demuxer_output(track)
            |> child({:aac_parser, track.track_name}, %Membrane.AAC.Parser{
              output_config: :esds,
              out_encapsulation: :none
            })
            |> hls_input(track, state)
          ]

        {:audio, rtmp_pad} ->
          tee = {:rtmp_tee, track.track_name}

          [
            child(tee, Membrane.Tee.Parallel),
            demuxer_output(track)
            |> child({:aac_parser, track.track_name}, %Membrane.AAC.Parser{
              output_config: :esds,
              out_encapsulation: :none
            })
            |> get_child(tee),
            get_child(tee)
            |> via_out(Pad.ref(:output, :hls))
            |> hls_input(track, state),
            get_child(tee)
            |> via_out(Pad.ref(:output, :rtmp))
            |> via_in(rtmp_pad)
            |> get_child(:rtmp_sink)
          ]
      end
    end)
  end

  defp storage(%{storage_mode: "blackhole"}, parent), do: %BlackholeStorage{destination: parent}

  defp storage(opts, parent) do
    %ArchiveFmp4Storage{
      destination: parent,
      config: Map.fetch!(opts, :config),
      camera: Map.fetch!(opts, :camera)
    }
  end

  defp demuxer_output(track) do
    get_child(:demuxer)
    |> via_out(Pad.ref(:output, track.pid), options: [pid: track.pid])
  end

  defp hls_input(link_builder, track, state) do
    link_builder
    |> via_in(Pad.ref(:input, track.track_name), options: hls_input_options(track, state))
    |> get_child(:sink)
  end

  defp hls_input_options(track, state) do
    [
      encoding: hls_encoding(track),
      segment_duration: state.segment_duration,
      track_name: track.track_name
    ]
    |> maybe_put_partial(state.chunk_target_duration, state.segment_duration)
  end

  defp hls_encoding(%{stream_type: :H264_AVC}), do: :H264
  defp hls_encoding(%{stream_type: :AAC_ADTS}), do: :AAC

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

  defp rtmp_tracks(_tracks, %{rtmp_url: nil}), do: []

  defp rtmp_tracks(tracks, _state) do
    case Enum.find(tracks, &(&1.type == :video and &1.stream_type == :H264_AVC)) do
      nil ->
        []

      video ->
        audio = Enum.find(tracks, &(&1.type == :audio and &1.stream_type == :AAC_ADTS))
        [video | List.wrap(audio)]
    end
  end

  defp rtmp_pad(track, rtmp_tracks) do
    if Enum.any?(rtmp_tracks, &(&1.track_name == track.track_name)) do
      Pad.ref(track.type, 0)
    end
  end

  defp notify_rtmp_status([], _tracks, %{rtmp_url: nil}), do: :ok

  defp notify_rtmp_status([], tracks, state) do
    summaries = Enum.map(tracks, &track_summary/1)
    send(state.parent, {:sms_membrane, :rtmp_publish_skipped, state.stream_id, summaries})
  end

  defp notify_rtmp_status(rtmp_tracks, _tracks, state) do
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
