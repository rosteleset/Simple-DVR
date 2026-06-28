defmodule SesameDvr.Web.AdminAuthController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.ManagementAuth

  @max_body_bytes 10_000

  def session(conn) do
    if ManagementAuth.remote_allowed_request?(conn) do
      conn = maybe_issue_session_cookie(conn)

      ControllerHelpers.send_json(conn, 200, session_payload(conn))
    else
      ControllerHelpers.send_json(conn, 403, %{error: "management_api_local_only"})
    end
  end

  def login(conn) do
    remote_allowed? = ManagementAuth.remote_allowed_request?(conn)

    default_password_login_allowed? =
      not AdminPassword.password_change_required?() or
        ManagementAuth.default_password_login_allowed?(conn)

    password_hash = AdminPassword.password_hash()

    with true <- remote_allowed?,
         true <- default_password_login_allowed?,
         {:ok, %{"password" => password}, conn} <- read_json_object(conn),
         true <- AdminPassword.verify_password(password, password_hash) do
      conn
      |> put_admin_session_cookie(password_hash)
      |> ControllerHelpers.send_json(200, %{
        authenticated: true,
        passwordConfigured: true,
        passwordChangeRequired: AdminPassword.password_change_required?(),
        passwordChangeCurrentPasswordRequired: password_change_current_password_required?(conn)
      })
    else
      false ->
        cond do
          not remote_allowed? ->
            ControllerHelpers.send_json(conn, 403, %{error: "management_api_local_only"})

          not default_password_login_allowed? ->
            ControllerHelpers.send_json(conn, 401, %{
              error: "management_token_required_for_default_admin_password"
            })

          true ->
            ControllerHelpers.send_json(conn, 401, %{error: "admin_password_invalid"})
        end

      {:ok, _body, conn} ->
        ControllerHelpers.send_json(conn, 401, %{error: "admin_password_invalid"})

      {:error, reason, conn} ->
        send_error(conn, reason)
    end
  end

  def logout(conn) do
    if ManagementAuth.remote_allowed_request?(conn) do
      conn
      |> delete_resp_cookie(AdminPassword.cookie_name(), path: "/")
      |> ControllerHelpers.send_json(200, %{
        authenticated: false,
        passwordConfigured: AdminPassword.password_configured?(),
        passwordChangeRequired: AdminPassword.password_change_required?(),
        passwordChangeCurrentPasswordRequired: true
      })
    else
      ControllerHelpers.send_json(conn, 403, %{error: "management_api_local_only"})
    end
  end

  defp session_payload(conn) do
    %{
      authenticated: session_authenticated?(conn),
      passwordConfigured: AdminPassword.password_configured?(),
      passwordChangeRequired: AdminPassword.password_change_required?(),
      passwordChangeCurrentPasswordRequired: password_change_current_password_required?(conn)
    }
  end

  defp password_change_current_password_required?(conn) do
    not AdminPassword.password_change_required?() or
      not ManagementAuth.explicit_token_authorized?(conn)
  end

  defp session_authenticated?(conn) do
    if AdminPassword.password_change_required?() do
      ManagementAuth.admin_session_or_token_authorized?(conn)
    else
      ManagementAuth.authorized?(conn)
    end
  end

  defp maybe_issue_session_cookie(conn) do
    if ManagementAuth.explicit_token_authorized?(conn) do
      put_admin_session_cookie(conn, AdminPassword.password_hash())
    else
      conn
    end
  end

  defp put_admin_session_cookie(conn, password_hash) do
    put_resp_cookie(
      conn,
      AdminPassword.cookie_name(),
      AdminPassword.issue_session_token(password_hash),
      http_only: true,
      max_age: AdminPassword.cookie_max_age(),
      same_site: "Lax",
      path: "/"
    )
  end

  defp read_json_object(conn) do
    with {:ok, body, conn} <- read_body_chunks(conn, ""),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp read_body_chunks(conn, acc) do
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
          read_body_chunks(conn, next_acc)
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

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end
end
