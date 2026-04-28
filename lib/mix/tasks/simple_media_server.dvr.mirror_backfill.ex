defmodule Mix.Tasks.SimpleMediaServer.Dvr.MirrorBackfill do
  @moduledoc """
  Mirrors legacy ffmpeg `.m4s` archive segments into EMS-lite-compatible `.fmp4` files.
  """

  use Mix.Task

  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.DVR.EmsLiteBackfill
  alias SimpleMediaServer.DVR.Timestamps

  @shortdoc "Backfill EMS-lite fmp4 mirror files from the legacy DVR archive"

  @usage """
  Usage:
    mix simple_media_server.dvr.mirror_backfill [--camera NAME ...] [--from ISO] [--to ISO] [--limit N] [--write]

  Options:
    --camera NAME   Limit backfill to a camera; can be repeated
    --from ISO      Include legacy segments at or after this time
    --to ISO        Include legacy segments at or before this time
    --limit N       Stop after N planned or written segments
    --write         Actually write .fmp4 files; without it the task is a dry-run

  The task is intentionally dry-run by default.
  """

  @switches [
    camera: :keep,
    from: :string,
    to: :string,
    limit: :integer,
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
      run_backfill(opts)
    end
  end

  defp run_backfill(opts) do
    config = Loader.load!()

    summary =
      EmsLiteBackfill.run(config,
        cameras: Keyword.get_values(opts, :camera),
        dry_run: not Keyword.get(opts, :write, false),
        from_unix: parse_time_opt(opts, :from),
        to_unix: parse_time_opt(opts, :to),
        limit: Keyword.get(opts, :limit)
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
