defmodule SesameDvr.Storage.LegacyGlobalCatalogMigration do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.RawFileIO

  def legacy_path(%Volume{} = volume), do: GlobalCatalog.path(volume)

  def legacy_present?(%Volume{} = volume),
    do: RawFileIO.regular?(legacy_path(volume), source: :legacy_global_catalog_present)

  def migrate_volume(%Volume{} = volume, _opts \\ []) do
    legacy_path = legacy_path(volume)

    if RawFileIO.regular?(legacy_path, source: :legacy_global_catalog_migrate_present) do
      {:error, :legacy_global_catalog_camera_index_migration_disabled}
    else
      :ok
    end
  end
end
