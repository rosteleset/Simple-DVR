defmodule SesameDvr.HostFingerprint do
  @moduledoc false

  import Bitwise, only: [&&&: 2]

  alias SesameDvr.CanonicalJSON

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

  def components(opts \\ []) do
    machine_id_paths = Keyword.get(opts, :machine_id_paths, @machine_id_paths)
    dmi_paths = Keyword.get(opts, :dmi_paths, @dmi_paths)
    net_path = Keyword.get(opts, :net_path, "/sys/class/net")
    hostname = Keyword.get_lazy(opts, :hostname, &hostname/0)

    %{}
    |> put_if_present("machine_id", read_first(machine_id_paths))
    |> put_if_present("hostname", hostname)
    |> Map.merge(read_dmi(dmi_paths))
    |> put_list_if_present("mac_addresses", mac_addresses(net_path))
  end

  def hash_components(%{} = components) do
    data =
      CanonicalJSON.encode!(%{
        "schema" => "sesame-dvr-host-fingerprint-v1",
        "components" => components
      })

    :crypto.hash(:sha256, data)
    |> Base.encode16(case: :lower)
  end

  defp read_dmi(dmi_paths) do
    dmi_paths
    |> Enum.reduce(%{}, fn {key, path}, acc ->
      put_if_present(acc, key, read_value(path))
    end)
  end

  defp read_first(paths) do
    Enum.find_value(paths, &read_value/1)
  end

  defp read_value(path) do
    with true <- world_readable_regular_file?(path),
         {:ok, value} <- File.read(path) do
      normalize_value(value)
    else
      _reason -> nil
    end
  end

  defp world_readable_regular_file?(path) do
    case File.stat(path) do
      {:ok, %{type: :regular, mode: mode}} -> (mode &&& 0o004) != 0
      {:ok, %{type: :symlink, mode: mode}} -> (mode &&& 0o004) != 0
      {:ok, _stat} -> false
      {:error, _reason} -> false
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

  defp mac_addresses(net_path) do
    net_path
    |> Path.join("*/address")
    |> Path.wildcard()
    |> Enum.flat_map(fn path ->
      interface = path |> Path.dirname() |> Path.basename()

      if stable_interface?(net_path, interface) do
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

  defp stable_interface?(net_path, interface) do
    virtual_prefix? =
      Enum.any?(["lo", "docker", "veth", "br-", "virbr", "tun", "tap"], fn prefix ->
        String.starts_with?(interface, prefix)
      end)

    not virtual_prefix? and File.exists?(Path.join([net_path, interface, "device"]))
  end

  defp put_if_present(map, _key, nil), do: map
  defp put_if_present(map, _key, ""), do: map
  defp put_if_present(map, key, value), do: Map.put(map, key, value)

  defp put_list_if_present(map, _key, []), do: map
  defp put_list_if_present(map, key, values), do: Map.put(map, key, values)
end
