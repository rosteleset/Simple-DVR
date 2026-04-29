defmodule SimpleMediaServer.Web.SystemController do
  @moduledoc false

  alias SimpleMediaServer.BeamProfiler
  alias SimpleMediaServer.SystemMetrics
  alias SimpleMediaServer.Web.ControllerHelpers

  import Plug.Conn

  def show(conn) do
    ControllerHelpers.send_json(conn, 200, SystemMetrics.snapshot())
  end

  def beam_profile(conn) do
    conn = fetch_query_params(conn)

    ControllerHelpers.send_json(conn, 200, %{
      beamProfile:
        BeamProfiler.profile(
          duration_ms: parse_int(conn.query_params["duration_ms"]),
          limit: parse_int(conn.query_params["limit"])
        )
    })
  end

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil
end
