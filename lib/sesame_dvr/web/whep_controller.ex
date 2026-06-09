defmodule SesameDvr.Web.WhepController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.WebRTCSessionStore

  @max_sdp_bytes 1_000_000
  @max_trickle_bytes 256_000

  def play(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "webrtc", false),
             {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["webrtc", "webrtc_whep"]),
             :ok <- PlaybackClientLimit.authorize_webrtc(conn, camera),
             {:ok, body, conn} <- read_sdp(conn, ""),
             {:ok, answer} <-
               webrtc_whep_offer(config, camera, body) do
          WebRTCSessionStore.track(conn, camera.name, answer.session_id)

          conn
          |> put_resp_header(
            "location",
            whep_session_location(config, camera.name, answer.session_id)
          )
          |> put_resp_content_type("application/sdp")
          |> send_resp(201, answer.answer_sdp)
        else
          {:error, conn, status, body} ->
            send_resp(conn, status, body)

          {:error, :max_client_users_exceeded} ->
            ControllerHelpers.send_license_error(conn, :max_client_users_exceeded)

          {:error, reason, conn} ->
            send_error(conn, reason)

          {:error, reason} ->
            send_error(conn, reason)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  def patch(conn, camera_name, session_id) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "webrtc", false),
             {:ok, conn} <- ControllerHelpers.authorize_license(conn, ["webrtc", "webrtc_whep"]),
             {:ok, body, conn} <- read_body(conn, "", @max_trickle_bytes),
             {:ok, candidates} <- parse_trickle_ice_body(body),
             :ok <- add_ice_candidates(camera.name, session_id, candidates) do
          send_resp(conn, 204, "")
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
          {:error, reason, conn} -> send_error(conn, reason)
          {:error, reason} -> send_error(conn, reason)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  def delete(conn, camera_name, session_id) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "webrtc", false),
             :ok <- FFmpegIngest.webrtc_close(session_id) do
          WebRTCSessionStore.remove(session_id)
          send_resp(conn, 204, "")
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
          {:error, reason} -> send_error(conn, reason)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp read_sdp(conn, acc), do: read_body(conn, acc, @max_sdp_bytes)

  defp read_body(conn, acc, max_bytes) do
    case Plug.Conn.read_body(conn, length: max_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > max_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > max_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc, max_bytes)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp whep_session_path(camera_name, session_id) do
    "/#{URI.encode(camera_name)}/whep/#{URI.encode(session_id)}"
  end

  defp whep_session_location(%Config{} = config, camera_name, session_id) do
    path = whep_session_path(camera_name, session_id)

    case external_whep_base_url(config) do
      nil -> path
      base -> base <> path
    end
  end

  defp external_whep_base_url(%Config{whep_external_base_url: value}) when is_binary(value) do
    value
    |> String.trim()
    |> String.trim_trailing("/")
    |> case do
      "" -> nil
      base -> base
    end
  end

  defp external_whep_base_url(_config), do: nil

  defp send_error(conn, :body_too_large) do
    send_resp(conn, 413, "SDP body too large")
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    send_resp(conn, 400, "Body read failed: #{inspect(reason)}")
  end

  defp send_error(conn, :invalid_trickle_ice_body) do
    send_resp(conn, 400, "Invalid WHEP ICE candidate body")
  end

  defp send_error(conn, :no_trickle_ice_candidates) do
    send_resp(conn, 400, "WHEP ICE candidate body has no candidates")
  end

  defp send_error(conn, :codec_metadata_unavailable) do
    send_resp(conn, 503, "WHEP codec metadata unavailable")
  end

  defp send_error(conn, {:unsupported_video_codec, codec}) do
    send_resp(conn, 415, "Unsupported WHEP video codec: #{codec}")
  end

  defp send_error(conn, "webrtc_session_not_found") do
    send_resp(conn, 404, "WHEP session not found")
  end

  defp send_error(conn, "webrtc_session_camera_mismatch") do
    send_resp(conn, 404, "WHEP session not found")
  end

  defp send_error(conn, "webrtc_session_closed") do
    send_resp(conn, 410, "WHEP session closed")
  end

  defp send_error(conn, reason) do
    cond do
      FFmpegIngest.license_error?(reason) ->
        ControllerHelpers.send_license_error(conn, reason)

      native_unavailable?(reason) ->
        send_resp(conn, 503, "Native WebRTC is not available")

      offer_error?(reason) ->
        send_resp(conn, 400, "WHEP offer failed: #{inspect(reason)}")

      ice_candidate_error?(reason) ->
        send_resp(conn, 400, "WHEP ICE candidate failed: #{inspect(reason)}")

      true ->
        send_resp(conn, 503, "WHEP failed: #{inspect(reason)}")
    end
  end

  defp native_unavailable?(%ErlangError{original: :nif_not_loaded}), do: true
  defp native_unavailable?(:nif_not_loaded), do: true

  defp native_unavailable?(reason) do
    reason
    |> inspect()
    |> String.contains?("nif_not_loaded")
  end

  defp offer_error?(reason) when is_binary(reason), do: String.contains?(reason, "offer")
  defp offer_error?(_reason), do: false

  defp ice_candidate_error?(reason) when is_binary(reason),
    do: String.contains?(reason, "ice_candidate") or String.contains?(reason, "candidate")

  defp ice_candidate_error?(_reason), do: false

  defp add_ice_candidates(camera_name, session_id, candidates) do
    Enum.reduce_while(candidates, :ok, fn candidate, :ok ->
      case add_ice_candidate(camera_name, session_id, candidate) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp add_ice_candidate(camera_name, session_id, candidate) do
    case Application.get_env(:sesame_dvr, :webrtc_add_ice_candidate_fun) do
      fun when is_function(fun, 4) ->
        fun.(camera_name, session_id, candidate.candidate, candidate.opts)

      _other ->
        FFmpegIngest.webrtc_add_ice_candidate(
          camera_name,
          session_id,
          candidate.candidate,
          candidate.opts
        )
    end
  end

  defp parse_trickle_ice_body(body) when is_binary(body) do
    body = String.trim(body)

    cond do
      body == "" ->
        {:error, :no_trickle_ice_candidates}

      true ->
        parse_trickle_ice_json(body) || parse_trickle_ice_sdpfrag(body)
    end
  end

  defp parse_trickle_ice_body(_body), do: {:error, :invalid_trickle_ice_body}

  defp parse_trickle_ice_json(body) do
    case Jason.decode(body) do
      {:ok, %{"candidate" => candidate} = payload} when is_binary(candidate) ->
        {:ok, [candidate_from_json(payload)]}

      _other ->
        nil
    end
  end

  defp candidate_from_json(payload) do
    %{
      candidate: normalize_candidate_line(Map.get(payload, "candidate")),
      opts:
        []
        |> maybe_put_string(:sdp_mid, Map.get(payload, "sdpMid"))
        |> maybe_put_mline_index(Map.get(payload, "sdpMLineIndex"))
        |> maybe_put_string(:username_fragment, Map.get(payload, "usernameFragment"))
    }
  end

  defp parse_trickle_ice_sdpfrag(body) do
    initial = %{
      candidates: [],
      end_of_candidates: false,
      sdp_mid: nil,
      sdp_mline_index: nil,
      mline_counter: -1,
      username_fragment: nil
    }

    body
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reduce(initial, &parse_trickle_line/2)
    |> candidates_from_trickle_state()
  end

  defp parse_trickle_line(line, state) do
    line = String.trim(line)

    cond do
      line == "" ->
        state

      String.starts_with?(line, "m=") ->
        %{
          state
          | mline_counter: state.mline_counter + 1,
            sdp_mline_index: state.mline_counter + 1
        }

      String.starts_with?(line, "a=mid:") ->
        %{state | sdp_mid: line |> String.replace_prefix("a=mid:", "") |> blank_to_nil()}

      String.starts_with?(line, "a=ice-ufrag:") ->
        %{
          state
          | username_fragment: line |> String.replace_prefix("a=ice-ufrag:", "") |> blank_to_nil()
        }

      line == "a=end-of-candidates" or line == "end-of-candidates" ->
        %{state | end_of_candidates: true}

      String.starts_with?(line, "a=candidate:") ->
        add_candidate_line(state, String.replace_prefix(line, "a=", ""))

      String.starts_with?(line, "candidate:") ->
        add_candidate_line(state, line)

      true ->
        state
    end
  end

  defp add_candidate_line(state, line) do
    candidate = %{
      candidate: normalize_candidate_line(line),
      opts:
        []
        |> maybe_put_string(:sdp_mid, state.sdp_mid)
        |> maybe_put_mline_index(state.sdp_mline_index)
        |> maybe_put_string(:username_fragment, state.username_fragment)
    }

    %{state | candidates: [candidate | state.candidates]}
  end

  defp candidates_from_trickle_state(%{candidates: candidates}) when candidates != [] do
    {:ok, Enum.reverse(candidates)}
  end

  defp candidates_from_trickle_state(%{end_of_candidates: true} = state) do
    {:ok,
     [
       %{
         candidate: "",
         opts:
           []
           |> maybe_put_string(:sdp_mid, state.sdp_mid)
           |> maybe_put_mline_index(state.sdp_mline_index)
           |> maybe_put_string(:username_fragment, state.username_fragment)
       }
     ]}
  end

  defp candidates_from_trickle_state(_state), do: {:error, :no_trickle_ice_candidates}

  defp normalize_candidate_line(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.replace_prefix("a=", "")
  end

  defp normalize_candidate_line(_value), do: ""

  defp maybe_put_string(opts, _key, nil), do: opts
  defp maybe_put_string(opts, _key, ""), do: opts

  defp maybe_put_string(opts, key, value) when is_binary(value) do
    case blank_to_nil(value) do
      nil -> opts
      value -> Keyword.put(opts, key, value)
    end
  end

  defp maybe_put_string(opts, _key, _value), do: opts

  defp maybe_put_mline_index(opts, value)
       when is_integer(value) and value >= 0 and value <= 65_535,
       do: Keyword.put(opts, :sdp_mline_index, value)

  defp maybe_put_mline_index(opts, _value), do: opts

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp webrtc_whep_offer(config, camera, body) do
    if static_image_live_only?(camera) do
      webrtc_static_image_whep_offer(config, camera, body)
    else
      webrtc_indexed_whep_offer(config, camera, body)
    end
  end

  defp webrtc_static_image_whep_offer(config, camera, body) do
    udp_port_range = Map.get(config, :webrtc_udp_port_range)

    case Application.get_env(:sesame_dvr, :webrtc_static_image_whep_offer_fun) do
      fun when is_function(fun, 4) ->
        fun.(camera.name, camera.source, body, udp_port_range)

      _other ->
        FFmpegIngest.webrtc_static_image_whep_offer(
          camera.name,
          camera.source,
          body,
          udp_port_range
        )
    end
  end

  defp webrtc_indexed_whep_offer(config, camera, body) do
    with {:ok, video_codec} <- webrtc_video_codec(camera) do
      audio_codec = webrtc_audio_codec(camera)
      udp_port_range = Map.get(config, :webrtc_udp_port_range)

      case Application.get_env(:sesame_dvr, :webrtc_whep_offer_fun) do
        fun when is_function(fun, 5) ->
          fun.(camera.name, body, video_codec, audio_codec, udp_port_range)

        fun when is_function(fun, 4) ->
          fun.(camera.name, body, video_codec, audio_codec)

        _other ->
          FFmpegIngest.webrtc_whep_offer(
            camera.name,
            body,
            video_codec,
            audio_codec,
            udp_port_range
          )
      end
    end
  end

  defp static_image_live_only?(%Camera{} = camera) do
    camera.archive_enabled == false and Camera.static_image?(camera)
  end

  defp webrtc_video_codec(camera) do
    case FFprobeStore.summary_current(camera) do
      %{videoCodec: codec} when is_binary(codec) -> normalize_video_codec(codec)
      %{"videoCodec" => codec} when is_binary(codec) -> normalize_video_codec(codec)
      _other -> {:error, :codec_metadata_unavailable}
    end
  end

  defp normalize_video_codec(codec) do
    case codec |> String.trim() |> String.downcase() do
      codec when codec in ["h264", "avc", "avc1"] -> {:ok, "h264"}
      codec when codec in ["hevc", "h265", "hvc1", "hev1"] -> {:ok, "h265"}
      "" -> {:error, :codec_metadata_unavailable}
      other -> {:error, {:unsupported_video_codec, other}}
    end
  end

  defp webrtc_audio_codec(camera) do
    case FFprobeStore.summary_current(camera) do
      %{audioCodec: codec} when is_binary(codec) -> normalize_audio_codec(codec)
      %{"audioCodec" => codec} when is_binary(codec) -> normalize_audio_codec(codec)
      _other -> "none"
    end
  end

  defp normalize_audio_codec(codec) do
    case codec |> String.trim() |> String.downcase() do
      codec when codec in ["pcma", "pcm_alaw", "alaw", "g711a"] -> "pcma"
      codec when codec in ["pcmu", "pcm_mulaw", "mulaw", "g711u"] -> "pcmu"
      _other -> "none"
    end
  end
end
