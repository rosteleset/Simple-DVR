defmodule Membrane.RTSP.Source.ConnectionManager do
  @moduledoc false

  require Membrane.Logger
  require Membrane.Pad

  alias Membrane.RTSP
  alias Membrane.RTSP.Source.State

  @content_type_header [{"accept", "application/sdp"}]
  @get_parameter_unsupported_statuses [405, 451, 501, 551]

  @type t() :: pid()
  @type media_types :: [:video | :audio | :application]
  @type connection_opts :: %{
          stream_uri: binary(),
          allowed_media_types: media_types(),
          allowed_media_encodings: [binary()] | nil
        }
  @type track_transport ::
          {:tcp, :gen_tcp.socket()}
          | {:udp, rtp_port :: :inet.port_number(), rtcp_port :: :inet.port_number()}
  @type track :: %{
          control_path: String.t(),
          type: :video | :audio | :application,
          framerate: ExSDP.Attribute.framerate_value() | nil,
          fmtp: ExSDP.Attribute.FMTP.t() | nil,
          rtpmap: ExSDP.Attribute.RTPMapping.t() | nil,
          transport: track_transport()
        }

  @typep connection_establishment_phase_return() ::
           {:ok, State.t()} | {:error, reason :: term(), State.t()}

  @spec transfer_rtsp_socket_control(RTSP.t(), pid()) :: :ok
  def transfer_rtsp_socket_control(rtsp_session, new_controller) do
    RTSP.transfer_socket_control(rtsp_session, new_controller)
  end

  @spec establish_connection(Membrane.UtilitySupervisor.t(), State.t()) :: State.t()
  def establish_connection(utility_supervisor, state) do
    state =
      with {:ok, state} <- start_rtsp_connection(utility_supervisor, state),
           {:ok, state} <- get_rtsp_description(state),
           {:ok, state} <- setup_rtsp_connection(state) do
        state
      else
        {:error, reason, state} -> handle_rtsp_error(reason, state)
      end

    state
  end

  @spec play(State.t()) :: State.t()
  def play(state) do
    Membrane.Logger.debug("ConnectionManager: Setting RTSP on play mode")

    case RTSP.play(state.rtsp_session) do
      {:ok, %{status: 200}} ->
        %{state | keep_alive_timer: start_keep_alive_timer(state), play_request_sent: true}

      _error ->
        handle_rtsp_error(:play_rtsp_failed, state)
    end
  end

  @spec keep_alive(State.t()) :: State.t()
  def keep_alive(state) do
    case do_keep_alive(state.keep_alive_method, state) do
      {:ok, method} ->
        %{state | keep_alive_method: method, keep_alive_timer: start_keep_alive_timer(state)}

      {:fallback, status} ->
        Membrane.Logger.info(
          "RTSP keepalive GET_PARAMETER returned #{status}; switching to OPTIONS"
        )

        case do_keep_alive(:options, state) do
          {:ok, :options} ->
            %{
              state
              | keep_alive_method: :options,
                keep_alive_timer: start_keep_alive_timer(state)
            }

          {:non_ok, :options, options_status} ->
            Membrane.Logger.debug(
              "RTSP keepalive OPTIONS returned #{options_status}; continuing session"
            )

            %{
              state
              | keep_alive_method: :options,
                keep_alive_timer: start_keep_alive_timer(state)
            }

          {:error, :options, reason} ->
            Membrane.Logger.warning(
              "RTSP keepalive OPTIONS failed: #{inspect(reason)}; continuing session"
            )

            %{
              state
              | keep_alive_method: :options,
                keep_alive_timer: start_keep_alive_timer(state)
            }
        end

      {:non_ok, method, status} ->
        Membrane.Logger.debug(
          "RTSP keepalive #{keep_alive_method_name(method)} returned #{status}; continuing session"
        )

        %{state | keep_alive_method: method, keep_alive_timer: start_keep_alive_timer(state)}

      {:error, method, reason} ->
        Membrane.Logger.warning(
          "RTSP keepalive #{keep_alive_method_name(method)} failed: #{inspect(reason)}; continuing session"
        )

        %{state | keep_alive_method: method, keep_alive_timer: start_keep_alive_timer(state)}
    end
  end

  defp do_keep_alive(:get_parameter, state) do
    Membrane.Logger.debug("Send GET_PARAMETER to keep RTSP session alive")

    case RTSP.get_parameter(state.rtsp_session) do
      {:ok, %{status: status}} when status >= 200 and status < 300 ->
        {:ok, :get_parameter}

      {:ok, %{status: status}} when status in @get_parameter_unsupported_statuses ->
        {:fallback, status}

      {:ok, %{status: status}} ->
        {:non_ok, :get_parameter, status}

      {:error, reason} ->
        {:error, :get_parameter, reason}
    end
  end

  defp do_keep_alive(:options, state) do
    Membrane.Logger.debug("Send OPTIONS to keep RTSP session alive")

    case RTSP.options(state.rtsp_session) do
      {:ok, %{status: status}} when status >= 200 and status < 300 -> {:ok, :options}
      {:ok, %{status: status}} -> {:non_ok, :options, status}
      {:error, reason} -> {:error, :options, reason}
    end
  end

  defp keep_alive_method_name(:get_parameter), do: "GET_PARAMETER"
  defp keep_alive_method_name(:options), do: "OPTIONS"

  @spec start_rtsp_connection(Membrane.UtilitySupervisor.t(), State.t()) ::
          connection_establishment_phase_return()
  defp start_rtsp_connection(utility_supervisor, state) do
    rtsp_session_child_spec = %{
      id: RTSP,
      start:
        {RTSP, :start_link,
         [
           state.stream_uri,
           [response_timeout: Membrane.Time.as_milliseconds(state.timeout, :round)]
         ]}
    }

    case Membrane.UtilitySupervisor.start_child(utility_supervisor, rtsp_session_child_spec) do
      {:ok, session} ->
        Process.monitor(session)
        {:ok, %{state | rtsp_session: session}}

      {:error, reason} ->
        {:error, reason, state}
    end
  end

  @spec get_rtsp_description(State.t()) :: connection_establishment_phase_return()
  defp get_rtsp_description(%{rtsp_session: rtsp_session} = state) do
    Membrane.Logger.debug("ConnectionManager: Getting RTSP description")

    case RTSP.describe(rtsp_session, @content_type_header) do
      {:ok, %{status: 200} = response} ->
        tracks = get_tracks(response, state.allowed_media_types, state.allowed_media_encodings)
        {:ok, %{state | tracks: tracks}}

      _result ->
        {:error, :getting_rtsp_description_failed, state}
    end
  end

  @spec setup_rtsp_connection(State.t()) :: connection_establishment_phase_return()
  defp setup_rtsp_connection(%{transport: :tcp} = state) do
    case setup_rtsp_connection_with_tcp(state.rtsp_session, state.tracks) do
      {:ok, tracks} -> {:ok, %{state | tracks: tracks}}
      {:error, reason} -> {:error, reason, state}
    end
  end

  defp setup_rtsp_connection(%{transport: {:udp, min_port, max_port}} = state) do
    case setup_rtsp_connection_with_udp(state.rtsp_session, min_port, max_port, state.tracks) do
      {:ok, tracks} -> {:ok, %{state | tracks: tracks}}
      {:error, reason} -> {:error, reason, state}
    end
  end

  @spec start_keep_alive_timer(State.t()) :: reference()
  defp start_keep_alive_timer(%{keep_alive_interval: interval}) do
    Process.send_after(self(), :keep_alive, interval |> Membrane.Time.as_milliseconds(:round))
  end

  @spec setup_rtsp_connection_with_tcp(RTSP.t(), [track()]) ::
          {:ok, tracks :: [track()]} | {:error, reason :: term()}
  defp setup_rtsp_connection_with_tcp(rtsp_session, tracks) do
    socket = RTSP.get_socket(rtsp_session)

    tracks
    |> Enum.with_index()
    |> Enum.reduce_while({:ok, []}, fn {track, idx}, {:ok, set_up_tracks} ->
      transport_header =
        [{"Transport", "RTP/AVP/TCP;unicast;interleaved=#{idx * 2}-#{idx * 2 + 1}"}]

      case RTSP.setup(rtsp_session, track.control_path, transport_header) do
        {:ok, %{status: 200}} ->
          {:cont, {:ok, [%{track | transport: {:tcp, socket}} | set_up_tracks]}}

        error ->
          Membrane.Logger.debug(
            "ConnectionManager: Setting up RTSP connection failed: #{inspect(error)}"
          )

          {:halt, {:error, :setting_up_rtsp_connection_failed}}
      end
    end)
  end

  @spec setup_rtsp_connection_with_udp(
          RTSP.t(),
          :inet.port_number(),
          :inet.port_number(),
          [track()],
          [track()]
        ) :: {:ok, tracks :: [track()]} | {:error, reason :: term()}
  defp setup_rtsp_connection_with_udp(
         rtsp_session,
         port,
         max_port,
         tracks,
         set_up_tracks \\ []
       )

  defp setup_rtsp_connection_with_udp(_rtsp_session, _port, _max_port, [], set_up_tracks) do
    {:ok, Enum.reverse(set_up_tracks)}
  end

  defp setup_rtsp_connection_with_udp(_rtsp_session, max_port, max_port, _tracks, _set_up_tracks) do
    # when current port is equal to max_port the range is already exceeded, because port + 1 is also required.
    {:error, :port_range_exceeded}
  end

  defp setup_rtsp_connection_with_udp(rtsp_session, port, max_port, tracks, set_up_tracks) do
    if port_taken?(port) or port_taken?(port + 1) do
      setup_rtsp_connection_with_udp(rtsp_session, port + 1, max_port, tracks, set_up_tracks)
    else
      transport_header = [{"Transport", "RTP/AVP/UDP;unicast;client_port=#{port}-#{port + 1}"}]
      [track | rest_tracks] = tracks

      case RTSP.setup(rtsp_session, track.control_path, transport_header) do
        {:ok, %{status: 200}} ->
          set_up_tracks = [%{track | transport: {:udp, port, port + 1}} | set_up_tracks]

          setup_rtsp_connection_with_udp(
            rtsp_session,
            port + 2,
            max_port,
            rest_tracks,
            set_up_tracks
          )

        _other ->
          {:error, :setup_failed}
      end
    end
  end

  @spec port_taken?(:inet.port_number()) :: boolean()
  defp port_taken?(port) do
    case :gen_udp.open(port, reuseaddr: true) do
      {:ok, socket} ->
        :inet.close(socket)
        false

      _error ->
        true
    end
  end

  @spec handle_rtsp_error(term(), State.t()) :: no_return()
  defp handle_rtsp_error(reason, state) do
    Membrane.Logger.error("could not connect to RTSP server due to: #{inspect(reason)}")
    if state.rtsp_session != nil, do: RTSP.close(state.rtsp_session)

    raise "RTSP connection failed, reason: #{inspect(reason)}"
  end

  @doc false
  @spec get_tracks(RTSP.Response.t(), media_types(), [binary()] | nil) :: [track()]
  def get_tracks(response, stream_types, allowed_encodings \\ nil)

  def get_tracks(%{body: %ExSDP{media: media_list}}, stream_types, allowed_encodings) do
    allowed_encodings = normalize_allowed_encodings(allowed_encodings)

    media_list
    |> Enum.filter(&(&1.type in stream_types))
    |> Enum.map(fn media ->
      %{
        control_path: get_attribute(media, "control", ""),
        framerate: get_attribute(media, :framerate, nil),
        type: media.type,
        rtpmap: get_attribute(media, ExSDP.Attribute.RTPMapping),
        fmtp: get_attribute(media, ExSDP.Attribute.FMTP),
        transport: nil
      }
    end)
    |> Enum.filter(&encoding_allowed?(&1, allowed_encodings))
  end

  @spec get_attribute(ExSDP.Media.t(), ExSDP.Attribute.key(), default) ::
          ExSDP.Attribute.t() | default
        when default: var
  defp get_attribute(video_attributes, attribute, default \\ nil) do
    case ExSDP.get_attribute(video_attributes, attribute) do
      {^attribute, value} -> value
      %^attribute{} = value -> value
      _other -> default
    end
  end

  defp normalize_allowed_encodings(nil), do: nil

  defp normalize_allowed_encodings(encodings) when is_list(encodings) do
    encodings
    |> Enum.map(&normalize_encoding/1)
    |> Enum.reject(&(&1 == ""))
    |> MapSet.new()
  end

  defp encoding_allowed?(_track, nil), do: true

  defp encoding_allowed?(%{rtpmap: %{encoding: encoding}}, allowed_encodings) do
    MapSet.member?(allowed_encodings, normalize_encoding(encoding))
  end

  defp encoding_allowed?(_track, _allowed_encodings), do: false

  defp normalize_encoding(encoding) when is_binary(encoding) do
    encoding
    |> String.trim()
    |> String.upcase()
  end

  defp normalize_encoding(_encoding), do: ""
end
