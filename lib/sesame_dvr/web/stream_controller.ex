defmodule SesameDvr.Web.StreamController do
  @moduledoc false

  alias SesameDvr.Streams
  alias SesameDvr.Web.ControllerHelpers

  @max_body_bytes 1_000_000
  @max_static_image_bytes 15_000_000
  @max_static_video_bytes 250_000_000

  def index(conn) do
    conn = Plug.Conn.fetch_query_params(conn)

    ControllerHelpers.send_json(conn, 200, %{streams: Streams.list(list_opts(conn.params))})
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

  def rebuild_catalog(conn, name) do
    with {:ok, params, conn} <- read_optional_json_object(conn),
         opts <- stream_catalog_rebuild_opts(params) do
      case Streams.rebuild_catalog(name, opts) do
        {:ok, result} -> ControllerHelpers.send_json(conn, 202, result)
        {:error, reason} -> send_error(conn, reason)
      end
    else
      {:error, _reason, conn} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
    end
  end

  def rebuild_timelapse_manifest(conn, name) do
    case Streams.rebuild_timelapse_manifest(name) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def upload_static_image(conn, name) do
    conn = Plug.Conn.fetch_query_params(conn)

    with {:ok, asset_name} <- static_asset_name(conn.params["asset"], name),
         {:ok, body, conn} <- read_body(conn, "", @max_static_image_bytes),
         {:ok, result} <- Streams.store_static_image(asset_name, body) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def upload_static_video(conn, name) do
    conn = Plug.Conn.fetch_query_params(conn)

    with {:ok, asset_name} <- static_asset_name(conn.params["asset"], name),
         {:ok, body, conn} <- read_body(conn, "", @max_static_video_bytes),
         {:ok, result} <- Streams.store_static_video(asset_name, body) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def bulk(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, job} <-
           Streams.bulk(body, base_url: base_url(conn), request_source: bulk_request_source(conn)) do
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
         {:ok, stream} <- Streams.add(body, base_url: base_url(conn)) do
      ControllerHelpers.send_json(conn, 201, stream)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def update(conn, name) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, stream} <- Streams.modify(name, body, base_url: base_url(conn)) do
      ControllerHelpers.send_json(conn, 200, stream)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def delete(conn, name) do
    conn = Plug.Conn.fetch_query_params(conn)
    purge_archive? = truthy_param?(conn.params["purge"] || conn.params["purgeArchive"])

    case Streams.delete(name, purge_archive: purge_archive?) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def start(conn, name) do
    case Streams.start(name, base_url: base_url(conn)) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def stop(conn, name) do
    case Streams.stop(name, base_url: base_url(conn)) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def restart(conn, name) do
    case Streams.restart(name, base_url: base_url(conn)) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def rotate_push_token(conn, name) do
    case Streams.rotate_push_token(name, base_url: base_url(conn)) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def rotate_source_fallback_push_token(conn, name, index) do
    case Streams.rotate_source_fallback_push_token(name, index, base_url: base_url(conn)) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def enable(conn, name) do
    case Streams.enable(name, base_url: base_url(conn)) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def disable(conn, name) do
    case Streams.disable(name, base_url: base_url(conn)) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, stream)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp read_json_object(conn) do
    with {:ok, body, conn} <- read_body(conn, "", @max_body_bytes),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp read_optional_json_object(conn) do
    with {:ok, body, conn} <- read_body(conn, "", @max_body_bytes) do
      case String.trim(body) do
        "" ->
          {:ok, %{}, conn}

        _body ->
          case Jason.decode(body) do
            {:ok, decoded} when is_map(decoded) -> {:ok, decoded, conn}
            _other -> {:error, :invalid_json, conn}
          end
      end
    end
  end

  defp stream_catalog_rebuild_opts(params) when is_map(params) do
    opts =
      case stream_catalog_rebuild_concurrency(params) do
        concurrency when is_integer(concurrency) and concurrency > 0 ->
          [catalog_camera_concurrency: concurrency]

        _other ->
          []
      end

    case stream_catalog_rebuild_mode(params) do
      mode when is_binary(mode) -> Keyword.put(opts, :catalog_rebuild_mode, mode)
      _other -> opts
    end
  end

  defp stream_catalog_rebuild_opts(_params), do: []

  defp stream_catalog_rebuild_concurrency(params) do
    parse_int(params["catalogConcurrency"]) ||
      parse_int(params["concurrency"]) ||
      parse_int(params["schedulers"])
  end

  defp stream_catalog_rebuild_mode(params) do
    value =
      params["catalogRebuildMode"] ||
        params["catalog_rebuild_mode"] ||
        params["rebuildMode"] ||
        params["mode"] ||
        stream_catalog_rebuild_mode_from_files_flag(params)

    normalize_stream_catalog_rebuild_mode(value)
  end

  defp stream_catalog_rebuild_mode_from_files_flag(params) do
    if parse_bool(params["rebuildFromFiles"]) || parse_bool(params["rebuild_from_files"]) do
      "files"
    else
      nil
    end
  end

  defp normalize_stream_catalog_rebuild_mode(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.downcase()
    |> case do
      "files" -> "files"
      "from-files" -> "files"
      "segments" -> "files"
      "hour-indexes" -> "hour-indexes"
      "hour_indexes" -> "hour-indexes"
      "hour-index" -> "hour-indexes"
      "hour_index" -> "hour-indexes"
      "indexes" -> "hour-indexes"
      "camera-index-from-hour-indexes" -> "hour-indexes"
      "camera_index_from_hour_indexes" -> "hour-indexes"
      "preview-daily-index" -> "preview-daily-index"
      "preview_daily_index" -> "preview-daily-index"
      "preview-from-daily-index" -> "preview-daily-index"
      "preview_from_daily_index" -> "preview-daily-index"
      "pidx-daily-index" -> "preview-daily-index"
      "pidx_daily_index" -> "preview-daily-index"
      _other -> nil
    end
  end

  defp normalize_stream_catalog_rebuild_mode(_value), do: nil

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> parsed
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp parse_bool(value) when is_boolean(value), do: value

  defp parse_bool(value) when is_binary(value) do
    case String.downcase(String.trim(value)) do
      "1" -> true
      "true" -> true
      "yes" -> true
      "on" -> true
      "0" -> false
      "false" -> false
      "no" -> false
      "off" -> false
      _other -> nil
    end
  end

  defp parse_bool(_value), do: nil

  defp read_body(conn, acc, max_bytes) do
    case Plug.Conn.read_body(conn, length: min(max_bytes, 1_000_000), read_length: 1_000_000) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > max_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > max_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc, max_bytes)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp truthy_param?(value) when value in [true, "true", "1", "yes", "on"], do: true
  defp truthy_param?(_value), do: false

  defp static_asset_name(asset, _stream_name) when is_binary(asset) do
    asset = String.trim(asset)

    if SesameDvr.Config.valid_stream_name?(asset) do
      {:ok, asset}
    else
      {:error, :invalid_camera_name}
    end
  end

  defp static_asset_name(_asset, stream_name), do: {:ok, stream_name}

  defp base_url(conn) do
    scheme = forwarded_header(conn, "x-forwarded-proto") || Atom.to_string(conn.scheme)
    host = forwarded_header(conn, "x-forwarded-host") || host_with_port(conn)
    scheme <> "://" <> host
  end

  defp bulk_request_source(conn) do
    %{
      remoteIp: remote_ip_string(conn.remote_ip),
      forwardedFor: forwarded_header(conn, "x-forwarded-for"),
      forwardedHost: forwarded_header(conn, "x-forwarded-host"),
      userAgent: request_header(conn, "user-agent"),
      origin: request_header(conn, "origin"),
      referer: request_header(conn, "referer")
    }
    |> Enum.reject(fn {_key, value} -> is_nil(value) or value == "" end)
    |> Map.new()
  end

  defp remote_ip_string(ip) when is_tuple(ip) do
    ip
    |> :inet.ntoa()
    |> to_string()
  rescue
    _error -> nil
  end

  defp remote_ip_string(_ip), do: nil

  defp request_header(conn, name) do
    conn
    |> Plug.Conn.get_req_header(name)
    |> List.first()
    |> normalize_header_value()
  end

  defp host_with_port(conn) do
    default_port? =
      (conn.scheme == :http and conn.port == 80) or (conn.scheme == :https and conn.port == 443)

    if default_port?, do: conn.host, else: "#{conn.host}:#{conn.port}"
  end

  defp forwarded_header(conn, name) do
    conn
    |> Plug.Conn.get_req_header(name)
    |> List.first()
    |> case do
      value when is_binary(value) ->
        value
        |> String.split(",", parts: 2)
        |> List.first()
        |> String.trim()
        |> case do
          "" -> nil
          header -> header
        end

      _other ->
        nil
    end
  end

  defp normalize_header_value(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      header -> String.slice(header, 0, 256)
    end
  end

  defp normalize_header_value(_value), do: nil

  defp send_error(conn, :not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})
  end

  defp send_error(conn, :already_exists) do
    ControllerHelpers.send_json(conn, 409, %{error: "stream_already_exists"})
  end

  defp send_error(conn, :name_mismatch) do
    ControllerHelpers.send_json(conn, 422, %{error: "stream_name_cannot_be_changed"})
  end

  defp send_error(conn, {:failover_identity_change_requires_confirmation, change}) do
    ControllerHelpers.send_json(conn, 409, %{
      error: "failover_identity_change_requires_confirmation",
      message:
        "Changing failover peer identity can make old backup intervals impossible to repair automatically.",
      confirmationField: "confirmFailoverIdentityChange",
      purgeField: "purgeOldFailoverArchive",
      change: change
    })
  end

  defp send_error(conn, :edge_agent_offline) do
    ControllerHelpers.send_json(conn, 503, %{error: "edge_agent_offline"})
  end

  defp send_error(conn, :not_push_stream) do
    ControllerHelpers.send_json(conn, 422, %{error: "not_push_stream"})
  end

  defp send_error(conn, :push_token_rotation_not_supported) do
    ControllerHelpers.send_json(conn, 422, %{error: "push_token_rotation_not_supported"})
  end

  defp send_error(conn, :source_fallback_not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "source_fallback_not_found"})
  end

  defp send_error(conn, :invalid_source_fallback_index) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_source_fallback_index"})
  end

  defp send_error(conn, :invalid_camera_name) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_stream_name"})
  end

  defp send_error(conn, {:invalid_camera, reason}) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_stream", reason: inspect(reason)})
  end

  defp send_error(conn, {:retention_days_exceeds_license_limit, retention_days, limit}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "retention_days_exceeds_license_limit",
      message: "retentionDays exceeds license limit",
      retentionDays: retention_days,
      limit: limit
    })
  end

  defp send_error(conn, {:feature_disabled, feature}) do
    ControllerHelpers.send_json(conn, 403, %{
      error: "license_feature_disabled",
      feature: feature
    })
  end

  defp send_error(conn, {:archive_purge_failed, report}) do
    ControllerHelpers.send_json(conn, 500, %{error: "archive_purge_failed", purge: report})
  end

  defp send_error(conn, :invalid_json) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
  end

  defp send_error(conn, :invalid_json_object) do
    ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
  end

  defp send_error(conn, :timelapse_disabled) do
    ControllerHelpers.send_json(conn, 422, %{error: "timelapse_disabled"})
  end

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, :empty_static_image) do
    ControllerHelpers.send_json(conn, 400, %{error: "empty_static_image"})
  end

  defp send_error(conn, :invalid_static_image) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_static_image"})
  end

  defp send_error(conn, {:static_image_write_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "static_image_write_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, :empty_static_video) do
    ControllerHelpers.send_json(conn, 400, %{error: "empty_static_video"})
  end

  defp send_error(conn, :invalid_static_video) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_static_video"})
  end

  defp send_error(conn, {:static_video_write_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "static_video_write_failed",
      reason: inspect(reason)
    })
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

  defp send_error(conn, {:bulk_job_start_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "bulk_job_start_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end

  defp send_error(conn, {:protected_ingest_producer_unsupported, locations}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "protected_ingest_producer_unsupported",
      locations: locations
    })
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

  defp list_opts(params) do
    case parse_int(params["cache_ttl_ms"]) || parse_int(params["cacheTtlMs"]) do
      ttl_ms when is_integer(ttl_ms) -> [cache_ttl_ms: ttl_ms]
      _other -> []
    end
  end
end
