defmodule SesameDvr.Ingest.ArchiveTargetBroker do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Native.FFmpegIngest

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def target_for(camera_name, unix_ms)
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    archive_target(camera_name, unix_ms)
  end

  @impl true
  def init(_opts), do: {:ok, %{}}

  @impl true
  def handle_info({:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}, state)
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) do
    result = target_for(camera_name, unix_ms)
    _ = FFmpegIngest.resolve_archive_target(request_id, result)
    {:noreply, state}
  end

  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, duration},
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    case register_committed_segment(
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration
         ) do
      :ok ->
        :ok

      {:error, reason} ->
        Logger.warning(
          "Archive target broker failed to register committed segment camera=#{camera_name} path=#{segment_path} reason=#{inspect(reason)}"
        )
    end

    {:noreply, state}
  end

  def handle_info(message, state) do
    Logger.debug("Archive target broker ignored unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  defp archive_target(camera_name, unix_ms) do
    config = Store.get()

    with {:ok, camera} <- fetch_camera(config, camera_name),
         {:ok, target} <- FileContract.archive_segment_target(config, camera, unix_ms) do
      {:ok, Map.take(target, [:volume_id, :tmp_path, :segment_path, :relative, :hour_key])}
    else
      {:error, _reason} = error -> error
      :error -> {:error, :camera_not_found}
      other -> {:error, {:unexpected_target_result, other}}
    end
  rescue
    error ->
      {:error, Exception.message(error)}
  catch
    kind, reason ->
      {:error, {kind, reason}}
  end

  defp fetch_camera(%Config{} = config, camera_name) do
    case Config.fetch_camera(config, camera_name) do
      {:ok, %Camera{} = camera} -> {:ok, camera}
      :error -> :error
    end
  end

  defp register_committed_segment(
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration
       ) do
    config = Store.get()

    with {:ok, _camera} <- fetch_camera(config, camera_name),
         {:ok, %Volume{} = volume} <- fetch_volume(config, volume_id),
         target <- %{
           layout: :archive_fmp4,
           volume_id: volume_id,
           volume: volume,
           camera: camera_name,
           unix_ms: unix_ms,
           relative: relative,
           hour_key: hour_key,
           hour_path: Path.dirname(segment_path),
           segment_path: segment_path
         },
         segment_metadata <- segment_metadata(duration),
         :ok <-
           ArchiveIndexQueue.enqueue([
             {target,
              [segment_duration: config.segment_duration, segment_metadata: segment_metadata]}
           ]) do
      SegmentIndex.segment_created(camera_name, segment_path, %{
        relative: relative,
        volume_id: volume_id,
        layout: :archive_fmp4,
        duration: Map.get(segment_metadata, :duration),
        duration_exact: Map.get(segment_metadata, :duration_exact, false)
      })

      :ok
    else
      {:error, _reason} = error -> error
      :error -> {:error, :camera_or_volume_not_found}
      other -> {:error, {:unexpected_register_result, other}}
    end
  rescue
    error -> {:error, Exception.message(error)}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp segment_metadata(duration) when is_number(duration) and duration > 0 do
    %{
      duration: duration,
      duration_exact: true,
      source_timing: %{source: "native_archive_fmp4_direct"},
      debug: %{writer: "archive_fmp4_direct"}
    }
  end

  defp segment_metadata(_duration) do
    %{
      duration_exact: false,
      source_timing: %{source: "native_archive_fmp4_direct"},
      debug: %{writer: "archive_fmp4_direct"}
    }
  end

  defp fetch_volume(%Config{} = config, volume_id) do
    config
    |> Config.storage_volumes()
    |> Enum.find(&(&1.id == volume_id))
    |> case do
      %Volume{} = volume -> {:ok, volume}
      nil -> :error
    end
  end
end
