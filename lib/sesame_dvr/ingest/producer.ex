defmodule SesameDvr.Ingest.Producer do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.Ingest.HlsPassthroughProducer
  alias SesameDvr.Ingest.ProducerSelector
  alias SesameDvr.Ingest.UdpMulticastPassthroughProducer

  @callback name() :: String.t()
  @callback log_source() :: String.t()
  @callback start(%Config{}, %Camera{}, non_neg_integer()) :: {:ok, map()} | {:error, term()}
  @callback stop(map(), non_neg_integer(), non_neg_integer()) :: :ok
  @callback request_stop(map() | nil) :: :ok | {:error, term()}
  @callback alive?(map() | nil) :: boolean()
  @callback health(map() | nil) :: map()
  @callback runtime_info(map() | nil) :: map()
  @optional_callbacks request_stop: 1, health: 1

  def validate_config(%Config{} = config) do
    Enum.each(config.cameras, &ProducerSelector.camera_name(config, &1))
    ProducerSelector.global_name(config)
    :ok
  rescue
    ArgumentError -> {:error, :invalid_ingest_producer}
  end

  def validate_config!(%Config{} = config) do
    case validate_config(config) do
      :ok ->
        :ok

      {:error, :invalid_ingest_producer} ->
        raise ArgumentError, "invalid ingest producer"
    end
  end

  def module(%Config{} = config, %Camera{} = camera) do
    case ProducerSelector.effective_name(config, camera) do
      "ffmpeg_nif" ->
        FFmpegNifProducer

      "hls_passthrough" ->
        HlsPassthroughProducer

      "udp_multicast_passthrough" ->
        UdpMulticastPassthroughProducer

      other ->
        raise ArgumentError, "invalid ingest producer: #{inspect(other)}"
    end
  end

  def name(%Config{} = config, %Camera{} = camera), do: module(config, camera).name()
end
