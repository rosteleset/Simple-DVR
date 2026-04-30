defmodule SimpleMediaServer.Web.StreamController do
  @moduledoc false

  alias SimpleMediaServer.Streams
  alias SimpleMediaServer.Web.ControllerHelpers

  @max_body_bytes 1_000_000

  def index(conn) do
    ControllerHelpers.send_json(conn, 200, %{streams: Streams.list()})
  end

  def show(conn, name) do
    case Streams.fetch(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def logs(conn, name) do
    conn = Plug.Conn.fetch_query_params(conn)

    case Streams.logs(name, conn.params["limit"]) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def ffprobe(conn, name) do
    case Streams.ffprobe(name) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def refresh_ffprobe(conn, name) do
    case Streams.refresh_ffprobe(name) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 202, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def ffmpeg_args_recommendation(conn, name) do
    case Streams.ffmpeg_args_recommendation(name) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def bulk(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, job} <- Streams.bulk(body) do
      ControllerHelpers.send_json(conn, 202, job)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def bulk_status(conn, id) do
    case Streams.bulk_job(id) do
      {:ok, job} -> ControllerHelpers.send_json(conn, 200, job)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def create(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, stream} <- Streams.add(body) do
      ControllerHelpers.send_json(conn, 201, stream)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def update(conn, name) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, stream} <- Streams.modify(name, body) do
      ControllerHelpers.send_json(conn, 200, stream)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def delete(conn, name) do
    case Streams.delete(name) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def start(conn, name) do
    case Streams.start(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def stop(conn, name) do
    case Streams.stop(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def restart(conn, name) do
    case Streams.restart(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def enable(conn, name) do
    case Streams.enable(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def disable(conn, name) do
    case Streams.disable(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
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
    ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})
  end

  defp send_error(conn, :already_exists) do
    ControllerHelpers.send_json(conn, 409, %{error: "stream_already_exists"})
  end

  defp send_error(conn, :name_mismatch) do
    ControllerHelpers.send_json(conn, 422, %{error: "stream_name_cannot_be_changed"})
  end

  defp send_error(conn, :invalid_camera_name) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_stream_name"})
  end

  defp send_error(conn, {:invalid_camera, reason}) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_stream", reason: inspect(reason)})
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

  defp send_error(conn, :invalid_bulk_payload) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_bulk_payload"})
  end

  defp send_error(conn, :empty_bulk_selection) do
    ControllerHelpers.send_json(conn, 400, %{error: "empty_bulk_selection"})
  end

  defp send_error(conn, :invalid_bulk_action) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_bulk_action"})
  end

  defp send_error(conn, :bulk_job_not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "bulk_job_not_found"})
  end

  defp send_error(conn, :ffprobe_cache_missing) do
    ControllerHelpers.send_json(conn, 409, %{
      error: "ffprobe_cache_missing",
      message: "Run ffprobe for this stream first"
    })
  end

  defp send_error(conn, :ffprobe_cache_not_ok) do
    ControllerHelpers.send_json(conn, 409, %{
      error: "ffprobe_cache_not_ok",
      message: "Last ffprobe result is not successful"
    })
  end

  defp send_error(conn, :ffprobe_video_parameters_incomplete) do
    ControllerHelpers.send_json(conn, 409, %{
      error: "ffprobe_video_parameters_incomplete",
      message: "Cached ffprobe has incomplete video parameters; video size is 0x0"
    })
  end

  defp send_error(conn, :ffmpeg_args_rule_not_found) do
    ControllerHelpers.send_json(conn, 404, %{
      error: "ffmpeg_args_rule_not_found",
      message: "No ffmpegArgs rule matches this stream codec"
    })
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

  defp send_error(conn, {:bulk_job_start_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "bulk_job_start_failed",
      reason: inspect(reason)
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
      error: "stream_management_failed",
      reason: inspect(reason)
    })
  end
end
