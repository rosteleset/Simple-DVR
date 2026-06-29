defmodule SesameDvr.Camera.RuntimeState do
  @moduledoc false

  use Agent

  alias SesameDvr.Config.Camera

  @type override :: :started | :stopped
  @override_table __MODULE__.Overrides
  @status_table __MODULE__.Status
  @running_ffmpeg_nif_table __MODULE__.RunningFfmpegNif
  @autostart_env "SESAME_DVR_CAMERA_RUNTIME_AUTOSTART"

  def start_link(_opts) do
    Agent.start_link(
      fn ->
        ensure_override_table()
        ensure_status_table()
        ensure_running_ffmpeg_nif_table()
        %{}
      end,
      name: __MODULE__
    )
  end

  def get(camera_name) when is_binary(camera_name) do
    case override_table() do
      nil ->
        nil

      table ->
        case :ets.lookup(table, camera_name) do
          [{^camera_name, override}] -> override
          [] -> nil
        end
    end
  end

  def overrides(camera_names) when is_list(camera_names) do
    case override_table() do
      nil ->
        %{}

      table ->
        Enum.reduce(camera_names, %{}, fn camera_name, acc ->
          case :ets.lookup(table, camera_name) do
            [{^camera_name, override}] -> Map.put(acc, camera_name, override)
            [] -> acc
          end
        end)
    end
  end

  def set(camera_name, override)
      when is_binary(camera_name) and override in [:started, :stopped] do
    with table when not is_nil(table) <- override_table() do
      :ets.insert(table, {camera_name, override})
      :ok
    end
  end

  def clear(camera_name) when is_binary(camera_name) do
    with table when not is_nil(table) <- override_table() do
      :ets.delete(table, camera_name)
      :ok
    end
  end

  def runtime_enabled?(camera_name, config_enabled)
      when is_binary(camera_name) and is_boolean(config_enabled) do
    case get(camera_name) do
      :started -> true
      :stopped -> false
      _other -> config_enabled and camera_runtime_autostart?()
    end
  end

  def put_status(camera_name, status) when is_binary(camera_name) and is_map(status) do
    case status_table() do
      nil ->
        :ok

      table ->
        status = compact_status(status)
        :ets.insert(table, {camera_name, status})
        sync_running_ffmpeg_nif_status(camera_name, status)
        :ok
    end
  end

  def clear_status(camera_name) when is_binary(camera_name) do
    case status_table() do
      nil ->
        :ok

      table ->
        :ets.delete(table, camera_name)
        clear_running_ffmpeg_nif_status(camera_name)
    end
  end

  def running_ffmpeg_nif_count do
    case running_ffmpeg_nif_table() do
      nil ->
        0

      table ->
        case :ets.info(table, :size) do
          size when is_integer(size) and size >= 0 -> size
          _other -> 0
        end
    end
  end

  def status(camera_name) when is_binary(camera_name) do
    case status_table() do
      nil ->
        nil

      table ->
        case :ets.lookup(table, camera_name) do
          [{^camera_name, status}] -> live_status(status)
          [] -> nil
        end
    end
  end

  def statuses(camera_names) when is_list(camera_names) do
    case status_table() do
      nil ->
        Map.new(camera_names, &{&1, nil})

      table ->
        Map.new(camera_names, fn camera_name ->
          status =
            case :ets.lookup(table, camera_name) do
              [{^camera_name, status}] -> live_status(status)
              [] -> nil
            end

          {camera_name, status}
        end)
    end
  end

  def runtime_statuses(cameras) when is_list(cameras) do
    names = Enum.map(cameras, & &1.name)
    statuses = statuses(names)
    overrides = overrides(names)

    Map.new(cameras, fn %Camera{name: name} = camera ->
      {name, runtime_status(camera, statuses, overrides)}
    end)
  end

  def runtime_status(%Camera{} = camera) do
    runtime_status(camera, %{camera.name => status(camera.name)}, %{
      camera.name => get(camera.name)
    })
  end

  def runtime_status(%Camera{} = camera, statuses, overrides)
      when is_map(statuses) and is_map(overrides) do
    runner_status = Map.get(statuses, camera.name) || default_status()
    override = Map.get(overrides, camera.name)
    running = Map.get(runner_status, :running) == true
    runtime_desired = runtime_enabled_from_override(override, camera.enabled)
    started_at_unix = if running, do: Map.get(runner_status, :ffmpeg_started_at_unix)

    runner_status
    |> Map.merge(%{
      running: running,
      stopping:
        Map.get(runner_status, :stopping) == true or (running and runtime_desired == false),
      restarting: Map.get(runner_status, :restarting) == true,
      supervisor_running: not is_nil(Map.get(statuses, camera.name)),
      runtime_desired: runtime_desired,
      runtime_override: override && Atom.to_string(override),
      ffmpeg_started_at_unix: started_at_unix,
      ffmpeg_uptime_seconds: ffmpeg_uptime_seconds(running, started_at_unix)
    })
    |> Map.delete(:runner_pid)
  end

  defp runtime_enabled_from_override(:started, _config_enabled), do: true
  defp runtime_enabled_from_override(:stopped, _config_enabled), do: false

  defp runtime_enabled_from_override(_override, config_enabled),
    do: config_enabled == true and camera_runtime_autostart?()

  defp camera_runtime_autostart? do
    case System.get_env(@autostart_env) do
      nil ->
        app_runtime_autostart?()

      value ->
        not falsey?(value)
    end
  end

  defp app_runtime_autostart? do
    case Application.get_env(:sesame_dvr, :camera_runtime_autostart, true) do
      value when value in [false, 0, "0", "false", "FALSE", "no", "NO", "off", "OFF"] -> false
      _other -> true
    end
  end

  defp falsey?(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> case do
      value when value in ["0", "false", "no", "off"] -> true
      _other -> false
    end
  end

  defp falsey?(_value), do: false

  defp ffmpeg_uptime_seconds(true, started_at_unix) when is_integer(started_at_unix) do
    max(System.system_time(:second) - started_at_unix, 0)
  end

  defp ffmpeg_uptime_seconds(_running, _started_at_unix), do: nil

  defp default_status do
    %{
      enabled: false,
      running: false,
      stopping: false,
      restarting: false,
      restart_failures: 0,
      os_pid: nil,
      ffmpeg_started_at_unix: nil,
      ffmpeg_uptime_seconds: nil,
      last_args: [],
      ingest_producer: nil,
      producer_status: nil,
      native_thread_id: nil,
      native_thread_name: nil,
      ingest_stats: %{},
      last_producer_failure_reason: nil,
      last_producer_failure_at_unix: nil
    }
  end

  defp compact_status(status) do
    status
    |> Map.take([
      :enabled,
      :running,
      :stopping,
      :restarting,
      :restart_failures,
      :os_pid,
      :ffmpeg_started_at_unix,
      :last_args,
      :ingest_producer,
      :producer_status,
      :native_thread_id,
      :native_thread_name,
      :ingest_stats,
      :last_producer_failure_reason,
      :last_producer_failure_at_unix,
      :runner_pid
    ])
    |> Map.put_new(:runner_pid, self())
  end

  defp live_status(%{runner_pid: pid} = status) when is_pid(pid) do
    if Process.alive?(pid), do: status, else: nil
  end

  defp live_status(status), do: status

  defp ensure_status_table do
    case :ets.whereis(@status_table) do
      :undefined ->
        :ets.new(@status_table, [
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

        :ok

      _table ->
        :ok
    end
  end

  defp ensure_running_ffmpeg_nif_table do
    case :ets.whereis(@running_ffmpeg_nif_table) do
      :undefined ->
        :ets.new(@running_ffmpeg_nif_table, [
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

        rebuild_running_ffmpeg_nif_table()
        :ok

      _table ->
        :ok
    end
  end

  defp ensure_override_table do
    case :ets.whereis(@override_table) do
      :undefined ->
        :ets.new(@override_table, [
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

        :ok

      _table ->
        :ok
    end
  end

  defp override_table do
    case :ets.whereis(@override_table) do
      :undefined -> nil
      table -> table
    end
  end

  defp status_table do
    case :ets.whereis(@status_table) do
      :undefined -> nil
      table -> table
    end
  end

  defp running_ffmpeg_nif_table do
    ensure_running_ffmpeg_nif_table()

    case :ets.whereis(@running_ffmpeg_nif_table) do
      :undefined -> nil
      table -> table
    end
  end

  defp sync_running_ffmpeg_nif_status(camera_name, status) do
    if running_ffmpeg_nif_status?(status) do
      put_running_ffmpeg_nif_status(camera_name)
    else
      clear_running_ffmpeg_nif_status(camera_name)
    end
  end

  defp running_ffmpeg_nif_status?(status) when is_map(status) do
    Map.get(status, :running) == true and Map.get(status, :ingest_producer) == "ffmpeg_nif"
  end

  defp running_ffmpeg_nif_status?(_status), do: false

  defp put_running_ffmpeg_nif_status(camera_name) do
    case running_ffmpeg_nif_table() do
      nil -> :ok
      table -> :ets.insert(table, {camera_name, true})
    end
  end

  defp clear_running_ffmpeg_nif_status(camera_name) do
    case running_ffmpeg_nif_table() do
      nil -> :ok
      table -> :ets.delete(table, camera_name)
    end
  end

  defp rebuild_running_ffmpeg_nif_table do
    with status_table when not is_nil(status_table) <- status_table(),
         running_table when not is_nil(running_table) <- running_ffmpeg_nif_table() do
      :ets.delete_all_objects(running_table)

      status_table
      |> :ets.tab2list()
      |> Enum.each(fn {camera_name, status} ->
        sync_running_ffmpeg_nif_status(camera_name, status)
      end)
    end

    :ok
  end
end
