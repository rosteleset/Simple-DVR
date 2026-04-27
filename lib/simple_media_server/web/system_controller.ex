defmodule SimpleMediaServer.Web.SystemController do
  @moduledoc false

  alias SimpleMediaServer.SystemMetrics
  alias SimpleMediaServer.Web.ControllerHelpers

  def show(conn) do
    ControllerHelpers.send_json(conn, 200, SystemMetrics.snapshot())
  end
end
