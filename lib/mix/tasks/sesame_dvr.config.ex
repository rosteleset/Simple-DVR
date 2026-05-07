defmodule Mix.Tasks.SesameDvr.Config do
  @moduledoc """
  Migrates Sesame DVR config JSON to the current canonical schema.
  """

  use Mix.Task

  alias SesameDvr.Config.Migrator

  @shortdoc "Migrate Sesame DVR config JSON"

  @usage """
  Usage:
    mix sesame_dvr.config migrate [--path PATH] [--out PATH] [--dry-run] [--check]

  Options:
    --path PATH   Source config path. Defaults to SESAME_DVR_CONFIG or /etc/sesame-dvr/config.json
    --out PATH    Write migrated config to PATH instead of replacing --path
    --dry-run     Print canonical JSON without writing
    --check       Fail if the target config is not already canonical
  """

  @switches [
    help: :boolean,
    path: :string,
    out: :string,
    dry_run: :boolean,
    check: :boolean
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

  defp run_command(opts, ["migrate"]) do
    path = Keyword.get(opts, :path) || SesameDvr.config_path()

    migrate_opts =
      []
      |> maybe_put(:out_path, Keyword.get(opts, :out))
      |> maybe_put(:dry_run, Keyword.get(opts, :dry_run))

    case Migrator.migrate(path, migrate_opts) do
      {:ok, result} ->
        handle_result(result, Keyword.get(opts, :check, false))

      {:error, reason} ->
        Mix.raise("Config migration failed: #{inspect(reason)}")
    end
  end

  defp run_command(_opts, _argv) do
    Mix.raise(@usage)
  end

  defp handle_result(%{canonical_json: json, dry_run: true}, false) do
    Mix.shell().info(json)
  end

  defp handle_result(%{target_path: path, changed: true}, true) do
    Mix.raise("Config needs migration: #{path}")
  end

  defp handle_result(%{target_path: path, changed: false}, true) do
    Mix.shell().info("Config is canonical: #{path}")
  end

  defp handle_result(%{target_path: path, changed: true}, false) do
    Mix.shell().info("Wrote canonical config: #{path}")
  end

  defp handle_result(%{target_path: path, changed: false}, false) do
    Mix.shell().info("Config is already canonical: #{path}")
  end

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)
end
