defmodule SesameDvr.FallbackJournal do
  @moduledoc false

  alias SesameDvr.EventLogStore

  @default_throttle_ms 60_000

  def record(event, message, meta \\ %{}, opts \\ []) when is_binary(message) do
    event_name = event_name(event)

    meta =
      meta
      |> normalize_meta()
      |> Map.put(:event, event_name)
      |> Map.put_new(:source, "fallback")
      |> drop_nil_values()

    EventLogStore.append_throttled(
      :warning,
      message,
      meta,
      Keyword.get(opts, :key, {__MODULE__, event_name}),
      Keyword.get(opts, :throttle_ms, @default_throttle_ms)
    )
  end

  defp event_name(event) when is_atom(event), do: Atom.to_string(event)
  defp event_name(event) when is_binary(event), do: event
  defp event_name(event), do: inspect(event)

  defp normalize_meta(meta) when is_map(meta), do: meta
  defp normalize_meta(_meta), do: %{}

  defp drop_nil_values(meta) do
    meta
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
