defmodule SesameDvr.Config.Migrator do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Loader
  alias SesameDvr.Config.Writer

  def migrate(path \\ SesameDvr.config_path(), opts \\ []) do
    path = Path.expand(path)
    target_path = opts |> Keyword.get(:out_path, path) |> Path.expand()
    dry_run? = Keyword.get(opts, :dry_run, false)

    with {:ok, config} <- Loader.load(path) do
      canonical_map = Writer.to_map(config)
      canonical_json = Jason.encode!(canonical_map, pretty: true) <> "\n"
      changed? = target_changed?(target_path, canonical_map)

      write_result =
        cond do
          dry_run? -> :ok
          changed? -> Writer.write(config, target_path)
          true -> :ok
        end

      with :ok <- write_result do
        {:ok,
         %{
           source_path: path,
           target_path: target_path,
           changed: changed?,
           dry_run: dry_run?,
           config: config,
           canonical_json: canonical_json
         }}
      end
    end
  end

  def canonical_json(%Config{} = config) do
    Jason.encode!(Writer.to_map(config), pretty: true) <> "\n"
  end

  defp target_changed?(path, canonical_map) do
    case File.read(path) do
      {:ok, raw} ->
        case Jason.decode(raw) do
          {:ok, decoded} -> decoded != canonical_map
          {:error, _reason} -> true
        end

      {:error, :enoent} ->
        true

      {:error, _reason} ->
        true
    end
  end
end
