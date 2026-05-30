defmodule SesameDvr.Web.FailoverController do
  @moduledoc false

  alias SesameDvr.Failover
  alias SesameDvr.Web.ControllerHelpers

  def health(conn, camera_name) do
    with :ok <- Failover.Auth.authorize(conn),
         {:ok, health} <- Failover.Health.snapshot(camera_name) do
      ControllerHelpers.send_json(conn, 200, health)
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})
    end
  end

  def repair_ack(conn, camera_name) do
    with :ok <- Failover.Auth.authorize(conn) do
      ControllerHelpers.send_json(conn, 202, %{
        streamName: camera_name,
        status: "accepted",
        note: "repair_ack_persistence_pending"
      })
    else
      :error -> ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})
    end
  end
end
