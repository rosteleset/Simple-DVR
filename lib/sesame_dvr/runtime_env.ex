defmodule SesameDvr.RuntimeEnv do
  @moduledoc false

  @app :sesame_dvr

  def env_name(key) when is_atom(key) do
    "SESAME_DVR_" <> (key |> Atom.to_string() |> String.upcase())
  end

  def app_env_int(key, default, min \\ 0) when is_atom(key) do
    key
    |> app_or_system_env(default)
    |> normalize_int(default, min)
  end

  def app_env_number(key, default, min \\ 0) when is_atom(key) do
    key
    |> app_or_system_env(default)
    |> normalize_number(default, min)
  end

  def app_env_bool(key, default) when is_atom(key) do
    key
    |> app_or_system_env(default)
    |> normalize_bool(default)
  end

  def app_or_system_env(key, default) when is_atom(key) do
    case Application.fetch_env(@app, key) do
      {:ok, value} ->
        value

      :error ->
        case System.get_env(env_name(key)) do
          nil -> default
          "" -> default
          value -> value
        end
    end
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> max(int, min)
      _other -> max(default, min)
    end
  end

  defp normalize_int(_value, default, min), do: max(default, min)

  defp normalize_number(value, _default, min) when is_integer(value), do: max(value / 1, min / 1)
  defp normalize_number(value, _default, min) when is_float(value), do: max(value, min / 1)

  defp normalize_number(value, default, min) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, ""} -> max(number, min / 1)
      _other -> max(default / 1, min / 1)
    end
  end

  defp normalize_number(_value, default, min), do: max(default / 1, min / 1)

  defp normalize_bool(value, _default) when is_boolean(value), do: value

  defp normalize_bool(value, default) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      value when value in ["1", "true", "yes", "on"] -> true
      value when value in ["0", "false", "no", "off"] -> false
      _other -> default
    end
  end

  defp normalize_bool(_value, default), do: default
end
