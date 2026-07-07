defmodule SesameDvr.Web.PlayerController do
  @moduledoc false

  import Plug.Conn

  require Logger

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config.Camera
  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackWarningThrottle
  alias SesameDvr.Web.StaticAsset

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

  def hot_patch_smoke do
    Enum.reduce_while(["index.html" | Map.keys(@assets)], :ok, fn filename, :ok ->
      path = HotPatch.static_asset_path("player", filename)

      if RawFileIO.regular?(path, source: :player_controller_hot_patch_asset_regular) do
        {:cont, :ok}
      else
        {:halt, {:error, {:missing_player_asset, filename}}}
      end
    end)
  end

  def playback_info(conn, camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", false) do
          payload =
            config
            |> playback_info_payload(camera)
            |> maybe_disable_archive_for_playback_auth(conn)

          ControllerHelpers.send_json(conn, 200, payload)
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        ControllerHelpers.send_json(conn, 404, %{error: "Camera not found"})
    end
  end

  def playback_warning(conn, camera_name) do
    conn = fetch_query_params(conn)

    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, _config, camera} ->
        with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "player", true) do
          log_playback_warning(conn, camera)
          send_resp(conn, 204, "")
        else
          {:error, conn, status, body} -> send_resp(conn, status, body)
        end

      :error ->
        send_resp(conn, 404, "Camera not found")
    end
  end

  defp serve_file(conn, filename, content_type) do
    StaticAsset.send_no_cache(conn, "player", filename, content_type, :player_controller_asset)
  end

  defp dvr_enabled?("false"), do: false
  defp dvr_enabled?("0"), do: false
  defp dvr_enabled?("no"), do: false
  defp dvr_enabled?("off"), do: false
  defp dvr_enabled?(_value), do: true

  defp playback_info_payload(config, camera) do
    runtime = RuntimeState.runtime_status(camera)
    summary = playback_summary(camera)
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
      preview: %{
        enabled: preview_available?(camera)
      },
      timelapse: %{
        enabled: camera.timelapse_enabled == true,
        framesPerHour: TimelapseGenerator.frames_per_hour(config, camera),
        playbackFps: camera.timelapse_playback_fps || 25
      },
      webrtc: %{
        available: webrtc_available?,
        running: running?,
        videoCodec: video_codec,
        audioCodec: audio_codec,
        externalBaseUrl: config.whep_external_base_url,
        reason: reason
      }
    }
    |> maybe_put_display_name(camera)
  end

  defp maybe_disable_archive_for_playback_auth(payload, conn) do
    if PlaybackAuth.archive_allowed?(conn) do
      payload
    else
      payload
      |> Map.put(:archiveEnabled, false)
      |> Map.update(:archive, %{enabled: false}, &Map.put(&1, :enabled, false))
    end
  end

  defp maybe_put_display_name(payload, %{display_name: display_name})
       when is_binary(display_name) do
    case String.trim(display_name) do
      "" -> payload
      value -> Map.put(payload, :displayName, value)
    end
  end

  defp maybe_put_display_name(payload, _camera), do: payload

  defp playback_summary(%Camera{} = camera) do
    if static_image_live_only?(camera) do
      %{status: "ok", videoCodec: "h264", audioCodec: nil}
    else
      FFprobeStore.summary_current(camera)
    end
  end

  defp static_image_live_only?(%Camera{} = camera) do
    camera.archive_enabled == false and Camera.static_image?(camera)
  end

  defp preview_available?(%Camera{source_type: "hls_passthrough"}), do: false
  defp preview_available?(%Camera{source_type: "udp_multicast_passthrough"}), do: false
  defp preview_available?(%Camera{}), do: true

  defp log_playback_warning(conn, camera) do
    params = conn.query_params || %{}

    case PlaybackWarningThrottle.allow?(camera.name, params) do
      {:log, suppressed} ->
        write_playback_warning(camera, params, suppressed)

      :skip ->
        :ok
    end
  end

  defp write_playback_warning(camera, params, suppressed) do
    FFmpegLogStore.append(camera.name, :warning, playback_warning_message(params, suppressed), %{
      source: "playback",
      event: "archive_playback_recovery",
      reason: log_value(params["reason"]),
      mode: log_value(params["mode"]),
      archiveUnix: log_value(params["archiveUnix"]),
      targetUnix: log_value(params["targetUnix"]),
      hlsType: log_value(params["hlsType"]),
      hlsDetails: log_value(params["hlsDetails"]),
      suppressed: suppressed
    })

    Logger.warning(
      "archive playback recovery warning " <>
        "camera=#{log_value(camera.name)} " <>
        "reason=#{log_value(params["reason"])} " <>
        "mode=#{log_value(params["mode"])} " <>
        "attempt=#{log_value(params["attempt"])} " <>
        "archive_unix=#{log_value(params["archiveUnix"])} " <>
        "target_unix=#{log_value(params["targetUnix"])} " <>
        "media_time=#{log_value(params["mediaTime"])} " <>
        "ready_state=#{log_value(params["readyState"])} " <>
        "network_state=#{log_value(params["networkState"])} " <>
        "video_error=#{log_value(params["videoError"])} " <>
        "hls_type=#{log_value(params["hlsType"])} " <>
        "hls_details=#{log_value(params["hlsDetails"])} " <>
        "hls_frag=#{log_value(params["hlsFrag"])} " <>
        "hls_frag_start=#{log_value(params["hlsFragStart"])} " <>
        "hls_frag_duration=#{log_value(params["hlsFragDuration"])} " <>
        "suppressed=#{log_value(suppressed)}"
    )
  end

  defp playback_warning_message(params, suppressed) do
    "Archive playback recovery " <>
      "reason=#{log_value(params["reason"])} " <>
      "archive_unix=#{log_value(params["archiveUnix"])} " <>
      "target_unix=#{log_value(params["targetUnix"])} " <>
      "hls=#{log_value(params["hlsType"])}/#{log_value(params["hlsDetails"])} " <>
      "video_error=#{log_value(params["videoError"])} " <>
      "suppressed=#{log_value(suppressed)}"
  end

  defp log_value(value) when is_binary(value) do
    sanitized =
      value
      |> String.trim()
      |> String.replace(~r/[\s\r\n]+/, "_")
      |> String.slice(0, 120)

    case sanitized do
      "" -> "-"
      sanitized -> sanitized
    end
  end

  defp log_value(value) when is_integer(value) or is_float(value), do: to_string(value)
  defp log_value(_value), do: "-"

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
