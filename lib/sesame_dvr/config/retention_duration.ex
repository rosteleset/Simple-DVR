defmodule SesameDvr.Config.RetentionDuration do
  @moduledoc false

  @minute_per_day 24 * 60
  @duration_pattern ~r/^([+-]?(?:\d+(?:\.\d+)?|\.\d+))\s*([dDhHmM]?)$/

  def parse(nil), do: {:ok, nil}

  def parse(value) when is_integer(value) or is_float(value) do
    {:ok, normalize_number(value)}
  end

  def parse(value) when is_binary(value) do
    value = String.trim(value)

    if value == "" do
      {:ok, nil}
    else
      parse_string(value)
    end
  end

  def parse(_value), do: {:ok, nil}

  def normalize_value(nil), do: {:ok, nil}

  def normalize_value(value) when is_integer(value) or is_float(value) do
    {:ok, normalize_number(value)}
  end

  def normalize_value(value) when is_binary(value) do
    value = String.trim(value)

    if value == "" do
      {:ok, nil}
    else
      case parse_string(value) do
        {:ok, _days} -> {:ok, value}
        {:error, reason} -> {:error, reason}
      end
    end
  end

  def normalize_value(_value), do: {:ok, nil}

  def to_days(value) do
    case parse(value) do
      {:ok, days} -> days
      {:error, _reason} -> nil
    end
  end

  defp parse_string(value) do
    case Regex.run(@duration_pattern, value) do
      [_, number, unit] ->
        with {parsed, ""} <- Float.parse(number) do
          {:ok, parsed |> to_days(unit) |> normalize_number()}
        else
          _other -> {:error, {:invalid_retention_days, value}}
        end

      _other ->
        {:error, {:invalid_retention_days, value}}
    end
  end

  defp to_days(value, unit) when unit in ["h", "H"], do: value / 24
  defp to_days(value, unit) when unit in ["m", "M"], do: value / @minute_per_day
  defp to_days(value, _unit), do: value

  defp normalize_number(value) when is_float(value) and trunc(value) == value, do: trunc(value)
  defp normalize_number(value), do: value
end
