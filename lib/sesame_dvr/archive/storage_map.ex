defmodule SesameDvr.Archive.StorageMap do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.VolumeIndex

  @call_timeout_ms 5_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def snapshot(timeout \\ @call_timeout_ms) do
    GenServer.call(__MODULE__, :snapshot, timeout)
  catch
    :exit, reason -> unavailable(reason)
  end

  def refresh(opts \\ [], timeout \\ @call_timeout_ms) do
    GenServer.call(__MODULE__, {:refresh, opts}, timeout)
  catch
    :exit, reason -> unavailable(reason)
  end

  def build_snapshot(config \\ Store.get(), opts \\ [])

  def build_snapshot(%Config{} = config, opts) do
    started_ms = monotonic_ms()
    started_at = iso_now()

    volumes =
      config
      |> Config.storage_volumes()
      |> Enum.map(&volume_snapshot(&1, opts))

    hours =
      volumes
      |> Enum.flat_map(&Map.get(&1, :hours, []))
      |> aggregate_hours()

    volumes = Enum.map(volumes, &Map.delete(&1, :hours))

    snapshot =
      %{
        status: "ready",
        source: "camera_index_hours",
        collectedAt: iso_now(),
        startedAt: started_at,
        completedAt: iso_now(),
        elapsedMs: elapsed_ms(started_ms),
        volumeCount: length(volumes),
        loadedVolumes: Enum.count(volumes, &(&1.status == "ok")),
        missingVolumes: Enum.count(volumes, &(&1.status == "missing")),
        errorVolumes: Enum.count(volumes, &(&1.status == "error")),
        cameraIndexCount: sum_field(volumes, :cameraIndexCount),
        missingCameraIndexes: sum_field(volumes, :missingCameraIndexes),
        errorCameraIndexes: sum_field(volumes, :errorCameraIndexes),
        hourCount: length(hours),
        cameraHourCount: sum_field(hours, :placementCount),
        segmentCount: sum_field(hours, :segmentCount),
        bytes: sum_field(hours, :bytes),
        volumes: volumes,
        hours: hours
      }

    {:ok, snapshot}
  end

  def build_snapshot(_config, _opts) do
    {:error, :invalid_config}
  end

  @impl true
  def init(opts) do
    {:ok,
     %{
       task_supervisor: Keyword.get(opts, :task_supervisor, SesameDvr.ArchiveTaskSupervisor),
       task: nil,
       snapshot: nil,
       status: "empty",
       started_at: nil,
       error: nil
     }}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, state_payload(state), state}
  end

  def handle_call({:refresh, _opts}, _from, %{task: {_ref, _pid}} = state) do
    {:reply, state_payload(state), state}
  end

  def handle_call({:refresh, opts}, _from, state) do
    started_at = iso_now()
    task = start_refresh_task(state.task_supervisor, Store.get(), opts)

    state =
      %{state | task: task, status: "running", started_at: started_at, error: nil}

    {:reply, state_payload(state), state}
  end

  @impl true
  def handle_info({ref, {:ok, snapshot}}, %{task: {ref, _pid}} = state) do
    Process.demonitor(ref, [:flush])

    {:noreply,
     %{
       state
       | task: nil,
         status: "ready",
         snapshot: snapshot,
         started_at: nil,
         error: nil
     }}
  end

  def handle_info({ref, {:error, reason}}, %{task: {ref, _pid}} = state) do
    Process.demonitor(ref, [:flush])
    error = inspect(reason)
    Logger.warning("Archive storage map refresh failed: #{error}")

    {:noreply,
     %{
       state
       | task: nil,
         status: "failed",
         started_at: nil,
         error: error
     }}
  end

  def handle_info({:DOWN, ref, :process, pid, reason}, %{task: {ref, pid}} = state) do
    error = inspect(reason)
    Logger.warning("Archive storage map refresh crashed: #{error}")

    {:noreply,
     %{
       state
       | task: nil,
         status: "failed",
         started_at: nil,
         error: error
     }}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp start_refresh_task(task_supervisor, config, opts) do
    task =
      Task.Supervisor.async_nolink(task_supervisor, fn ->
        build_snapshot(config, opts)
      end)

    {task.ref, task.pid}
  end

  defp state_payload(%{status: "running", started_at: started_at, snapshot: snapshot} = state) do
    %{
      status: "running",
      source: "camera_index_hours",
      startedAt: started_at,
      refreshElapsedMs: started_at |> unix_ms_from_iso() |> elapsed_wall_ms(),
      latest: snapshot
    }
    |> maybe_put_error(state.error)
  end

  defp state_payload(%{snapshot: snapshot, status: status} = state) when is_map(snapshot) do
    snapshot
    |> Map.put(:status, status)
    |> maybe_put_error(state.error)
  end

  defp state_payload(%{status: status} = state) do
    %{
      status: status,
      source: "camera_index_hours",
      collectedAt: nil,
      hours: [],
      volumes: []
    }
    |> maybe_put_error(state.error)
  end

  defp maybe_put_error(map, nil), do: map
  defp maybe_put_error(map, error), do: Map.put(map, :error, error)

  defp volume_snapshot(%Volume{} = volume, opts) do
    started_ms = monotonic_ms()

    try do
      case VolumeIndex.load(volume, opts) do
        {:ok, %{cameras: cameras}} when is_map(cameras) ->
          camera_names = cameras |> Map.keys() |> Enum.sort()
          {hours, stats} = camera_hour_snapshots(volume, camera_names, opts)

          %{
            volumeId: volume.id,
            status: "ok",
            cameraCount: map_size(cameras),
            cameraIndexCount: stats.loaded,
            missingCameraIndexes: stats.missing,
            errorCameraIndexes: stats.errors,
            hourCount: length(hours),
            cameraHourCount: Enum.reduce(hours, 0, &(&2 + &1.placementCount)),
            segmentCount: Enum.reduce(hours, 0, &(&2 + &1.segmentCount)),
            bytes: Enum.reduce(hours, 0, &(&2 + &1.bytes)),
            elapsedMs: elapsed_ms(started_ms),
            hours: hours
          }

        :error ->
          %{
            volumeId: volume.id,
            status: "missing",
            cameraCount: 0,
            cameraIndexCount: 0,
            missingCameraIndexes: 0,
            errorCameraIndexes: 0,
            hourCount: 0,
            cameraHourCount: 0,
            segmentCount: 0,
            bytes: 0,
            elapsedMs: elapsed_ms(started_ms),
            hours: []
          }
      end
    rescue
      error -> volume_error_snapshot(volume, error, started_ms)
    catch
      :exit, reason -> volume_error_snapshot(volume, reason, started_ms)
    end
  end

  defp volume_error_snapshot(volume, reason, started_ms) do
    %{
      volumeId: Map.get(volume, :id),
      status: "error",
      error: format_error(reason),
      cameraCount: 0,
      cameraIndexCount: 0,
      missingCameraIndexes: 0,
      errorCameraIndexes: 1,
      hourCount: 0,
      cameraHourCount: 0,
      segmentCount: 0,
      bytes: 0,
      elapsedMs: elapsed_ms(started_ms),
      hours: []
    }
  end

  defp camera_hour_snapshots(volume, camera_names, opts) do
    Enum.reduce(camera_names, {[], %{loaded: 0, missing: 0, errors: 0}}, fn camera_name,
                                                                            {hours, stats} ->
      case load_camera_hours(volume, camera_name, opts) do
        {:ok, %{hours: camera_hours}} when is_map(camera_hours) ->
          {
            camera_hours_for_volume(volume, camera_name, camera_hours) ++ hours,
            %{stats | loaded: stats.loaded + 1}
          }

        :error ->
          {hours, %{stats | missing: stats.missing + 1}}

        {:error, _reason} ->
          {hours, %{stats | errors: stats.errors + 1}}
      end
    end)
  end

  defp load_camera_hours(volume, camera_name, opts) do
    CameraIndex.load(volume, camera_name, Keyword.put(opts, :validate_loaded_placements, false))
  rescue
    error -> {:error, error}
  catch
    :exit, reason -> {:error, reason}
  end

  defp camera_hours_for_volume(volume, camera_name, hours) when is_map(hours) do
    Enum.flat_map(hours, fn {hour_key, placements} ->
      placements
      |> List.wrap()
      |> Enum.map(fn placement ->
        %{
          hourKey: hour_key,
          unixMs: placement_from_unix_ms(placement) || hour_key_unix_ms(hour_key),
          toUnixMs: placement_to_unix_ms(placement),
          volumeId: volume.id,
          camera: camera_name,
          bytes: placement_bytes(placement),
          segmentCount: placement_count(placement),
          placementCount: 1
        }
      end)
    end)
  end

  defp aggregate_hours(rows) do
    rows
    |> Enum.reduce(%{}, fn row, acc ->
      key = row.hourKey

      Map.update(acc, key, new_hour_bucket(row), fn bucket ->
        %{
          bucket
          | bytes: bucket.bytes + row.bytes,
            segmentCount: bucket.segmentCount + row.segmentCount,
            placementCount: bucket.placementCount + row.placementCount,
            fromUnixMs: min_non_nil(bucket.fromUnixMs, row.unixMs),
            toUnixMs: max_non_nil(bucket.toUnixMs, row.toUnixMs),
            cameraSet: MapSet.put(bucket.cameraSet, row.camera),
            volumeSet: MapSet.put(bucket.volumeSet, row.volumeId)
        }
      end)
    end)
    |> Map.values()
    |> Enum.map(fn bucket ->
      bucket
      |> Map.put(:cameraCount, MapSet.size(bucket.cameraSet))
      |> Map.put(:volumeCount, MapSet.size(bucket.volumeSet))
      |> Map.drop([:cameraSet, :volumeSet])
    end)
    |> Enum.sort_by(&(&1.fromUnixMs || &1.unixMs || 0))
  end

  defp new_hour_bucket(row) do
    %{
      hourKey: row.hourKey,
      unixMs: row.unixMs,
      fromUnixMs: row.unixMs,
      toUnixMs: row.toUnixMs,
      bytes: row.bytes,
      segmentCount: row.segmentCount,
      placementCount: row.placementCount,
      cameraSet: MapSet.new([row.camera]),
      volumeSet: MapSet.new([row.volumeId])
    }
  end

  defp placement_from_unix_ms(%{from_unix_ms: value}) when is_integer(value), do: value

  defp placement_from_unix_ms(%{summary: %{from_unix_ms: value}}) when is_integer(value),
    do: value

  defp placement_from_unix_ms(%{"from_unix_ms" => value}) when is_integer(value), do: value

  defp placement_from_unix_ms(%{"summary" => %{"from_unix_ms" => value}}) when is_integer(value),
    do: value

  defp placement_from_unix_ms(_placement), do: nil

  defp placement_to_unix_ms(%{to_unix_ms: value}) when is_integer(value), do: value
  defp placement_to_unix_ms(%{summary: %{to_unix_ms: value}}) when is_integer(value), do: value
  defp placement_to_unix_ms(%{"to_unix_ms" => value}) when is_integer(value), do: value

  defp placement_to_unix_ms(%{"summary" => %{"to_unix_ms" => value}}) when is_integer(value),
    do: value

  defp placement_to_unix_ms(_placement), do: nil

  defp placement_count(%{segment_count: count}) when is_integer(count) and count >= 0, do: count

  defp placement_count(%{summary: %{count: count}}) when is_integer(count) and count >= 0,
    do: count

  defp placement_count(%{"segment_count" => count}) when is_integer(count) and count >= 0,
    do: count

  defp placement_count(%{"summary" => %{"count" => count}}) when is_integer(count) and count >= 0,
    do: count

  defp placement_count(_placement), do: 0

  defp placement_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes >= 0, do: bytes

  defp placement_bytes(%{summary: %{bytes: bytes}}) when is_integer(bytes) and bytes >= 0,
    do: bytes

  defp placement_bytes(%{"bytes" => bytes}) when is_integer(bytes) and bytes >= 0, do: bytes

  defp placement_bytes(%{"summary" => %{"bytes" => bytes}}) when is_integer(bytes) and bytes >= 0,
    do: bytes

  defp placement_bytes(_placement), do: 0

  defp hour_key_unix_ms(
         <<year::binary-size(4), "/", month::binary-size(2), "/", day::binary-size(2), "/",
           hour::binary-size(2)>>
       ) do
    with {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {:ok, datetime} <-
           DateTime.new(Date.new!(year, month, day), Time.new!(hour, 0, 0), "Etc/UTC") do
      DateTime.to_unix(datetime, :millisecond)
    else
      _error -> nil
    end
  rescue
    _error -> nil
  end

  defp hour_key_unix_ms(_hour_key), do: nil

  defp sum_field(rows, key) do
    Enum.reduce(rows, 0, fn row, acc ->
      value = Map.get(row, key)
      if is_integer(value) and value > 0, do: acc + value, else: acc
    end)
  end

  defp min_non_nil(nil, value), do: value
  defp min_non_nil(value, nil), do: value
  defp min_non_nil(left, right), do: min(left, right)

  defp max_non_nil(nil, value), do: value
  defp max_non_nil(value, nil), do: value
  defp max_non_nil(left, right), do: max(left, right)

  defp format_error(%_{} = error), do: Exception.message(error)
  defp format_error(reason), do: inspect(reason)

  defp unavailable(reason) do
    %{
      status: "unavailable",
      source: "camera_index_hours",
      error: inspect(reason),
      hours: [],
      volumes: []
    }
  end

  defp iso_now, do: DateTime.utc_now() |> DateTime.to_iso8601()
  defp monotonic_ms, do: System.monotonic_time(:millisecond)
  defp elapsed_ms(started_ms), do: max(monotonic_ms() - started_ms, 0)

  defp unix_ms_from_iso(nil), do: nil

  defp unix_ms_from_iso(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime, :millisecond)
      _error -> nil
    end
  end

  defp elapsed_wall_ms(nil), do: nil
  defp elapsed_wall_ms(started_ms), do: max(System.system_time(:millisecond) - started_ms, 0)
end
