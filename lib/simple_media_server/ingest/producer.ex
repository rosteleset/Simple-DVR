defmodule SimpleMediaServer.Ingest.Producer do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FFmpegProducer

  @callback name() :: String.t()
  @callback log_source() :: String.t()
  @callback start(%Config{}, %Camera{}, non_neg_integer()) :: {:ok, map()} | {:error, term()}
  @callback stop(map(), non_neg_integer(), non_neg_integer()) :: :ok
  @callback alive?(map() | nil) :: boolean()
  @callback runtime_info(map() | nil) :: map()

  def module(%Config{} = _config, %Camera{} = _camera), do: FFmpegProducer
end
