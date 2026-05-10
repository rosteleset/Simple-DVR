defmodule SesameDvr.Storage.Migration do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Storage.CatalogAudit

  @commands [:audit, :rebuild_catalog, :rebuild_hour_indexes]

  def run(config, command, opts \\ [])

  def run(%Config{} = config, command, opts) when command in @commands do
    write? = write?(command, opts)
    include_legacy? = Keyword.get(opts, :include_implicit_legacy?, false)

    report =
      opts
      |> Keyword.put(:write, write?)
      |> Keyword.put(:include_implicit_legacy?, include_legacy?)
      |> then(&CatalogAudit.audit(config, &1))

    {:ok,
     report
     |> Map.put(:command, command)
     |> Map.put(:dryRun, not write?)
     |> Map.put(:includeImplicitLegacy, include_legacy?)}
  end

  def run(%Config{}, command, _opts), do: {:error, {:unknown_command, command}}

  defp write?(:audit, _opts), do: false
  defp write?(_command, opts), do: not Keyword.get(opts, :dry_run, false)
end
