defmodule Mix.Tasks.SesameDvr.Storage do
  @moduledoc """
  Audits and rebuilds Sesame DVR storage catalogs.
  """

  use Mix.Task

  alias SesameDvr.Config.Loader
  alias SesameDvr.Storage.Migration

  @shortdoc "Audit and rebuild Sesame DVR storage catalogs"

  @usage """
  Usage:
    mix sesame_dvr.storage audit [options]
    mix sesame_dvr.storage rebuild-hour-indexes [options]
    mix sesame_dvr.storage rebuild-catalog [options]
    mix sesame_dvr.storage smoke [options]
    mix sesame_dvr.storage reverse-merge-report [options]
    mix sesame_dvr.storage reverse-merge [options]

  Options:
    --path PATH         Config path. Defaults to SESAME_DVR_CONFIG or /etc/sesame-dvr/config.json
    --target-volume ID  Target volume id for reverse-merge commands
    --include-legacy   Also audit implicit legacy SingleVolume storage
    --allow-active-writes  Allow reverse-merge while writers are active
    --dry-run          Do not write catalogs/indexes
    --json             Print full JSON report
  """

  @switches [
    help: :boolean,
    path: :string,
    target_volume: :string,
    include_legacy: :boolean,
    allow_active_writes: :boolean,
    dry_run: :boolean,
    json: :boolean
  ]

  @aliases [h: :help, p: :path]

  @impl true
  def run(args) do
    Mix.Task.run("app.config")

    {opts, argv, invalid} = OptionParser.parse(args, strict: @switches, aliases: @aliases)
    if invalid != [], do: Mix.raise("Invalid option(s): #{inspect(invalid)}")

    if Keyword.get(opts, :help, false) do
      Mix.shell().info(@usage)
    else
      run_command(opts, argv)
    end
  end

  defp run_command(opts, [command]) do
    command = command_atom(command)
    path = Keyword.get(opts, :path) || SesameDvr.config_path()

    with {:ok, config} <- Loader.load(path),
         {:ok, report} <- Migration.run(config, command, migration_opts(opts)) do
      print_report(report, Keyword.get(opts, :json, false))
    else
      {:error, reason} -> Mix.raise("Storage migration failed: #{inspect(reason)}")
    end
  end

  defp run_command(_opts, _argv), do: Mix.raise(@usage)

  defp command_atom("audit"), do: :audit
  defp command_atom("rebuild-catalog"), do: :rebuild_catalog
  defp command_atom("rebuild-hour-indexes"), do: :rebuild_hour_indexes
  defp command_atom("smoke"), do: :smoke
  defp command_atom("reverse-merge-report"), do: :reverse_merge_report
  defp command_atom("reverse-merge"), do: :reverse_merge
  defp command_atom(other), do: Mix.raise("Unknown storage command: #{other}\n\n#{@usage}")

  defp migration_opts(opts) do
    [
      dry_run: Keyword.get(opts, :dry_run, false),
      include_implicit_legacy?: Keyword.get(opts, :include_legacy, false),
      target_volume_id: Keyword.get(opts, :target_volume),
      allow_active_writes: Keyword.get(opts, :allow_active_writes, false)
    ]
  end

  defp print_report(report, true) do
    Mix.shell().info(Jason.encode!(stringify(report), pretty: true))
  end

  defp print_report(report, false) do
    Mix.shell().info(
      "storage #{report.command}: status=#{report.status} dry_run=#{report.dryRun} " <>
        compact_summary(report)
    )

    Enum.each(report.volumes, fn volume ->
      Mix.shell().info("  #{volume_detail(report.command, volume)}")
    end)
  end

  defp volume_detail(command, volume) when command in [:reverse_merge_report, :reverse_merge] do
    [
      volume.id,
      volume.status,
      "segments=#{Map.get(volume, :segmentCount, 0)}",
      volume[:reason]
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  defp volume_detail(_command, volume) do
    [
      volume.id,
      volume.status,
      "hours=#{volume.hours}",
      "segments=#{volume.segments}",
      volume[:reason]
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  defp compact_summary(%{command: command} = report)
       when command in [:reverse_merge_report, :reverse_merge] do
    "target=#{report.targetVolumeId} volumes=#{report.summary.volumes} " <>
      "audited=#{report.summary.audited} skipped=#{report.summary.skipped} " <>
      "segments=#{report.summary.segments} duplicate_groups=#{report.summary.duplicateGroups} " <>
      "identical_duplicates=#{report.summary.identicalDuplicates} conflicts=#{report.summary.conflicts} " <>
      "copied=#{Map.get(report.summary, :copied, 0)} kept=#{Map.get(report.summary, :kept, 0)} " <>
      "copy_errors=#{Map.get(report.summary, :copyErrors, 0)}"
  end

  defp compact_summary(%{command: :smoke} = report) do
    "volumes=#{report.summary.volumes} online=#{report.summary.onlineVolumes} " <>
      "writable=#{report.summary.writableVolumes} audited=#{report.summary.auditedVolumes} " <>
      "cameras=#{report.summary.cameras} with_archive=#{report.summary.camerasWithArchive} " <>
      "without_archive=#{report.summary.camerasWithoutArchive} " <>
      "gaps=#{report.summary.camerasWithGaps} stale_catalog=#{report.summary.staleCatalogCameras} " <>
      "missing_latest=#{report.summary.missingLatestFiles} " <>
      "production_ready=#{get_in(report, [:productionReadiness, :ready])} " <>
      "segments=#{report.summary.segments}"
  end

  defp compact_summary(report) do
    "volumes=#{report.summary.total} audited=#{report.summary.audited} " <>
      "skipped=#{report.summary.skipped} errors=#{report.summary.errors} " <>
      "hours=#{report.summary.hours} segments=#{report.summary.segments} " <>
      "retention_pending=#{Map.get(report.summary, :retentionPending, 0)}"
  end

  defp stringify(term) when is_map(term) do
    Map.new(term, fn {key, value} -> {to_string(key), stringify(value)} end)
  end

  defp stringify(term) when is_list(term), do: Enum.map(term, &stringify/1)
  defp stringify(term), do: term
end
