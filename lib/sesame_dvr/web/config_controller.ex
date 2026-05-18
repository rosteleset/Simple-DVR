defmodule SesameDvr.Web.ConfigController do
  @moduledoc false

  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.EventLogStore
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.ManagementToken

  @max_body_bytes 100_000

  def show(conn) do
    config = Store.get()
    ControllerHelpers.send_json(conn, 200, Writer.global_to_map(config))
  end

  def update(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, config} <- Store.update_global_config(body) do
      EventLogStore.append(:info, "Global config updated", %{
        source: "config",
        event: "config_updated",
        fields: Enum.sort(Map.keys(body))
      })

      ControllerHelpers.send_json(conn, 200, Writer.global_to_map(config))
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def rotate_management_token(conn) do
    token = ManagementToken.generate()

    with {:ok, config} <- Store.update_global_config(%{"managementToken" => token}) do
      sync_management_token_env(token)

      EventLogStore.append(:info, "Management token rotated", %{
        source: "config",
        event: "management_token_rotated"
      })

      ControllerHelpers.send_json(conn, 200, %{
        config: Writer.global_to_map(config),
        managementToken: token
      })
    else
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp sync_management_token_env(token) when is_binary(token) and token != "" do
    path = management_env_file_path()

    with :ok <- File.mkdir_p(Path.dirname(path)),
         {:ok, current} <- read_optional_file(path),
         :ok <- File.write(path, update_env_file(current, "SESAME_DVR_MANAGEMENT_TOKEN", token)),
         :ok <- File.chmod(path, 0o640) do
      :ok
    else
      {:error, reason} ->
        EventLogStore.append(:warn, "Management token env sync failed", %{
          source: "config",
          event: "management_token_env_sync_failed",
          path: path,
          reason: inspect(reason)
        })

        :ok
    end
  end

  defp sync_management_token_env(_token), do: :ok

  defp management_env_file_path do
    System.get_env("SESAME_DVR_ENV_FILE") ||
      Path.join(SesameDvr.state_dir(), "sesame-dvr.env")
  end

  defp read_optional_file(path) do
    case File.read(path) do
      {:ok, data} -> {:ok, data}
      {:error, :enoent} -> {:ok, ""}
      {:error, reason} -> {:error, reason}
    end
  end

  defp update_env_file(data, key, value) do
    prefix = key <> "="

    lines =
      data
      |> String.split("\n", trim: false)
      |> Enum.reject(&(String.trim_leading(&1) |> String.starts_with?(prefix)))
      |> trim_trailing_blank_lines()

    Enum.join(lines ++ [prefix <> env_quote(value)], "\n") <> "\n"
  end

  defp trim_trailing_blank_lines(lines) do
    lines
    |> Enum.reverse()
    |> Enum.drop_while(&(&1 == ""))
    |> Enum.reverse()
  end

  defp env_quote(value) do
    "'" <> String.replace(value, "'", "'\\''") <> "'"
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

  defp send_error(conn, :invalid_json) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
  end

  defp send_error(conn, :invalid_json_object) do
    ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
  end

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, {:unknown_global_config_fields, fields}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "unknown_global_config_fields",
      fields: fields
    })
  end

  defp send_error(conn, :invalid_global_config_value) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_global_config_value"})
  end

  defp send_error(conn, :default_admin_password_forbidden) do
    ControllerHelpers.send_json(conn, 422, %{error: "default_admin_password_forbidden"})
  end

  defp send_error(conn, {:invalid_global_config, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_global_config",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:protected_ingest_producer_unsupported, locations}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "protected_ingest_producer_unsupported",
      locations: locations
    })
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
