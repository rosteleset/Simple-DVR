defmodule SimpleMediaServer.Ingest.ProducerSelector do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera

  def effective_name(%Config{} = config, %Camera{} = camera) do
    case requested_name(config, camera) do
      "membrane" ->
        if membrane_source?(camera.source), do: "membrane", else: "ffmpeg"

      "ffmpeg" ->
        "ffmpeg"

      "ffmpeg_nif" ->
        "ffmpeg_nif"
    end
  end

  defp requested_name(%Config{} = config, %Camera{} = camera) do
    case camera.ingest_producer do
      value when is_binary(value) -> normalize(value, config.ingest_producer)
      _other -> normalize(config.ingest_producer, "ffmpeg_nif")
    end
  end

  defp normalize(value, default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "ffmpeg" -> "ffmpeg"
      "ffmpeg_cli" -> "ffmpeg"
      "ffmpegcli" -> "ffmpeg"
      "ffmpeg_nif" -> "ffmpeg_nif"
      "ffmpegnif" -> "ffmpeg_nif"
      "membrane" -> "membrane"
      _other -> normalize(default, "ffmpeg")
    end
  end

  defp normalize(_value, default) when is_binary(default), do: normalize(default, "ffmpeg")
  defp normalize(_value, _default), do: "ffmpeg"

  defp membrane_source?(source) when is_binary(source) do
    rtsp_source?(source) or http_mpeg_ts_source?(source)
  end

  defp membrane_source?(_source), do: false

  defp rtsp_source?(source), do: String.match?(source, ~r/^rtsps?:\/\//i)

  defp http_mpeg_ts_source?(source) do
    if String.match?(source, ~r/^https?:\/\//i) do
      case URI.parse(source) do
        %URI{path: path} when is_binary(path) -> String.match?(path, ~r/\.ts$/i)
        _other -> false
      end
    else
      false
    end
  end
end
