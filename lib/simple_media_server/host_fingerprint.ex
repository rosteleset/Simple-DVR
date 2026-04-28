defmodule SimpleMediaServer.HostFingerprint do
  @moduledoc false

  alias SimpleMediaServer.CanonicalJSON

  @machine_id_paths ["/etc/machine-id", "/var/lib/dbus/machine-id"]
  @dmi_paths %{
    "dmi_product_uuid" => "/sys/class/dmi/id/product_uuid",
    "dmi_board_serial" => "/sys/class/dmi/id/board_serial",
    "dmi_product_serial" => "/sys/class/dmi/id/product_serial"
  }

  @invalid_values MapSet.new([
                    "",
                    "0",
                    "none",
                    "unknown",
                    "not specified",
                    "system serial number",
                    "to be filled by o.e.m.",
                    "to be filled by oem",
                    "default string"
                  ])

  def snapshot do
    components = components()

    %{
      "fingerprint" => hash_components(components),
      "components" => components
    }
  end

  def fingerprint do
    snapshot()["fingerprint"]
  end

  def components do
    %{}
    |> put_if_present("machine_id", read_first(@machine_id_paths))
    |> put_if_present("hostname", hostname())
    |> Map.merge(read_dmi())
    |> put_list_if_present("mac_addresses", mac_addresses())
  end

  def hash_components(%{} = components) do
    data =
      CanonicalJSON.encode!(%{
        "schema" => "simple-dvr-host-fingerprint-v1",
        "components" => components
      })

    :crypto.hash(:sha256, data)
    |> Base.encode16(case: :lower)
  end

  defp read_dmi do
    @dmi_paths
    |> Enum.reduce(%{}, fn {key, path}, acc ->
      put_if_present(acc, key, read_value(path))
    end)
  end

  defp read_first(paths) do
    Enum.find_value(paths, &read_value/1)
  end

  defp read_value(path) do
    case File.read(path) do
      {:ok, value} -> normalize_value(value)
      {:error, _reason} -> nil
    end
  end

  defp normalize_value(value) do
    value = value |> String.trim() |> String.replace(~r/\s+/, " ")

    if MapSet.member?(@invalid_values, String.downcase(value)) do
      nil
    else
      value
    end
  end

  defp hostname do
    case :inet.gethostname() do
      {:ok, hostname} -> hostname |> to_string() |> String.trim() |> String.downcase()
      {:error, _reason} -> nil
    end
  end

  defp mac_addresses do
    "/sys/class/net/*/address"
    |> Path.wildcard()
    |> Enum.flat_map(fn path ->
      interface = path |> Path.dirname() |> Path.basename()

      if stable_interface?(interface) do
        case read_value(path) do
          nil -> []
          "00:00:00:00:00:00" -> []
          address -> [String.downcase(address)]
        end
      else
        []
      end
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp stable_interface?(interface) do
    virtual_prefix? =
      Enum.any?(["lo", "docker", "veth", "br-", "virbr", "tun", "tap"], fn prefix ->
        String.starts_with?(interface, prefix)
      end)

    not virtual_prefix? and File.exists?(Path.join(["/sys/class/net", interface, "device"]))
  end

  defp put_if_present(map, _key, nil), do: map
  defp put_if_present(map, _key, ""), do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  defp put_list_if_present(map, _key, []), do: map
  defp put_list_if_present(map, key, values), do: Map.put(map, key, values)
end
