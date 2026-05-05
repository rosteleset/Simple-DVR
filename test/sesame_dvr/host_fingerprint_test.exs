defmodule SesameDvr.HostFingerprintTest do
  use ExUnit.Case, async: true

  alias SesameDvr.HostFingerprint

  test "hash_components is deterministic" do
    left = %{"machine_id" => "abc", "mac_addresses" => ["b", "a"]}
    right = %{"mac_addresses" => ["b", "a"], "machine_id" => "abc"}

    assert HostFingerprint.hash_components(left) == HostFingerprint.hash_components(right)
  end

  test "components skip host identifiers that are not world-readable" do
    with_tmp_dir(fn root ->
      machine_id = write_file(root, "machine-id", "machine-a\n", 0o644)
      dmi_product_uuid = write_file(root, "product_uuid", "private-uuid\n", 0o600)
      net_path = write_interface(root, "eth0", "AA:BB:CC:DD:EE:FF\n")

      components =
        HostFingerprint.components(
          machine_id_paths: [machine_id],
          dmi_paths: %{"dmi_product_uuid" => dmi_product_uuid},
          net_path: net_path,
          hostname: "node-a"
        )

      assert components["machine_id"] == "machine-a"
      assert components["hostname"] == "node-a"
      assert components["mac_addresses"] == ["aa:bb:cc:dd:ee:ff"]
      refute Map.has_key?(components, "dmi_product_uuid")
    end)
  end

  test "components include DMI identifiers when they are world-readable" do
    with_tmp_dir(fn root ->
      machine_id = write_file(root, "machine-id", "machine-a\n", 0o644)
      dmi_product_uuid = write_file(root, "product_uuid", "public-uuid\n", 0o644)

      components =
        HostFingerprint.components(
          machine_id_paths: [machine_id],
          dmi_paths: %{"dmi_product_uuid" => dmi_product_uuid},
          net_path: Path.join(root, "missing-net"),
          hostname: "node-a"
        )

      assert components["dmi_product_uuid"] == "public-uuid"
    end)
  end

  test "components use the first world-readable machine id" do
    with_tmp_dir(fn root ->
      private_machine_id = write_file(root, "private-machine-id", "private-machine\n", 0o600)
      public_machine_id = write_file(root, "public-machine-id", "public-machine\n", 0o644)

      components =
        HostFingerprint.components(
          machine_id_paths: [private_machine_id, public_machine_id],
          dmi_paths: %{},
          net_path: Path.join(root, "missing-net"),
          hostname: nil
        )

      assert components["machine_id"] == "public-machine"
    end)
  end

  defp with_tmp_dir(fun) do
    root = Path.join(System.tmp_dir!(), "sms_host_fp_#{System.unique_integer([:positive])}")
    File.mkdir_p!(root)

    try do
      fun.(root)
    after
      File.rm_rf(root)
    end
  end

  defp write_file(root, relative, contents, mode) do
    path = Path.join(root, relative)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, contents)
    File.chmod!(path, mode)
    path
  end

  defp write_interface(root, interface, address) do
    net_path = Path.join(root, "net")
    interface_path = Path.join(net_path, interface)
    File.mkdir_p!(Path.join(interface_path, "device"))
    write_file(interface_path, "address", address, 0o644)
    net_path
  end
end
