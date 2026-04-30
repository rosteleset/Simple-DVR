defmodule SimpleMediaServer.Web.FFmpegArgsRulesController do
  @moduledoc false

  alias SimpleMediaServer.Camera.FFmpegArgsRules
  alias SimpleMediaServer.Web.ControllerHelpers

  @max_body_bytes 1_000_000

  def show(conn) do
    case FFmpegArgsRules.read() do
      {:ok, payload} -> ControllerHelpers.send_json(conn, 200, payload)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def update(conn) do
    with {:ok, body, conn} <- read_json(conn),
         {:ok, payload} <- FFmpegArgsRules.update(body) do
      ControllerHelpers.send_json(conn, 200, payload)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp read_json(conn) do
    with {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(body) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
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

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, :invalid_ffmpeg_args_rules) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_ffmpeg_args_rules"})
  end

  defp send_error(conn, {:invalid_ffmpeg_args_rule, index, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_ffmpeg_args_rule",
      index: index,
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:invalid_rules_json, reason}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "invalid_ffmpeg_args_rules",
      reason: reason
    })
  end

  defp send_error(conn, {:rules_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "ffmpeg_args_rules_read_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:rules_persist_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "ffmpeg_args_rules_persist_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end

  defp send_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "ffmpeg_args_rules_failed",
      reason: inspect(reason)
    })
  end
end
