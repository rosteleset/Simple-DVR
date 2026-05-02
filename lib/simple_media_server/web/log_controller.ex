defmodule SimpleMediaServer.Web.LogController do
  @moduledoc false

  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Onvif.RuntimeProxy
  alias SimpleMediaServer.Web.ControllerHelpers

  @default_limit 300
  @max_limit 1_000

  def index(conn) do
    conn = Plug.Conn.fetch_query_params(conn)
    limit = normalize_limit(conn.params["limit"])
    logs = merged_logs(limit)
    ControllerHelpers.send_json(conn, 200, %{logs: logs})
  end

  defp merged_logs(limit) do
    local_logs = EventLogStore.list(limit)

    remote_logs =
      if RuntimeProxy.enabled?() do
        case RuntimeProxy.list_logs(limit) do
          {:ok, %{"logs" => logs}} when is_list(logs) -> logs
          {:ok, %{logs: logs}} when is_list(logs) -> logs
          _other -> []
        end
      else
        []
      end

    (local_logs ++ remote_logs)
    |> Enum.uniq_by(&log_identity/1)
    |> Enum.sort_by(&log_sort_key/1)
    |> Enum.take(-limit)
  end

  defp normalize_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {number, ""} -> normalize_limit(number)
      _other -> @default_limit
    end
  end

  defp normalize_limit(limit) when is_integer(limit) do
    limit
    |> max(1)
    |> min(@max_limit)
  end

  defp normalize_limit(_limit), do: @default_limit

  defp log_sort_key(entry) do
    {log_value(entry, :timestamp) || "", log_value(entry, :seq) || 0}
  end

  defp log_identity(entry) do
    {
      log_value(entry, :timestamp),
      log_value(entry, :source),
      log_value(entry, :event),
      log_value(entry, :camera),
      log_value(entry, :id),
      log_value(entry, :host),
      log_value(entry, :message)
    }
  end

  defp log_value(entry, key) when is_map(entry) do
    Map.get(entry, key) || Map.get(entry, Atom.to_string(key))
  end

  defp log_value(_entry, _key), do: nil
end
