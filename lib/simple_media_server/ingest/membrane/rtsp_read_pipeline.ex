defmodule SimpleMediaServer.Ingest.Membrane.RtspReadPipeline do
  @moduledoc false

  use Membrane.Pipeline

  require Logger

  alias Membrane.Pad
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

    allowed_media_types =
      case audio_mode do
        :off -> [:video]
        _other -> [:video, :audio]
      end

    segment_duration = Map.fetch!(opts, :segment_duration)
    chunk_target_duration = Map.get(opts, :chunk_target_duration)

    storage = %Membrane.HTTPAdaptiveStream.Storages.SendStorage{destination: parent}

    spec = [
      child(:source, %Membrane.RTSP.Source{
        stream_uri: stream_url,
        transport: :tcp,
        allowed_media_types: allowed_media_types,
        keep_alive_interval: Membrane.Time.hours(24),
        on_connection_closed: :send_eos
      }),
      child(:sink, %Membrane.HTTPAdaptiveStream.SinkBin{
        manifest_module: Membrane.HTTPAdaptiveStream.HLS,
        mode: :live,
        target_window_duration: Membrane.Time.seconds(120),
        storage: storage
      })
    ]

    state = %{
      stream_id: stream_id,
      parent: parent,
      segment_duration: segment_duration,
      chunk_target_duration: chunk_target_duration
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

      track_specs =
        Enum.map(supported, fn track ->
          encoding = sink_encoding(track)

          in_opts =
            [
              encoding: encoding,
              segment_duration: state.segment_duration,
              track_name: safe_track_name(track)
            ]
            |> maybe_put_partial(state.chunk_target_duration, state.segment_duration)

          get_child(:source)
          |> via_out(Pad.ref(:output, track.control_path))
          |> via_in(:input, options: in_opts)
          |> get_child(:sink)
        end)

      {[spec: track_specs], state}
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
