defmodule SesameDvr.Web.FailoverController do
  @moduledoc false

  alias SesameDvr.Failover
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.ControllerHelpers

  @max_body_bytes 1_000_000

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
    with :ok <- Failover.Auth.authorize(conn),
         {:ok, _camera} <- fetch_camera(camera_name),
         {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(empty_body_to_json(body)),
         {:ok, state} <- Failover.EventStore.repair_ack(camera_name, decoded) do
      ControllerHelpers.send_json(conn, 202, %{
        streamName: camera_name,
        status: "accepted",
        acknowledgedRanges: Map.get(state, "acknowledgedRanges", [])
      })
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})

      {:error, %Jason.DecodeError{}} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

      {:error, :too_large} ->
        ControllerHelpers.send_json(conn, 413, %{error: "request_too_large"})

      {:error, reason} ->
        ControllerHelpers.send_json(conn, 500, %{error: inspect(reason)})
    end
  end

  defp fetch_camera(camera_name) do
    case Store.fetch_camera(camera_name) do
      {:ok, camera} -> {:ok, camera}
      :error -> {:error, :not_found}
    end
  end

  defp read_body(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_body_bytes) do
      {:ok, chunk, conn} ->
        body = acc <> chunk

        if byte_size(body) <= @max_body_bytes do
          {:ok, body, conn}
        else
          {:error, :too_large}
        end

      {:more, chunk, conn} ->
        next_acc = acc <> chunk

        if byte_size(next_acc) > @max_body_bytes do
          {:error, :too_large}
        else
          read_body(conn, next_acc)
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp empty_body_to_json(""), do: "{}"
  defp empty_body_to_json(body), do: body
end
