defmodule SimpleMediaServer.Ingest.Producer do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegNifProducer
  alias SimpleMediaServer.Ingest.FFmpegProducer
  alias SimpleMediaServer.Ingest.MembraneProducer
  alias SimpleMediaServer.Ingest.ProducerSelector

  @callback name() :: String.t()
  @callback log_source() :: String.t()
  @callback start(%Config{}, %Camera{}, non_neg_integer()) :: {:ok, map()} | {:error, term()}
  @callback stop(map(), non_neg_integer(), non_neg_integer()) :: :ok
  @callback alive?(map() | nil) :: boolean()
  @callback runtime_info(map() | nil) :: map()

  def module(%Config{} = config, %Camera{} = camera) do
    case ProducerSelector.effective_name(config, camera) do
      "ffmpeg_nif" ->
        if FFmpegNifProducer.compatible?(camera), do: FFmpegNifProducer, else: FFmpegProducer

      "ffmpeg" ->
        FFmpegProducer

      "membrane" ->
        MembraneProducer

      _other ->
        FFmpegProducer
    end
  end

  def name(%Config{} = config, %Camera{} = camera), do: module(config, camera).name()
end
