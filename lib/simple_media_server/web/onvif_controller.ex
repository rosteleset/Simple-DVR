defmodule SimpleMediaServer.Web.OnvifController do
  @moduledoc false

  alias SimpleMediaServer.Onvif
  alias SimpleMediaServer.Web.ControllerHelpers

  @max_body_bytes 100_000

  def index(conn) do
    conn = Plug.Conn.fetch_query_params(conn)
    ControllerHelpers.send_json(conn, 200, Onvif.list_devices(conn.params))
  end

  def scan(conn) do
    case Onvif.scan_from_config() do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def create(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, device} <- Onvif.add_device(body) do
      ControllerHelpers.send_json(conn, 201, device)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def update(conn, id) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, device} <- Onvif.modify_device(id, body) do
      ControllerHelpers.send_json(conn, 200, device)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def delete(conn, id) do
    case Onvif.delete_device(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def check(conn, id) do
    case Onvif.check_device(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp read_json_object(conn) do
    with {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp read_body(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_body_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp send_error(conn, :not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "onvif_device_not_found"})
  end

  defp send_error(conn, :already_exists) do
    ControllerHelpers.send_json(conn, 409, %{error: "onvif_device_already_exists"})
  end

  defp send_error(conn, {:invalid_onvif_device, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_onvif_device",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, :invalid_json) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
  end

  defp send_error(conn, :invalid_json_object) do
    ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
  end

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end

  defp send_error(conn, {:persist_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "config_persist_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{error: "onvif_failed", reason: inspect(reason)})
  end
end
