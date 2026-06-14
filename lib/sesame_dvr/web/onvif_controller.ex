defmodule SesameDvr.Web.OnvifController do
  @moduledoc false

  alias SesameDvr.Onvif
  alias SesameDvr.Web.ControllerHelpers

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

  def scan_stream(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         name when is_binary(name) <- Map.get(body, "name"),
         {:ok, result} <- Onvif.scan_stream_from_config(name, persist?: scan_persist?(body)) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_stream_name)
    end
  end

  defp scan_persist?(body) do
    truthy?(Map.get(body, "confirm")) or not truthy?(Map.get(body, "dryRun"))
  end

  defp truthy?(value), do: value in [true, "true", 1, "1", "yes", "on"]

  def check_capabilities(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         ids when is_list(ids) <- Map.get(body, "ids"),
         {:ok, result} <- Onvif.check_capabilities(ids) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_ids)
    end
  end

  def event_collectors(conn) do
    case Onvif.list_event_collectors() do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
      result -> ControllerHelpers.send_json(conn, 200, result)
    end
  end

  def bulk_event_collectors(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         action when is_binary(action) <- Map.get(body, "action"),
         ids when is_list(ids) <- Map.get(body, "ids"),
         {:ok, result} <- Onvif.bulk_event_collectors(action, ids) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_bulk_request)
    end
  end

  def rebuild_motion_ranges(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         {:ok, result} <- do_rebuild_motion_ranges(body) do
      status = if truthy?(Map.get(body, "async")), do: 202, else: 200
      ControllerHelpers.send_json(conn, status, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def motion_ranges_rebuild_status(conn) do
    ControllerHelpers.send_json(conn, 200, %{
      motionRangeRebuildJob: Onvif.motion_event_ranges_rebuild_status()
    })
  end

  def cancel_motion_ranges_rebuild(conn) do
    case Onvif.cancel_motion_event_ranges_rebuild() do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, %{motionRangeRebuildJob: result})
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp do_rebuild_motion_ranges(body) do
    opts = motion_range_rebuild_opts(body)

    if truthy?(Map.get(body, "async")) do
      with {:ok, job} <- Onvif.start_motion_event_ranges_rebuild(opts) do
        {:ok, %{motionRangeRebuildJob: job}}
      end
    else
      Onvif.rebuild_motion_event_ranges(opts)
    end
  end

  defp motion_range_rebuild_opts(body) when is_map(body) do
    []
    |> maybe_put_opt(:camera, Map.get(body, "camera"))
    |> maybe_put_opt(:cameras, Map.get(body, "cameras"))
    |> maybe_put_opt(:batch_events, Map.get(body, "batchEvents") || Map.get(body, "batch_events"))
    |> maybe_put_opt(:max_devices, Map.get(body, "maxDevices") || Map.get(body, "max_devices"))
    |> maybe_put_opt(:max_events, Map.get(body, "maxEvents") || Map.get(body, "max_events"))
    |> maybe_put_opt(:max_ranges, Map.get(body, "maxRanges") || Map.get(body, "max_ranges"))
  end

  defp maybe_put_opt(opts, _key, nil), do: opts
  defp maybe_put_opt(opts, _key, false), do: opts
  defp maybe_put_opt(opts, key, value), do: Keyword.put(opts, key, value)

  def bulk_devices(conn) do
    with {:ok, body, conn} <- read_json_object(conn),
         action when is_binary(action) <- Map.get(body, "action"),
         ids when is_list(ids) <- Map.get(body, "ids"),
         {:ok, result} <- Onvif.bulk_devices(action, ids) do
      ControllerHelpers.send_json(conn, 200, result)
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
      _other -> send_error(conn, :invalid_bulk_request)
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

  def events(conn, id) do
    conn = Plug.Conn.fetch_query_params(conn)

    case Onvif.list_events(id, conn.params) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def event_status(conn, id) do
    case Onvif.events_status(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def clear_events(conn, id) do
    case Onvif.clear_events(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def subscribe_events(conn, id) do
    case Onvif.subscribe_events(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def unsubscribe_events(conn, id) do
    case Onvif.unsubscribe_events(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def reload_runtime_config(conn) do
    case SesameDvr.Config.Store.reload() do
      {:ok, config} ->
        ControllerHelpers.send_json(conn, 200, %{
          ok: true,
          cameras: length(config.cameras || []),
          onvifDevices: length(config.onvif_devices || []),
          eventCollectors: Enum.count(config.onvif_devices || [], &(&1.events_enabled == true))
        })

      {:error, reason} ->
        send_error(conn, {:config_reload_failed, reason})
    end
  end

  def subscribe_events_runtime(conn, id) do
    case Onvif.subscribe_events_runtime(id) do
      {:ok, result} -> ControllerHelpers.send_json(conn, 200, result)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def unsubscribe_events_runtime(conn, id) do
    case Onvif.unsubscribe_events_runtime(id) do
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

  defp send_error(conn, :empty_selection) do
    ControllerHelpers.send_json(conn, 422, %{error: "empty_selection"})
  end

  defp send_error(conn, :invalid_ids) do
    ControllerHelpers.send_json(conn, 400, %{error: "ids_array_required"})
  end

  defp send_error(conn, :invalid_stream_name) do
    ControllerHelpers.send_json(conn, 400, %{error: "stream_name_required"})
  end

  defp send_error(conn, :camera_not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})
  end

  defp send_error(conn, :invalid_bulk_request) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_bulk_request"})
  end

  defp send_error(conn, :invalid_bulk_action) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_bulk_action"})
  end

  defp send_error(conn, :disabled) do
    ControllerHelpers.send_json(conn, 422, %{error: "onvif_device_disabled"})
  end

  defp send_error(conn, :events_not_supported) do
    ControllerHelpers.send_json(conn, 422, %{error: "onvif_events_not_supported"})
  end

  defp send_error(conn, :pull_point_not_supported) do
    ControllerHelpers.send_json(conn, 422, %{error: "onvif_pull_point_not_supported"})
  end

  defp send_error(conn, :events_xaddr_missing) do
    ControllerHelpers.send_json(conn, 422, %{error: "onvif_events_xaddr_missing"})
  end

  defp send_error(conn, :onvif_runtime_not_configured) do
    ControllerHelpers.send_json(conn, 503, %{error: "onvif_runtime_not_configured"})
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

  defp send_error(conn, {:config_reload_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "config_reload_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:onvif_runtime_status, status, body}) do
    ControllerHelpers.send_json(conn, 502, %{
      error: "onvif_runtime_status",
      status: status,
      body: body
    })
  end

  defp send_error(conn, {:onvif_runtime_unavailable, reason}) do
    ControllerHelpers.send_json(conn, 502, %{
      error: "onvif_runtime_unavailable",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:onvif_runtime_exit, reason}) do
    ControllerHelpers.send_json(conn, 502, %{
      error: "onvif_runtime_exit",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{error: "onvif_failed", reason: inspect(reason)})
  end
end
