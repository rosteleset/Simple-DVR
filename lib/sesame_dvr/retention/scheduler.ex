defmodule SesameDvr.Retention.Scheduler do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore
  alias SesameDvr.Retention.Cleaner

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  @impl true
  def init(state) do
    config = Store.get()
    schedule_tick(config.cleanup_interval_minutes)
    {:ok, state}
  end

  @impl true
  def handle_info(:tick, state) do
    started_at = System.monotonic_time()
    {latest_config, config_ms} = timed(&load_latest_config/0)
    now_ms = System.system_time(:millisecond)

    {archive_report, archive_ms} =
      timed(fn -> Cleaner.cleanup_with_report(latest_config, now_ms) end)

    {preview_report, previews_ms} =
      timed(fn ->
        Cleaner.cleanup_previews_with_report(
          Config.previews_root(latest_config),
          latest_config.cameras,
          now_ms
        )
      end)

    log_retention_tick(latest_config, archive_report, preview_report, %{
      total_ms: elapsed_ms(started_at),
      config_ms: config_ms,
      archive_ms: archive_ms,
      previews_ms: previews_ms
    })

    schedule_tick(Store.get().cleanup_interval_minutes)
    {:noreply, state}
  end

  defp load_latest_config do
    case Loader.load() do
      {:ok, config} ->
        config

      {:error, reason} ->
        EventLogStore.append(
          :warning,
          "Retention cleanup config reload failed: #{inspect(reason)}",
          %{
            source: "retention",
            event: "retention_config_reload_failed",
            reason: inspect(reason)
          }
        )

        Store.get()
    end
  end

  defp timed(fun) when is_function(fun, 0) do
    started_at = System.monotonic_time()
    result = fun.()
    {result, elapsed_ms(started_at)}
  end

  defp elapsed_ms(started_at) do
    System.monotonic_time()
    |> Kernel.-(started_at)
    |> System.convert_time_unit(:native, :millisecond)
  end

  defp log_retention_tick(config, archive_report, preview_report, timings) do
    Logger.info(fn ->
      [
        "retention cleanup completed",
        field(:total_ms, timings.total_ms),
        field(:config_ms, timings.config_ms),
        field(:archive_ms, timings.archive_ms),
        field(:previews_ms, timings.previews_ms),
        field(:cleanup_interval_minutes, config.cleanup_interval_minutes),
        report_fields(:archive, archive_report),
        report_fields(:previews, preview_report)
      ]
    end)
  end

  defp report_fields(prefix, report) when is_map(report) do
    [
      field(:"#{prefix}_mode", Map.get(report, :mode)),
      field(:"#{prefix}_cameras", Map.get(report, :cameras)),
      field(:"#{prefix}_skipped_cameras", Map.get(report, :retention_skipped_cameras)),
      field(:"#{prefix}_volume_placements", Map.get(report, :volume_placements)),
      field(:"#{prefix}_online_placements", Map.get(report, :online_placements)),
      field(:"#{prefix}_pending_placements", Map.get(report, :pending_placements)),
      field(:"#{prefix}_deleted_dirs", Map.get(report, :deleted_dirs)),
      field(:"#{prefix}_deleted_files", Map.get(report, :deleted_files)),
      field(:"#{prefix}_deleted_bytes", Map.get(report, :deleted_bytes)),
      field(:"#{prefix}_deleted_hours", Map.get(report, :deleted_hours)),
      field(:"#{prefix}_deleted_segments", Map.get(report, :deleted_segments)),
      field(:"#{prefix}_changed_hours", Map.get(report, :changed_hours)),
      field(:"#{prefix}_budget_exhausted", Map.get(report, :budget_exhausted))
    ]
  end

  defp report_fields(_prefix, _report), do: []

  defp field(key, value), do: [" ", Atom.to_string(key), "=", format_value(value)]

  defp format_value(value) when is_atom(value), do: Atom.to_string(value)
  defp format_value(value) when is_integer(value), do: Integer.to_string(value)
  defp format_value(value) when is_float(value), do: :erlang.float_to_binary(value, decimals: 3)
  defp format_value(value), do: inspect(value)

  defp schedule_tick(interval_minutes) do
    Process.send_after(self(), :tick, interval_minutes * 60 * 1_000)
  end
end
