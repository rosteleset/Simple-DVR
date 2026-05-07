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

  def validate_config(%Config{} = config) do
    if Version.protected?() do
      case protected_ffmpeg_locations(config) do
        [] -> :ok
        locations -> {:error, {:protected_ingest_producer_unsupported, locations}}
      end
    else
      :ok
    end
  end

  def validate_config!(%Config{} = config) do
    case validate_config(config) do
      :ok ->
        :ok

      {:error, {:protected_ingest_producer_unsupported, locations}} ->
        raise_protected_ffmpeg!(locations)
    end
  end

  def module(%Config{} = config, %Camera{} = camera) do
    case ProducerSelector.effective_name(config, camera) do
      "ffmpeg_nif" ->
        FFmpegNifProducer

      "ffmpeg" ->
        if Version.protected?() do
          raise_protected_ffmpeg!([camera_location(config, camera)])
        else
          FFmpegProducer
        end

      other ->
        raise ArgumentError, "invalid ingest producer: #{inspect(other)}"
    end
  end

  def name(%Config{} = config, %Camera{} = camera), do: module(config, camera).name()

  defp protected_ffmpeg_locations(%Config{} = config) do
    global =
      case ProducerSelector.global_name(config) do
        "ffmpeg" -> ["global ingestProducer"]
        _other -> []
      end

    camera_locations =
      config.cameras
      |> Enum.filter(fn
        %Camera{ingest_producer: value} = camera when is_binary(value) ->
          ProducerSelector.camera_name(config, camera) == "ffmpeg"

        _other ->
          false
      end)
      |> Enum.map(&camera_location(config, &1))

    global ++ camera_locations
  end

  defp camera_location(%Config{} = config, %Camera{} = camera) do
    if is_binary(camera.ingest_producer) do
      "camera #{camera.name} ingestProducer"
    else
      case ProducerSelector.global_name(config) do
        "ffmpeg" -> "global ingestProducer"
        _other -> "camera #{camera.name} ingestProducer"
      end
    end
  end

  defp raise_protected_ffmpeg!(locations) do
    raise ArgumentError,
          "ffmpeg ingest producer is not supported in protected runtime; " <>
            "use ffmpeg_nif (#{Enum.join(Enum.uniq(locations), ", ")})"
  end
end
