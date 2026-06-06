defmodule SesameDvr.FallbackJournal do
  @moduledoc false

  alias SesameDvr.EventLogStore

  @default_throttle_ms 60_000

  def process_snapshot(pid) when is_pid(pid) do
    info =
      process_info(pid, [
        :registered_name,
        :message_queue_len,
        :current_function,
        :status,
        :memory,
        :reductions,
        :initial_call
      ])

    %{
      pid: inspect(pid),
      alive: Process.alive?(pid),
      registeredName: format_registered_name(info_value(info, :registered_name)),
      messageQueueLen: info_value(info, :message_queue_len),
      currentFunction: format_term(info_value(info, :current_function)),
      status: format_term(info_value(info, :status)),
      memoryBytes: info_value(info, :memory),
      reductions: info_value(info, :reductions),
      initialCall: format_term(info_value(info, :initial_call))
    }
    |> drop_nil_values()
  end

  def process_snapshot(_pid), do: %{alive: false}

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

  defp process_info(pid, keys) do
    case Process.info(pid, keys) do
      info when is_list(info) -> Map.new(info)
      _other -> %{}
    end
  rescue
    _error -> %{}
  catch
    :exit, _reason -> %{}
  end

  defp info_value(info, key) when is_map(info), do: Map.get(info, key)
  defp info_value(_info, _key), do: nil

  defp format_registered_name([]), do: nil
  defp format_registered_name(nil), do: nil
  defp format_registered_name(name) when is_atom(name), do: Atom.to_string(name)
  defp format_registered_name(name), do: inspect(name)

  defp format_term(nil), do: nil
  defp format_term(term), do: inspect(term)

  defp normalize_meta(meta) when is_map(meta), do: meta
  defp normalize_meta(_meta), do: %{}

  defp drop_nil_values(meta) do
    meta
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end
end
