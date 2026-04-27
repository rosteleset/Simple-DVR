defmodule SimpleMediaServer.Web.ConfigController do
  @moduledoc false

  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Web.ControllerHelpers

  @max_body_bytes 100_000

  def show(conn) do
    config = Store.get()
    ControllerHelpers.send_json(conn, 200, %{authBackendUrl: config.auth_backend_url})
  end

  def update(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, auth_backend_url} <- auth_backend_url(body),
         {:ok, config} <- Store.set_auth_backend_url(auth_backend_url) do
      EventLogStore.append(:info, "Global config updated: authBackendUrl", %{
        source: "config",
        event: "config_updated",
        field: "authBackendUrl",
        set: is_binary(config.auth_backend_url) and config.auth_backend_url != ""
      })

      ControllerHelpers.send_json(conn, 200, %{authBackendUrl: config.auth_backend_url})
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp auth_backend_url(%{"authBackendUrl" => value}) when is_binary(value) or is_nil(value) do
    {:ok, value}
  end

  defp auth_backend_url(%{"authBackendUrl" => _value}), do: {:error, :invalid_auth_backend_url}
  defp auth_backend_url(_body), do: {:ok, nil}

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

  defp send_error(conn, :invalid_json) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
  end

  defp send_error(conn, :invalid_json_object) do
    ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
  end

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, :invalid_auth_backend_url) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_auth_backend_url"})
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
    ControllerHelpers.send_json(conn, 500, %{
      error: "config_update_failed",
      reason: inspect(reason)
    })
  end
end
