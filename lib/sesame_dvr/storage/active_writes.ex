defmodule SesameDvr.Storage.ActiveWrites do
  @moduledoc false

  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DiskFlowMetrics

  def list(%Config{} = config, opts \\ []) do
    volumes = Config.storage_volumes(config)

    case Keyword.fetch(opts, :active_writes) do
      {:ok, writes} when is_list(writes) ->
        normalize(writes, volumes)

      {:ok, false} ->
        []

      _other ->
        from_runtime(config, volumes)
    end
  end

  def normalize(writes, volumes) when is_list(writes) and is_list(volumes) do
    Enum.flat_map(writes, &normalize_one(&1, volumes))
  end

  def normalize(_writes, _volumes), do: []

  defp from_runtime(%Config{cameras: cameras}, volumes) when is_list(cameras) do
    runtime_statuses = RuntimeState.runtime_statuses(cameras)
    native_writes = from_native_stream_counters(runtime_statuses, volumes)

    native_cameras =
      native_writes
      |> Enum.map(& &1.cameraName)
      |> MapSet.new()

    runtime_writes =
      Enum.flat_map(runtime_statuses, fn {camera_name, status} ->
        if MapSet.member?(native_cameras, camera_name) do
          []
        else
          status
          |> Map.put_new(:cameraName, camera_name)
          |> normalize_one(volumes)
        end
      end)

    native_writes ++ runtime_writes
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp from_runtime(_config, _volumes), do: []

  defp from_native_stream_counters(runtime_statuses, volumes) when is_map(runtime_statuses) do
    DiskFlowMetrics.archive_stream_counters(sort?: false)
    |> Enum.flat_map(fn
      %{name: camera_name} = counter when is_binary(camera_name) ->
        status = Map.get(runtime_statuses, camera_name, %{})

        if Map.get(status, :running) == true do
          counter
          |> Map.put_new(:cameraName, camera_name)
          |> Map.put_new(:running, true)
          |> normalize_one(volumes)
        else
          []
        end

      _counter ->
        []
    end)
  end

  defp from_native_stream_counters(_runtime_statuses, _volumes), do: []

  defp normalize_one(write, volumes) when is_map(write) do
    if running?(write) do
      path = write_path(write)
      volume_id = write_volume_id(write) || volume_id_for_path(volumes, path)

      camera_name =
        first_present(write, [:cameraName, "cameraName", :camera, "camera", :name, "name"])

      if is_binary(camera_name) and is_binary(volume_id) and volume_id != "" do
        [
          %{
            cameraName: camera_name,
            volumeId: volume_id,
            path: path,
            startedAtUnix:
              first_present(write, [
                :startedAtUnix,
                "startedAtUnix",
                :started_at_unix,
                "started_at_unix",
                :ffmpeg_started_at_unix,
                "ffmpeg_started_at_unix"
              ]),
            ingestProducer:
              first_present(write, [
                :ingestProducer,
                "ingestProducer",
                :ingest_producer,
                "ingest_producer"
              ])
          }
          |> drop_nil_values()
        ]
      else
        []
      end
    else
      []
    end
  end

  defp normalize_one(_write, _volumes), do: []

  defp running?(write) do
    case first_present(write, [:running, "running"]) do
      false -> false
      _other -> true
    end
  end

  defp write_volume_id(write) do
    first_present(write, [
      :volumeId,
      "volumeId",
      :volume_id,
      "volume_id",
      :write_volume_id,
      "write_volume_id"
    ])
  end

  defp write_path(write) do
    first_present(write, [
      :path,
      "path",
      :writePath,
      "writePath",
      :write_path,
      "write_path",
      :segmentPattern,
      "segmentPattern",
      :segment_pattern,
      "segment_pattern"
    ]) ||
      segment_pattern_from_args(first_present(write, [:last_args, "last_args", :args, "args"]))
  end

  defp segment_pattern_from_args(args) when is_list(args) do
    args
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find_value(fn
      ["--hls-segment-filename", pattern] when is_binary(pattern) -> pattern
      _pair -> nil
    end)
  end

  defp segment_pattern_from_args(_args), do: nil

  defp volume_id_for_path(volumes, path) when is_list(volumes) and is_binary(path) do
    expanded_path = Path.expand(path)

    volumes
    |> Enum.filter(fn %Volume{root: root} -> inside_path?(expanded_path, Path.expand(root)) end)
    |> Enum.max_by(fn %Volume{root: root} -> String.length(Path.expand(root)) end, fn -> nil end)
    |> case do
      %Volume{id: id} -> id
      nil -> nil
    end
  end

  defp volume_id_for_path(_volumes, _path), do: nil

  defp inside_path?(path, root) do
    path == root or String.starts_with?(path, root <> "/")
  end

  defp first_present(map, keys) when is_map(map) and is_list(keys) do
    Enum.reduce_while(keys, nil, fn key, _acc ->
      case Map.fetch(map, key) do
        {:ok, nil} -> {:cont, nil}
        {:ok, value} -> {:halt, value}
        :error -> {:cont, nil}
      end
    end)
  end

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
