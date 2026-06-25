defmodule SesameDvr.Retention.StartupCleanup do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Retention.TombstoneCleanup
  alias SesameDvr.Retention.TmpCleanup
  alias SesameDvr.Storage.RawFileIO

  @default_delay_ms 120_000
  @default_tmp_cleanup_delay_ms 30_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)

    config = Store.get()
    marker_path = marker_path(config, opts)
    unclean? = RawFileIO.exists?(marker_path, source: :retention_startup_cleanup_marker_exists)
    write_marker(marker_path)

    state = %{
      marker_path: marker_path,
      cleanup_started: false,
      cleanup_report: nil,
      tmp_cleanup_started: false,
      tmp_cleanup_report: nil
    }

    if tmp_startup_cleanup_enabled?() do
      Process.send_after(self(), :cleanup_tmp_after_startup, tmp_startup_cleanup_delay_ms(opts))
    end

    if unclean? and startup_cleanup_enabled?() do
      Process.send_after(self(), :cleanup_after_unclean_restart, startup_cleanup_delay_ms(opts))
    end

    {:ok, state}
  end

  @impl true
  def terminate(reason, %{marker_path: marker_path}) when reason in [:normal, :shutdown] do
    _ = RawFileIO.rm(marker_path)
    :ok
  end

  def terminate({:shutdown, _detail}, %{marker_path: marker_path}) do
    _ = RawFileIO.rm(marker_path)
    :ok
  end

  def terminate(_reason, _state), do: :ok

  @impl true
  def handle_call(:stats, _from, state) do
    {:reply,
     %{
       cleanupStarted: state.cleanup_started,
       cleanupReport: state.cleanup_report,
       tmpCleanupStarted: state.tmp_cleanup_started,
       tmpCleanupReport: state.tmp_cleanup_report
     }, state}
  end

  @impl true
  def handle_info(:cleanup_tmp_after_startup, state) do
    Logger.info("tmp startup cleanup started")

    config = Store.get()
    startup_report = TmpCleanup.cleanup_startup_tmp(config)
    export_report = TmpCleanup.enqueue_export_tmp_deletes(config)

    native_tmp_report =
      if native_tmp_startup_cleanup_enabled?() do
        TmpCleanup.enqueue_native_tmp_deletes(config)
      else
        %{nativeTmpStartupCleanupEnabled: false}
      end

    legacy_index_report =
      if legacy_camera_index_startup_cleanup_enabled?() do
        TmpCleanup.enqueue_legacy_camera_index_shard_deletes(config)
      else
        %{legacyCameraIndexStartupCleanupEnabled: false}
      end

    report =
      startup_report
      |> Map.merge(export_report)
      |> Map.merge(native_tmp_report)
      |> Map.merge(legacy_index_report)

    {:noreply, %{state | tmp_cleanup_started: true, tmp_cleanup_report: report}}
  end

  @impl true
  def handle_info(:cleanup_after_unclean_restart, state) do
    Logger.info("retention startup cleanup started after unclean restart")

    report =
      Store.get()
      |> TombstoneCleanup.enqueue_stale_deletes()

    Logger.info(
      "retention startup cleanup queued stale deletes hour_tombstone_files=#{report.hourTombstoneFiles} camera_tombstone_files=#{report.cameraTombstoneFiles} queued_files=#{report.queuedFiles} queued_dirs=#{report.queuedDirs}"
    )

    {:noreply, %{state | cleanup_started: true, cleanup_report: report}}
  end

  defp marker_path(%Config{} = config, opts) do
    Keyword.get_lazy(opts, :marker_path, fn ->
      Path.join([config.dvr_root, ".sesame-dvr", "runtime.marker"])
    end)
  end

  defp write_marker(path) do
    path
    |> Path.dirname()
    |> RawFileIO.mkdir_p()

    RawFileIO.write(path, Integer.to_string(System.system_time(:second)))
  end

  defp startup_cleanup_enabled? do
    env = System.get_env("SESAME_DVR_RETENTION_STARTUP_CLEANUP_ENABLED")

    case env do
      value when value in ["1", "true", "TRUE", "yes", "YES"] ->
        true

      value when value in ["0", "false", "FALSE", "no", "NO"] ->
        false

      _other ->
        Application.get_env(:sesame_dvr, :retention_startup_cleanup_enabled, false) == true
    end
  end

  defp startup_cleanup_delay_ms(opts) do
    opts
    |> Keyword.get(
      :delay_ms,
      Application.get_env(:sesame_dvr, :retention_startup_cleanup_delay_ms, @default_delay_ms)
    )
    |> normalize_ms(@default_delay_ms)
  end

  defp tmp_startup_cleanup_enabled? do
    env = System.get_env("SESAME_DVR_TMP_STARTUP_CLEANUP_ENABLED")

    case env do
      value when value in ["1", "true", "TRUE", "yes", "YES"] ->
        true

      value when value in ["0", "false", "FALSE", "no", "NO"] ->
        false

      _other ->
        Application.get_env(:sesame_dvr, :tmp_startup_cleanup_enabled, true) == true
    end
  end

  defp tmp_startup_cleanup_delay_ms(opts) do
    opts
    |> Keyword.get(
      :tmp_cleanup_delay_ms,
      env_or_app_ms(
        "SESAME_DVR_TMP_STARTUP_CLEANUP_DELAY_MS",
        :tmp_startup_cleanup_delay_ms,
        @default_tmp_cleanup_delay_ms
      )
    )
    |> normalize_ms(@default_tmp_cleanup_delay_ms)
  end

  defp native_tmp_startup_cleanup_enabled? do
    env_or_app_bool(
      "SESAME_DVR_NATIVE_TMP_STARTUP_CLEANUP_ENABLED",
      :native_tmp_startup_cleanup_enabled,
      false
    )
  end

  defp legacy_camera_index_startup_cleanup_enabled? do
    env_or_app_bool(
      "SESAME_DVR_LEGACY_CAMERA_INDEX_STARTUP_CLEANUP_ENABLED",
      :legacy_camera_index_startup_cleanup_enabled,
      true
    )
  end

  defp env_or_app_bool(env_name, app_key, default) do
    case System.get_env(env_name) do
      value when value in ["1", "true", "TRUE", "yes", "YES"] ->
        true

      value when value in ["0", "false", "FALSE", "no", "NO"] ->
        false

      _other ->
        Application.get_env(:sesame_dvr, app_key, default) == true
    end
  end

  defp env_or_app_ms(env_name, app_key, default) do
    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, app_key, default)
      value -> value
    end
  end

  defp normalize_ms(value, _default) when is_integer(value) and value >= 0, do: value

  defp normalize_ms(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed >= 0 -> parsed
      _other -> default
    end
  end

  defp normalize_ms(_value, default), do: default
end
