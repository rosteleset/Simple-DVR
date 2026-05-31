defmodule SesameDvr.Failover.Health do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.VolumeManager

  @boot_id_key {__MODULE__, :boot_id}

  def snapshot(camera_name) when is_binary(camera_name) do
    config = Store.get()

    with {:ok, %Camera{} = camera} <- Store.fetch_camera(camera_name) do
      {:ok, snapshot(config, camera)}
    else
      :error -> {:error, :not_found}
    end
  end

  def snapshot(%Config{} = config, %Camera{} = camera) do
    runtime = RuntimeState.runtime_status(camera)
    status_snapshot = storage_snapshot()
    latest_entry = latest_archive_entry(config, camera.name, status_snapshot)
    last_segment_unix_ms = latest_entry_unix_ms(latest_entry)
    now_unix = System.system_time(:second)
    writable? = storage_writable?(config, status_snapshot)
    last_age_sec = last_segment_age_sec(last_segment_unix_ms, now_unix)
    live_state = live_state(camera, runtime, last_age_sec, writable?, config)

    %{
      streamName: camera.name,
      nodeId: node_id(),
      role: failover_mode(camera),
      peerUrlMasked: peer_url_masked(camera),
      recordingState: recording_state(runtime),
      liveState: live_state,
      runtimeDesired: Map.get(runtime, :runtime_desired) == true,
      archiveEnabled: camera.archive_enabled == true,
      archiveWritable: camera.archive_enabled == true and writable?,
      storageWritable: writable?,
      lastSegmentUnixMs: last_segment_unix_ms,
      lastSegmentAgeSec: last_age_sec,
      currentError: current_error(live_state, runtime, writable?),
      startedAt: Map.get(runtime, :ffmpeg_started_at_unix),
      startedAtUnix: Map.get(runtime, :ffmpeg_started_at_unix),
      updatedAt: now_unix,
      updatedAtUnix: now_unix,
      bootId: boot_id(),
      generation: boot_id()
    }
    |> drop_nil_values()
  end

  defp storage_snapshot do
    VolumeManager.snapshot(include_catalog_counts: false)
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp latest_archive_entry(%Config{} = config, camera_name, status_snapshot) do
    catalog =
      CatalogReader.latest_summary_entry(config, camera_name,
        status_snapshot: status_snapshot,
        use_volume_index: false
      )

    hot = SegmentIndex.hot_latest_entry(camera_name, 50)

    newer_latest_entry(catalog, hot)
  rescue
    _error ->
      nil
  catch
    :exit, _reason ->
      nil
  end

  defp newer_latest_entry(nil, entry), do: entry
  defp newer_latest_entry(entry, nil), do: entry

  defp newer_latest_entry(left, right) do
    if latest_entry_sort_key(right) > latest_entry_sort_key(left), do: right, else: left
  end

  defp latest_entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp latest_entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp latest_entry_sort_key(_entry), do: -1

  defp latest_entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp latest_entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp latest_entry_unix_ms(_entry), do: nil

  defp last_segment_age_sec(nil, _now_unix), do: nil

  defp last_segment_age_sec(unix_ms, now_unix) when is_integer(unix_ms) do
    max(now_unix - div(unix_ms, 1_000), 0)
  end

  defp storage_writable?(%Config{} = config, %{volumes: statuses}) when is_list(statuses) do
    writable_statuses = Map.new(statuses, &{&1.id, &1})

    config
    |> Config.storage_volumes()
    |> Enum.any?(fn volume ->
      volume.enabled != false and match?(%{writable: true}, Map.get(writable_statuses, volume.id))
    end)
  end

  defp storage_writable?(_config, _snapshot) do
    VolumeManager.writable_volumes(include_catalog_counts: false) != []
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  defp live_state(%Camera{enabled: false}, runtime, _last_age_sec, _writable?, _config) do
    if Map.get(runtime, :runtime_desired) == true, do: "degraded", else: "offline"
  end

  defp live_state(%Camera{} = camera, runtime, last_age_sec, writable?, config) do
    cond do
      not writable? and camera.archive_enabled == true ->
        "degraded"

      Map.get(runtime, :restarting) == true ->
        "degraded"

      Map.get(runtime, :running) != true ->
        "offline"

      is_nil(last_age_sec) ->
        "degraded"

      last_age_sec > stale_after_seconds(config) ->
        "degraded"

      true ->
        "online"
    end
  end

  defp stale_after_seconds(%Config{} = config) do
    configured =
      case config.archive_stale_restart_after_seconds do
        value when is_integer(value) and value > 0 -> value
        _other -> 300
      end

    max(configured, segment_stale_after_seconds(config.segment_duration))
  end

  defp segment_stale_after_seconds(segment_duration) when is_number(segment_duration) do
    max(60, ceil(segment_duration * 4))
  end

  defp segment_stale_after_seconds(_segment_duration), do: 60

  defp recording_state(runtime) do
    cond do
      Map.get(runtime, :running) == true -> "recording"
      Map.get(runtime, :runtime_desired) == true -> "starting"
      true -> "stopped"
    end
  end

  defp current_error("degraded", _runtime, false), do: "storage_unwritable"
  defp current_error("offline", _runtime, _writable?), do: "ingest_not_running"

  defp current_error("degraded", runtime, _writable?) do
    if Map.get(runtime, :running) == true, do: "archive_stale", else: "ingest_not_ready"
  end

  defp current_error(_live_state, _runtime, _writable?), do: nil

  defp failover_mode(%Camera{failover: %{mode: mode}}), do: mode
  defp failover_mode(_camera), do: "none"

  defp peer_url_masked(%Camera{failover: %{peer_url: peer_url}}) when is_binary(peer_url) do
    SesameDvr.Failover.PeerUrl.mask(peer_url)
  end

  defp peer_url_masked(_camera), do: nil

  defp node_id do
    case System.get_env("SESAME_DVR_NODE_ID") do
      value when is_binary(value) and value != "" -> value
      _other -> hostname()
    end
  end

  defp hostname do
    case :inet.gethostname() do
      {:ok, hostname} -> hostname |> to_string() |> String.trim()
      {:error, _reason} -> System.get_env("HOSTNAME") || "unknown"
    end
  end

  defp boot_id do
    case :persistent_term.get(@boot_id_key, nil) do
      value when is_binary(value) ->
        value

      _other ->
        value = :crypto.strong_rand_bytes(8) |> Base.encode16(case: :lower)
        :persistent_term.put(@boot_id_key, value)
        value
    end
  end

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
