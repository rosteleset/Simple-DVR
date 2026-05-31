defmodule SesameDvr.Web.WhepController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.WebRTCSessionStore

  @max_sdp_bytes 1_000_000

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
          |> put_resp_header("location", whep_session_path(camera.name, answer.session_id))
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

  defp read_sdp(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_sdp_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_sdp_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_sdp_bytes do
          {:error, :body_too_large, conn}
        else
          read_sdp(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp whep_session_path(camera_name, session_id) do
    "/#{URI.encode(camera_name)}/whep/#{URI.encode(session_id)}"
  end

  defp send_error(conn, :body_too_large) do
    send_resp(conn, 413, "SDP body too large")
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    send_resp(conn, 400, "Body read failed: #{inspect(reason)}")
  end

  defp send_error(conn, :codec_metadata_unavailable) do
    send_resp(conn, 503, "WHEP codec metadata unavailable")
  end

  defp send_error(conn, {:unsupported_video_codec, codec}) do
    send_resp(conn, 415, "Unsupported WHEP video codec: #{codec}")
  end

  defp send_error(conn, reason) do
    cond do
      FFmpegIngest.license_error?(reason) ->
        ControllerHelpers.send_license_error(conn, reason)

      native_unavailable?(reason) ->
        send_resp(conn, 503, "Native WebRTC is not available")

      offer_error?(reason) ->
        send_resp(conn, 400, "WHEP offer failed: #{inspect(reason)}")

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

  defp webrtc_whep_offer(config, camera, body) do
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
