defmodule SimpleMediaServer.Ingest.ProducerSelector do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera

  def effective_name(%Config{} = config, %Camera{} = camera) do
    case requested_name(config, camera) do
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
      _other -> normalize(default, "ffmpeg_nif")
    end
  end

  defp normalize(_value, default) when is_binary(default), do: normalize(default, "ffmpeg_nif")
  defp normalize(_value, _default), do: "ffmpeg_nif"
end
