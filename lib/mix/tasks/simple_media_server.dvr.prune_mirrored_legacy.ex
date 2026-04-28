defmodule Mix.Tasks.SimpleMediaServer.Dvr.PruneMirroredLegacy do
  @moduledoc """
  Deletes legacy ffmpeg `.m4s` archive segments that already have EMS-lite `.fmp4` mirrors.
  """

  use Mix.Task

  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.DVR.EmsLiteLegacyPrune
  alias SimpleMediaServer.DVR.Timestamps

  @shortdoc "Prune mirrored legacy DVR .m4s files"

  @usage """
  Usage:
    mix simple_media_server.dvr.prune_mirrored_legacy [--camera NAME ...] [--from ISO] [--to ISO] [--limit N] [--min-age SECONDS] [--write]

  Options:
    --camera NAME       Limit pruning to a camera; can be repeated
    --from ISO          Include legacy segments at or after this time
    --to ISO            Include legacy segments at or before this time
    --limit N           Stop after N planned or deleted segments
    --min-age SECONDS   Only prune mirrored legacy segments older than this age; default: 3600
    --write             Actually delete .m4s files; without it the task is a dry-run

  The task is intentionally dry-run by default and only deletes legacy .m4s files
  when the matching EMS-lite .fmp4 file already exists.
  """

  @switches [
    camera: :keep,
    from: :string,
    to: :string,
    limit: :integer,
    min_age: :integer,
    write: :boolean,
    help: :boolean
  ]

  @aliases [h: :help]

  @impl true
  def run(args) do
    Mix.Task.run("app.config")

    {opts, _argv, invalid} = OptionParser.parse(args, strict: @switches, aliases: @aliases)
    if invalid != [], do: Mix.raise("Invalid option(s): #{inspect(invalid)}")

    if Keyword.get(opts, :help, false) do
      Mix.shell().info(@usage)
    else
      run_prune(opts)
    end
  end

  defp run_prune(opts) do
    config = Loader.load!()

    summary =
      EmsLiteLegacyPrune.run(config,
        cameras: Keyword.get_values(opts, :camera),
        dry_run: not Keyword.get(opts, :write, false),
        from_unix: parse_time_opt(opts, :from),
        to_unix: parse_time_opt(opts, :to),
        limit: Keyword.get(opts, :limit),
        min_age_seconds: Keyword.get(opts, :min_age, 3_600)
      )

    Mix.shell().info(Jason.encode!(summary, pretty: true))
  end

  defp parse_time_opt(opts, key) do
    case Keyword.get(opts, key) do
      nil ->
        nil

      value ->
        case Timestamps.parse_request_time(value) do
          {:ok, unix} -> unix
          {:error, reason} -> Mix.raise("Invalid --#{key}: #{inspect(reason)}")
        end
    end
  end
end
