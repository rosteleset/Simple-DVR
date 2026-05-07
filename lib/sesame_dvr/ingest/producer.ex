defmodule SesameDvr.Ingest.Producer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.Ingest.FFmpegProducer
  alias SesameDvr.Ingest.ProducerSelector
  alias SesameDvr.Version

  @callback name() :: String.t()
  @callback log_source() :: String.t()
  @callback start(%Config{}, %Camera{}, non_neg_integer()) :: {:ok, map()} | {:error, term()}
  @callback stop(map(), non_neg_integer(), non_neg_integer()) :: :ok
  @callback alive?(map() | nil) :: boolean()
  @callback runtime_info(map() | nil) :: map()

  def module(%Config{} = config, %Camera{} = camera) do
    case ProducerSelector.effective_name(config, camera) do
      "ffmpeg_nif" ->
        if FFmpegNifProducer.compatible?(config, camera),
          do: FFmpegNifProducer,
          else: FFmpegProducer

      "ffmpeg" ->
        if Version.protected?(), do: FFmpegNifProducer, else: FFmpegProducer

      _other ->
        if Version.protected?(), do: FFmpegNifProducer, else: FFmpegProducer
    end
  end

  def name(%Config{} = config, %Camera{} = camera), do: module(config, camera).name()
end
