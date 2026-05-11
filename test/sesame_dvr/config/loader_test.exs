defmodule SesameDvr.Config.StorageLoaderTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Loader

  test "defaults missing storage to the legacy dvr root volume" do
    root = tmp_dir()

    assert {:ok, config} =
             Loader.from_map(%{
               "dvrRoot" => root,
               "cameras" => []
             })

    assert config.storage.mode == "single_volume"
    assert [%{id: "default", root: ^root, writable: true}] = config.storage.volumes
    assert config.storage.write_policy.volume_id == "default"
  end

  test "loads safe explicit storage volumes" do
    root = tmp_dir()

    assert {:ok, config} =
             Loader.from_map(%{
               "dvrRoot" => Path.join(root, "dvr"),
               "storage" => %{
                 "mode" => "multi_volume",
                 "volumes" => [
                   %{"id" => "dvr-a", "root" => Path.join(root, "a")},
                   %{"id" => "dvr-b", "root" => Path.join(root, "b")}
                 ],
                 "writePolicy" => %{"type" => "round_robin", "volumeId" => "dvr-a"}
               },
               "cameras" => []
             })

    assert Enum.map(config.storage.volumes, & &1.id) == ["dvr-a", "dvr-b"]
    assert config.storage.write_policy.type == "round_robin"
    assert config.storage.write_policy.scope == "camera"
  end

  test "rejects unsafe storage roots by default" do
    assert {:error, :unsafe_storage_volume_root} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [
                   %{"id" => "root", "root" => "/"}
                 ]
               }
             })

    assert {:error, :unsafe_storage_volume_root} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [
                   %{"id" => "var", "root" => "/var"}
                 ]
               }
             })
  end

  test "rejects overlapping storage roots by default" do
    root = tmp_dir()

    assert {:error, :overlapping_storage_volume_roots} =
             Loader.from_map(%{
               "storage" => %{
                 "volumes" => [
                   %{"id" => "parent", "root" => Path.join(root, "archive")},
                   %{"id" => "child", "root" => Path.join([root, "archive", "nested"])}
                 ]
               }
             })
  end

  test "allows unsafe storage roots only with explicit dev flag" do
    assert {:ok, config} =
             Loader.from_map(%{
               "storage" => %{
                 "allowUnsafeRoots" => true,
                 "volumes" => [
                   %{"id" => "var", "root" => "/var"}
                 ]
               }
             })

    assert [%{id: "var", root: "/var"}] = config.storage.volumes
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_config_loader_#{System.unique_integer([:positive])}")
  end
end
