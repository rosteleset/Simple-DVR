defmodule SesameDvr.Ingest.ArchiveTargetBroker do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Ingest.ArchiveIndexQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Native.FFmpegIngest

  @default_config_cache_ttl_ms 1_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def target_for(camera_name, unix_ms)
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    Store.get()
    |> build_config_context()
    |> archive_target(camera_name, unix_ms)
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       config_cache: nil,
       config_cache_ttl_ms: option_ms(opts, :config_cache_ttl_ms, @default_config_cache_ttl_ms, 0)
     }}
  end

  @impl true
  def handle_info({:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}, state)
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) do
    {context, state} = config_context(state)
    result = archive_target(context, camera_name, unix_ms)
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
    {context, state} = config_context(state)

    case register_committed_segment(
           context,
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration
         ) do
      :ok ->
        DiskFlowMetrics.record_archive_segment(camera_name, segment_path, unix_ms)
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

  defp archive_target(%{config: config} = context, camera_name, unix_ms) do
    with {:ok, camera} <- fetch_camera(context, camera_name),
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

  defp fetch_camera(%{cameras_by_name: cameras_by_name}, camera_name) do
    case Map.fetch(cameras_by_name, camera_name) do
      {:ok, %Camera{} = camera} -> {:ok, camera}
      :error -> :error
    end
  end

  defp register_committed_segment(
         %{config: config} = context,
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration
       ) do
    with {:ok, _camera} <- fetch_camera(context, camera_name),
         {:ok, %Volume{} = volume} <- fetch_volume(context, volume_id),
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
      notify_segment_index(context, camera_name, segment_path, %{
        relative: relative,
        volume_id: volume_id,
        layout: :archive_fmp4,
        writer_committed: true,
        unix: div(unix_ms, 1_000),
        hour_key: hour_key,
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

  defp fetch_volume(%{volumes_by_id: volumes_by_id}, volume_id) do
    case Map.get(volumes_by_id, volume_id) do
      %Volume{} = volume -> {:ok, volume}
      nil -> :error
    end
  end

  defp notify_segment_index(
         %{segment_index_pids_by_name: pids_by_name},
         camera_name,
         path,
         metadata
       ) do
    case Map.get(pids_by_name, camera_name) do
      pid when is_pid(pid) ->
        if Process.alive?(pid) do
          SegmentIndex.segment_created_pid(pid, path, metadata)
        else
          SegmentIndex.segment_created(camera_name, path, metadata)
        end

      _other ->
        SegmentIndex.segment_created(camera_name, path, metadata)
    end
  end

  defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state)
       when is_integer(cached_at_ms) do
    now_ms = System.monotonic_time(:millisecond)

    if now_ms - cached_at_ms <= Map.fetch!(state, :config_cache_ttl_ms) do
      {cache, state}
    else
      refresh_config_context(state, now_ms)
    end
  end

  defp config_context(state),
    do: refresh_config_context(state, System.monotonic_time(:millisecond))

  defp refresh_config_context(state, now_ms) do
    cache =
      Store.get()
      |> build_config_context()
      |> Map.put(:cached_at_ms, now_ms)

    {cache, %{state | config_cache: cache}}
  end

  defp build_config_context(%Config{} = config) do
    %{
      config: config,
      cameras_by_name: Map.new(config.cameras, &{&1.name, &1}),
      volumes_by_id: config |> Config.storage_volumes() |> Map.new(&{&1.id, &1}),
      segment_index_pids_by_name: segment_index_pids_by_name(config)
    }
  end

  defp segment_index_pids_by_name(%Config{} = config) do
    config.cameras
    |> Enum.reduce(%{}, fn %Camera{name: camera_name}, acc ->
      case SegmentIndex.pid(camera_name) do
        {:ok, pid} -> Map.put(acc, camera_name, pid)
        :error -> acc
      end
    end)
  end

  defp option_ms(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp normalize_int(_value, default, _min), do: default
end
