defmodule SesameDvr.Retention.CatalogWarmup do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.Cleaner
  alias SesameDvr.RuntimeEnv

  @stats_key {__MODULE__, :stats}
  @default_enabled false
  @default_max_concurrency 4
  @default_timeout_ms 0

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enabled? do
    RuntimeEnv.app_env_bool(:retention_catalog_startup_warmup_enabled, @default_enabled)
  end

  def stats do
    :persistent_term.get(@stats_key, default_stats())
  end

  def running? do
    stats()
    |> Map.get(:running, false)
    |> Kernel.==(true)
  end

  @impl true
  def init(_opts) do
    if enabled?() do
      run_warmup()
    else
      put_stats(Map.put(default_stats(), :enabled, false))
    end

    {:ok, %{}}
  end

  defp run_warmup do
    started_wall_ms = System.system_time(:millisecond)
    max_concurrency = max_concurrency()
    timeout_ms = timeout_ms()

    put_stats(%{
      enabled: true,
      running: true,
      startedAtUnixMs: started_wall_ms,
      maxConcurrency: max_concurrency,
      timeoutMs: timeout_ms
    })

    Logger.info("Retention catalog startup warmup started")

    report =
      Cleaner.warm_retention_catalog_cache(Store.get(),
        max_concurrency: max_concurrency,
        timeout_ms: timeout_ms
      )
      |> Map.merge(%{
        enabled: true,
        running: false,
        startedAtUnixMs: started_wall_ms,
        finishedAtUnixMs: System.system_time(:millisecond),
        maxConcurrency: max_concurrency,
        timeoutMs: timeout_ms
      })

    put_stats(report)

    Logger.info(
      "Retention catalog startup warmup finished " <>
        "volumes=#{report.volumes} cameras=#{report.loadedCameras}/#{report.cameras} " <>
        "hours=#{report.hours} failed=#{report.failedCameras} elapsed_ms=#{report.elapsedMs}"
    )

    EventLogStore.append(:info, "Retention catalog startup warmup finished", %{
      source: "retention",
      event: "retention_catalog_startup_warmup_finished",
      volumes: report.volumes,
      cameras: report.cameras,
      loadedCameras: report.loadedCameras,
      failedCameras: report.failedCameras,
      hours: report.hours,
      elapsedMs: report.elapsedMs
    })
  end

  defp max_concurrency do
    RuntimeEnv.app_env_int(
      :retention_catalog_startup_warmup_max_concurrency,
      @default_max_concurrency,
      1
    )
  end

  defp timeout_ms do
    RuntimeEnv.app_env_int(
      :retention_catalog_startup_warmup_timeout_ms,
      @default_timeout_ms,
      0
    )
  end

  defp put_stats(stats) when is_map(stats) do
    :persistent_term.put(@stats_key, stats)
  end

  defp default_stats do
    %{
      enabled: false,
      running: false,
      volumes: 0,
      volumeErrors: 0,
      cameras: 0,
      loadedCameras: 0,
      skippedCameras: 0,
      failedCameras: 0,
      hours: 0,
      elapsedMs: 0
    }
  end
end
