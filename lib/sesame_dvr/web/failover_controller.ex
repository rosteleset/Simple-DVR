defmodule SesameDvr.Web.FailoverController do
  @moduledoc false

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Failover
  alias SesameDvr.Failover.BackupCleanupWorker
  alias SesameDvr.Failover.BackupTrigger
  alias SesameDvr.Failover.Feature
  alias SesameDvr.Failover.Log
  alias SesameDvr.Failover.PlacementPlanner
  alias SesameDvr.Failover.RepairWorker
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  @max_body_bytes 1_000_000
  @repair_start_log_min_interval_sec 60

  def health(conn, camera_name) do
    with {:ok, camera} <- fetch_camera(camera_name),
         :ok <- Feature.require_enabled(),
         :ok <- authorize_health(conn, camera),
         {:ok, health} <- Failover.Health.snapshot(camera_name) do
      ControllerHelpers.send_json(conn, 200, health)
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})

      {:error, reason} ->
        send_license_error(conn, reason)
    end
  end

  def repair_ack(conn, camera_name) do
    with :ok <- Feature.require_enabled(),
         {:ok, camera} <- fetch_camera(camera_name),
         :ok <- authorize_health(conn, camera),
         {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(empty_body_to_json(body)),
         {:ok, state} <- Failover.EventStore.repair_ack(camera_name, decoded) do
      log_repair_ack(camera_name, decoded)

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

      {:error, {:feature_disabled, _feature} = reason} ->
        send_license_error(conn, reason)

      {:error, reason} ->
        if license_error?(reason) do
          send_license_error(conn, reason)
        else
          ControllerHelpers.send_json(conn, 500, %{error: inspect(reason)})
        end
    end
  end

  def backup_start(conn, camera_name) do
    manual_operation(conn, camera_name, fn -> BackupTrigger.force_start(camera_name) end)
  end

  def backup_stop(conn, camera_name) do
    manual_operation(conn, camera_name, fn -> BackupTrigger.force_stop(camera_name) end)
  end

  def repair_run(conn, camera_name) do
    manual_operation(conn, camera_name, fn -> RepairWorker.run_now(camera_name) end)
  end

  def cleanup_run(conn, camera_name) do
    manual_operation(conn, camera_name, fn -> BackupCleanupWorker.run_now(camera_name) end)
  end

  def local_resources(conn) do
    with :ok <- Feature.require_enabled(),
         :ok <- Failover.Auth.authorize(conn) do
      ControllerHelpers.send_json(conn, 200, %{node: PlacementPlanner.local_resources()})
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, reason} ->
        send_license_error(conn, reason)
    end
  end

  def placement_plan(conn) do
    with :ok <- Feature.require_enabled(),
         :ok <- Failover.Auth.authorize(conn),
         {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(empty_body_to_json(body)),
         {:ok, plan} <- PlacementPlanner.plan(decoded) do
      ControllerHelpers.send_json(conn, 200, plan)
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, %Jason.DecodeError{}} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

      {:error, :too_large} ->
        ControllerHelpers.send_json(conn, 413, %{error: "request_too_large"})

      {:error, {:feature_disabled, _feature} = reason} ->
        send_license_error(conn, reason)

      {:error, reason} ->
        if license_error?(reason) do
          send_license_error(conn, reason)
        else
          ControllerHelpers.send_json(conn, 400, %{error: inspect(reason)})
        end
    end
  end

  def placement_apply(conn) do
    with :ok <- Feature.require_enabled(),
         :ok <- Failover.Auth.authorize(conn),
         {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(empty_body_to_json(body)),
         {:ok, result} <- PlacementPlanner.apply(decoded) do
      status = if result.failed > 0, do: 207, else: 202
      ControllerHelpers.send_json(conn, status, result)
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, %Jason.DecodeError{}} ->
        ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})

      {:error, :too_large} ->
        ControllerHelpers.send_json(conn, 413, %{error: "request_too_large"})

      {:error, {:feature_disabled, _feature} = reason} ->
        send_license_error(conn, reason)

      {:error, reason} ->
        if license_error?(reason) do
          send_license_error(conn, reason)
        else
          ControllerHelpers.send_json(conn, 400, %{error: inspect(reason)})
        end
    end
  end

  def segments(conn, camera_name, params) do
    with {:ok, config, camera} <- fetch_config_camera(camera_name),
         :ok <- Feature.require_enabled(),
         :ok <- authorize_health(conn, camera),
         {:ok, from_unix, to_unix} <- parse_range(params),
         true <- to_unix > from_unix do
      entries =
        camera_name
        |> SegmentIndex.entries_in_range(from_unix, to_unix)
        |> Enum.map(&segment_entry(config, camera_name, &1))
        |> Enum.reject(&is_nil/1)

      maybe_log_repair_segments_requested(camera_name, from_unix, to_unix, entries)

      ControllerHelpers.send_json(conn, 200, %{
        streamName: camera_name,
        from: from_unix,
        to: to_unix,
        segments: entries
      })
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})

      {:error, :bad_range} ->
        ControllerHelpers.send_json(conn, 400, %{error: "bad_range"})

      {:error, {:feature_disabled, _feature} = reason} ->
        send_license_error(conn, reason)

      {:error, reason} ->
        if license_error?(reason) do
          send_license_error(conn, reason)
        else
          ControllerHelpers.send_json(conn, 500, %{error: inspect(reason)})
        end

      false ->
        ControllerHelpers.send_json(conn, 400, %{error: "bad_range"})
    end
  end

  defp fetch_camera(camera_name) do
    case Store.fetch_camera(camera_name) do
      {:ok, camera} -> {:ok, camera}
      :error -> {:error, :not_found}
    end
  end

  defp fetch_config_camera(camera_name) do
    case Store.fetch_camera(camera_name) do
      {:ok, camera} -> {:ok, Store.get(), camera}
      :error -> {:error, :not_found}
    end
  end

  defp authorize_health(conn, camera) do
    case Failover.Auth.authorize(conn) do
      :ok ->
        :ok

      :error ->
        case PlaybackAuth.authorize(conn, camera, "failover", true) do
          {:ok, _conn} -> :ok
          {:error, _conn, _status, _body} -> :error
        end
    end
  end

  defp maybe_log_repair_segments_requested(_camera_name, _from_unix, _to_unix, []), do: :ok

  defp maybe_log_repair_segments_requested(camera_name, from_unix, to_unix, entries) do
    if recent_stream_event?(
         camera_name,
         "failover_repair_started",
         @repair_start_log_min_interval_sec
       ) do
      :ok
    else
      Log.append(camera_name, :info, "Failover repair started: #{camera_name}", %{
        source: "failover",
        event: "failover_repair_started",
        camera: camera_name,
        role: "backup",
        from: from_unix,
        to: to_unix,
        remoteSegments: length(entries)
      })
    end
  end

  defp log_repair_ack(camera_name, payload) when is_map(payload) do
    ranges = Map.get(payload, "ranges") || Map.get(payload, :ranges) || []
    delete_grace_sec = Map.get(payload, "deleteGraceSec") || Map.get(payload, :deleteGraceSec)

    Log.append(camera_name, :info, "Failover repair completed by master: #{camera_name}", %{
      source: "failover",
      event: "failover_repair_completed",
      camera: camera_name,
      role: "backup",
      acknowledgedRanges: ranges,
      deleteGraceSec: delete_grace_sec
    })

    if ranges != [] do
      Log.append(camera_name, :info, "Failover repair delete requested: #{camera_name}", %{
        source: "failover",
        event: "failover_repair_delete_requested",
        camera: camera_name,
        role: "backup",
        acknowledgedRanges: ranges,
        deleteGraceSec: delete_grace_sec
      })
    end
  end

  defp log_repair_ack(_camera_name, _payload), do: :ok

  defp recent_stream_event?(camera_name, event_name, window_sec) do
    cutoff_unix = System.system_time(:second) - max(window_sec, 1)

    camera_name
    |> FFmpegLogStore.list(50)
    |> Enum.any?(fn entry ->
      (Map.get(entry, :event) || Map.get(entry, "event")) == event_name and
        entry_unix(entry) >= cutoff_unix
    end)
  catch
    :exit, _reason -> false
  end

  defp entry_unix(entry) when is_map(entry) do
    timestamp = Map.get(entry, :timestamp) || Map.get(entry, "timestamp") || ""

    case DateTime.from_iso8601(to_string(timestamp)) do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime)
      _other -> 0
    end
  end

  defp entry_unix(_entry), do: 0

  defp manual_operation(conn, camera_name, operation) when is_function(operation, 0) do
    with :ok <- Feature.require_enabled(),
         :ok <- Failover.Auth.authorize(conn),
         {:ok, _camera} <- fetch_camera(camera_name),
         {:ok, result} <- run_manual_operation(operation) do
      ControllerHelpers.send_json(conn, 202, %{
        streamName: camera_name,
        status: "accepted",
        result: result
      })
    else
      :error ->
        ControllerHelpers.send_json(conn, 401, %{error: "failover_api_unauthorized"})

      {:error, :not_found} ->
        ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})

      {:error, :not_backup_stream} ->
        ControllerHelpers.send_json(conn, 409, %{error: "not_backup_stream"})

      {:error, :worker_unavailable} ->
        ControllerHelpers.send_json(conn, 503, %{error: "failover_worker_unavailable"})

      {:error, {:feature_disabled, _feature} = reason} ->
        send_license_error(conn, reason)

      {:error, reason} ->
        if license_error?(reason) do
          send_license_error(conn, reason)
        else
          ControllerHelpers.send_json(conn, 500, %{error: inspect(reason)})
        end
    end
  end

  defp run_manual_operation(operation) do
    case operation.() do
      {:ok, result} -> {:ok, result}
      {:error, reason} -> {:error, reason}
      result -> {:ok, result}
    end
  catch
    :exit, {:noproc, _reason} -> {:error, :worker_unavailable}
    :exit, {:normal, _reason} -> {:error, :worker_unavailable}
    :exit, reason -> {:error, reason}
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

  defp parse_range(params) when is_map(params) do
    with {:ok, from_unix} <- parse_time_param(Map.get(params, "from")),
         {:ok, to_unix} <- parse_time_param(Map.get(params, "to")) do
      {:ok, from_unix, to_unix}
    else
      _error -> {:error, :bad_range}
    end
  end

  defp parse_time_param(value) when is_integer(value) and value >= 0, do: {:ok, value}

  defp parse_time_param(value) when is_binary(value) do
    case Integer.parse(value) do
      {unix, ""} when unix >= 0 -> {:ok, unix}
      _other -> Timestamps.parse_request_time(value)
    end
  end

  defp parse_time_param(_value), do: {:error, :bad_range}

  defp segment_entry(config, camera_name, entry) when is_map(entry) do
    relative = Map.get(entry, :relative)

    with true <- is_binary(relative) and relative != "",
         unix_ms <- entry_unix_ms(entry, relative),
         true <- is_integer(unix_ms),
         full_path <- entry_full_path(config, camera_name, entry),
         true <- is_binary(full_path),
         {:ok, stat} <- RawFileIO.stat(full_path, source: :failover_controller_segment_stat) do
      %{
        unix: div(unix_ms, 1_000),
        unixMs: unix_ms,
        duration: numeric_or_nil(Map.get(entry, :duration)),
        durationExact: Map.get(entry, :duration_exact) == true,
        relative: relative,
        mediaUrl: media_url(config, camera_name, entry, relative),
        volumeId: Map.get(entry, :volume_id),
        sizeBytes: stat.size,
        initByteRange: Map.get(entry, :init_byterange),
        segmentByteRange: Map.get(entry, :segment_byterange),
        baseDecodeTime: Map.get(entry, :base_decode_time),
        fragmentCount: Map.get(entry, :fragment_count)
      }
      |> drop_nil_values()
    else
      _other -> nil
    end
  end

  defp segment_entry(_config, _camera_name, _entry), do: nil

  defp entry_unix_ms(%{unix_ms: unix_ms}, _relative) when is_integer(unix_ms), do: unix_ms

  defp entry_unix_ms(%{unix: unix}, _relative) when is_integer(unix), do: unix * 1_000

  defp entry_unix_ms(_entry, relative) do
    case Timestamps.parse_segment_filename_unix_ms(Path.basename(relative)) do
      {:ok, unix_ms} -> unix_ms
      {:error, _reason} -> nil
    end
  end

  defp entry_full_path(_config, _camera_name, %{full_path: full_path})
       when is_binary(full_path) do
    full_path
  end

  defp entry_full_path(config, camera_name, %{volume_id: volume_id, relative: relative})
       when is_binary(volume_id) and is_binary(relative) do
    case ArchiveStorage.volume(config, volume_id) do
      nil -> nil
      volume -> ArchiveStorage.segment_path(volume, camera_name, relative)
    end
  end

  defp entry_full_path(config, camera_name, %{relative: relative}) when is_binary(relative) do
    config
    |> ArchiveStorage.default_write_volume()
    |> ArchiveStorage.segment_path(camera_name, relative)
  end

  defp entry_full_path(_config, _camera_name, _entry), do: nil

  defp media_url(config, camera_name, entry, relative) do
    media_relative = hls_media_relative(relative)

    case Map.get(entry, :volume_id) do
      volume_id when is_binary(volume_id) ->
        case ArchiveStorage.volume(config, volume_id) do
          nil -> legacy_media_url(camera_name, media_relative)
          volume -> ArchiveStorage.volume_media_url(volume, camera_name, media_relative)
        end

      _other ->
        legacy_media_url(camera_name, media_relative)
    end
  end

  defp hls_media_relative(relative) do
    if StorageLayout.self_initializing?(%{layout: :archive_fmp4, relative: relative}) do
      String.replace_suffix(relative, ".fmp4", ".mp4")
    else
      relative
    end
  end

  defp legacy_media_url(camera_name, relative), do: "/dvr/#{camera_name}/#{relative}"

  defp numeric_or_nil(value) when is_number(value), do: value
  defp numeric_or_nil(_value), do: nil

  defp drop_nil_values(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp send_license_error(conn, {:feature_disabled, feature}) do
    ControllerHelpers.send_json(conn, 403, %{
      error: "license_feature_disabled",
      feature: feature
    })
  end

  defp send_license_error(conn, reason) do
    ControllerHelpers.send_json(conn, 403, %{
      error: "license_blocked",
      reason: inspect(reason)
    })
  end

  defp license_error?({:feature_disabled, _feature}), do: true
  defp license_error?(reason) when reason in ["missing_license", "license_invalid"], do: true
  defp license_error?(_reason), do: false
end
