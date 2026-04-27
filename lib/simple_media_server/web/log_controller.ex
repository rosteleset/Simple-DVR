defmodule SimpleMediaServer.Web.LogController do
  @moduledoc false

  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Web.ControllerHelpers

  def index(conn) do
    conn = Plug.Conn.fetch_query_params(conn)
    ControllerHelpers.send_json(conn, 200, %{logs: EventLogStore.list(conn.params["limit"])})
  end
end
