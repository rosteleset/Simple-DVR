defmodule SesameDvr.Storage.IndexNaming do
  @moduledoc false

  def writer_id_for_volume(%{id: id, root: root}) when is_binary(root) do
    id = writer_id_component(id || "volume")

    root_hash =
      root
      |> Path.expand()
      |> then(&:crypto.hash(:sha256, &1))
      |> Base.encode16(case: :lower)
      |> binary_part(0, 12)

    "#{id}-#{root_hash}"
  end

  def writer_id_for_volume(%{id: id}), do: writer_id_component(id || "volume")

  def filename(default_filename, _prefix, _suffix, nil), do: default_filename
  def filename(default_filename, _prefix, _suffix, ""), do: default_filename

  def filename(default_filename, prefix, suffix, writer_id) do
    case writer_id_component(writer_id) do
      "" -> default_filename
      component -> prefix <> component <> suffix
    end
  end

  def writer_id_component(value) do
    value
    |> to_string()
    |> String.trim()
    |> String.replace(~r/[^A-Za-z0-9_.-]+/, "-")
    |> String.trim("-")
    |> case do
      "" -> "volume"
      component -> String.slice(component, 0, 96)
    end
  end
end
