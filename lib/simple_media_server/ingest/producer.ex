defmodule SimpleMediaServer.Ingest.Producer do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.MembraneProducer

  @callback name() :: String.t()
  @callback log_source() :: String.t()
  @callback start(%Config{}, %Camera{}, non_neg_integer()) :: {:ok, map()} | {:error, term()}
  @callback stop(map(), non_neg_integer(), non_neg_integer()) :: :ok
  @callback alive?(map() | nil) :: boolean()
  @callback runtime_info(map() | nil) :: map()

  def module(%Config{} = config, %Camera{} = camera) do
    case producer_name(config, camera) do
      "ffmpeg" -> FFmpegProducer
      "membrane" -> membrane_module(camera)
      _other -> FFmpegProducer
    end
  end

  def name(%Config{} = config, %Camera{} = camera), do: module(config, camera).name()

  defp producer_name(%Config{} = config, %Camera{} = camera) do
    case camera.ingest_producer do
      value when is_binary(value) -> normalize(value, config.ingest_producer)
      _other -> normalize(config.ingest_producer, "membrane")
    end
  end

  defp normalize(value, default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "ffmpeg" -> "ffmpeg"
      "membrane" -> "membrane"
      _other -> default
    end
  end

  defp normalize(_value, default), do: default

  defp membrane_module(%Camera{} = camera) do
    if membrane_source?(camera.source) do
      MembraneProducer
    else
      FFmpegProducer
    end
  end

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
