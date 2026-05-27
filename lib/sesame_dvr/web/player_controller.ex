defmodule SesameDvr.Web.PlayerController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  @assets %{
    "app.js" => "application/javascript",
    "styles.css" => "text/css"
  }

  def index(conn, camera_name) do
    dvr? =
      conn
      |> fetch_query_params()
      |> Map.get(:params)
      |> Map.get("dvr", "true")
      |> String.downcase()
      |> dvr_enabled?()

    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        dvr? = dvr? and camera.archive_enabled != false

        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", dvr?) do
          serve_file(conn, "index.html", "text/html")
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  def asset(conn, filename) do
    case Map.fetch(@assets, filename) do
      {:ok, content_type} -> serve_file(conn, filename, content_type)
      :error -> send_resp(conn, 404, "Not found")
    end
  end

  def playback_info(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", false) do
          ControllerHelpers.send_json(conn, 200, playback_info_payload(camera))
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
    end
  end

  defp serve_file(conn, filename, content_type) do
    path = Application.app_dir(:sesame_dvr, Path.join(["priv", "player", filename]))

    if File.regular?(path) do
      conn
      |> put_resp_content_type(content_type)
      |> put_resp_header("cache-control", "no-cache")
      |> send_file(200, path)
    else
      send_resp(conn, 404, "Not found")
    end
  end

  defp dvr_enabled?("false"), do: false
  defp dvr_enabled?("0"), do: false
  defp dvr_enabled?("no"), do: false
  defp dvr_enabled?("off"), do: false
  defp dvr_enabled?(_value), do: true

  defp playback_info_payload(camera) do
    runtime = RuntimeState.runtime_status(camera)
    summary = FFprobeStore.summary_current(camera)
    running? = Map.get(runtime, :running) == true
    {video_codec, video_reason} = webrtc_video_codec(summary)
    audio_codec = webrtc_audio_codec(summary)

    webrtc_available? = running? and is_binary(video_codec)

    reason =
      cond do
        webrtc_available? -> nil
        not running? -> "not_running"
        true -> video_reason
      end

    %{
      stream: camera.name,
      live: %{
        hls: true,
        running: running?
      },
      archive: %{
        enabled: camera.archive_enabled != false
      },
      webrtc: %{
        available: webrtc_available?,
        running: running?,
        videoCodec: video_codec,
        audioCodec: audio_codec,
        reason: reason
      }
    }
    |> maybe_put_display_name(camera)
  end

  defp maybe_put_display_name(payload, %{display_name: display_name})
       when is_binary(display_name) do
    case String.trim(display_name) do
      "" -> payload
      value -> Map.put(payload, :displayName, value)
    end
  end

  defp maybe_put_display_name(payload, _camera), do: payload

  defp webrtc_video_codec(%{status: "ok", videoCodec: codec}), do: normalize_video_codec(codec)

  defp webrtc_video_codec(%{"status" => "ok", "videoCodec" => codec}),
    do: normalize_video_codec(codec)

  defp webrtc_video_codec(nil), do: {nil, "codec_metadata_unavailable"}
  defp webrtc_video_codec(_summary), do: {nil, "codec_metadata_unavailable"}

  defp normalize_video_codec(codec) when is_binary(codec) do
    case codec |> String.trim() |> String.downcase() do
      codec when codec in ["h264", "avc", "avc1"] -> {"h264", nil}
      codec when codec in ["hevc", "h265", "hvc1", "hev1"] -> {"h265", nil}
      "" -> {nil, "codec_metadata_unavailable"}
      _other -> {nil, "unsupported_video_codec"}
    end
  end

  defp normalize_video_codec(_codec), do: {nil, "codec_metadata_unavailable"}

  defp webrtc_audio_codec(%{status: "ok", audioCodec: codec}), do: normalize_audio_codec(codec)

  defp webrtc_audio_codec(%{"status" => "ok", "audioCodec" => codec}),
    do: normalize_audio_codec(codec)

  defp webrtc_audio_codec(_summary), do: "none"

  defp normalize_audio_codec(codec) when is_binary(codec) do
    case codec |> String.trim() |> String.downcase() do
      codec when codec in ["pcma", "pcm_alaw", "alaw", "g711a"] -> "pcma"
      codec when codec in ["pcmu", "pcm_mulaw", "mulaw", "g711u"] -> "pcmu"
      _other -> "none"
    end
  end

  defp normalize_audio_codec(_codec), do: "none"
end
