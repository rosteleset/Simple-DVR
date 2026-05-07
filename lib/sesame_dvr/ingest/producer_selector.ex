defmodule SesameDvr.Ingest.ProducerSelector do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera

  def effective_name(%Config{} = config, %Camera{} = camera) do
    case camera_name(config, camera) do
      "ffmpeg" ->
        "ffmpeg"

      "ffmpeg_nif" ->
        "ffmpeg_nif"
    end
  end

  def global_name(%Config{} = config) do
    normalize(config.ingest_producer, "ffmpeg_nif")
  end

  def camera_name(%Config{} = config, %Camera{} = camera) do
    requested_name(config, camera)
  end

  defp requested_name(%Config{} = config, %Camera{} = camera) do
    case camera.ingest_producer do
      value when is_binary(value) -> normalize(value, config.ingest_producer)
      _other -> normalize(config.ingest_producer, "ffmpeg_nif")
    end
  end

  defp normalize(value, _default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() |> String.replace(~r/[\s-]+/, "_") do
      "ffmpeg" -> "ffmpeg"
      "ffmpeg_cli" -> "ffmpeg"
      "ffmpeg_nif" -> "ffmpeg_nif"
      _other -> raise ArgumentError, "invalid ingest producer: #{inspect(value)}"
    end
  end

  defp normalize(_value, default) when is_binary(default), do: normalize(default, "ffmpeg_nif")
  defp normalize(_value, _default), do: "ffmpeg_nif"
end
