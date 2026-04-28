defmodule SimpleMediaServer.CanonicalJSON do
  @moduledoc false

  def encode!(value) do
    value
    |> encode_value()
    |> IO.iodata_to_binary()
  end

  defp encode_value(%{} = map) do
    entries =
      map
      |> Enum.map(fn {key, value} -> {to_string(key), value} end)
      |> Enum.sort_by(fn {key, _value} -> key end)
      |> Enum.map(fn {key, value} ->
        [Jason.encode_to_iodata!(key), ?:, encode_value(value)]
      end)

    [?{, join(entries, ?,), ?}]
  end

  defp encode_value(list) when is_list(list) do
    [?[, join(Enum.map(list, &encode_value/1), ?,), ?]]
  end

  defp encode_value(value)
       when is_binary(value) or is_number(value) or is_boolean(value) or is_nil(value) do
    Jason.encode_to_iodata!(value)
  end

  defp join([], _separator), do: []
  defp join([entry], _separator), do: entry

  defp join([entry | rest], separator) do
    [entry | Enum.map(rest, &[separator, &1])]
  end
end
