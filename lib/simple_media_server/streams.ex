defmodule SimpleMediaServer.Streams do
  @moduledoc false

  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Camera.FFmpegLogStore
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Config.Writer

  @camera_keys %{
    name: "name",
    source: "source",
    enabled: "enabled",
    retention_days: "retentionDays",
    disable_audio: "disableAudio",
    audio_args: "audioArgs",
    ffmpeg_input_args: "ffmpegInputArgs",
    ffmpeg_args: "ffmpegArgs",
    rtmp_push_url: "rtmpPushUrl"
  }

  def list do
    Store.cameras()
    |> Enum.map(&stream_status/1)
  end

  def fetch(name) when is_binary(name) do
    case Store.fetch_camera(name) do
      {:ok, camera} -> {:ok, stream_status(camera)}
      :error -> {:error, :not_found}
    end
  end

  def logs(name, limit \\ 300) when is_binary(name) do
    case Store.fetch_camera(name) do
      {:ok, _camera} -> {:ok, %{name: name, logs: FFmpegLogStore.list(name, limit)}}
      :error -> {:error, :not_found}
    end
  end

  def add(raw_camera) when is_map(raw_camera) do
    with {:ok, camera} <- build_camera(raw_camera),
         :ok <- validate_camera_name(camera.name),
         {:ok, camera} <- Store.add_camera(camera),
         :ok <- Manager.ensure_started(camera) do
      {:ok, stream_status(camera)}
    end
  end

  def modify(name, raw_patch) when is_binary(name) and is_map(raw_patch) do
    with {:ok, existing} <- fetch_camera_config(name),
         {:ok, merged} <- merge_camera(existing, raw_patch, name),
         {:ok, camera} <- build_camera(merged),
         :ok <- validate_camera_name(camera.name),
         {:ok, camera} <- Store.update_camera(camera),
         :ok <- Manager.restart(camera) do
      {:ok, stream_status(camera)}
    end
  end

  def delete(name) when is_binary(name) do
    with {:ok, camera} <- Store.delete_camera(name),
         :ok <- Manager.stop(name) do
      {:ok, %{name: camera.name, deleted: true}}
    end
  end

  def start(name) when is_binary(name), do: set_enabled(name, true)
  def stop(name) when is_binary(name), do: set_enabled(name, false)

  def stream_status(%Camera{} = camera) do
    runtime = Manager.runtime_status(camera)

    %{
      name: camera.name,
      source: camera.source,
      enabled: camera.enabled,
      running: runtime.running,
      restarting: runtime.restarting,
      supervisorRunning: runtime.supervisor_running,
      osPid: runtime.os_pid,
      retentionDays: camera.retention_days,
      disableAudio: camera.disable_audio,
      audioArgs: camera.audio_args,
      ffmpegInputArgs: camera.ffmpeg_input_args,
      ffmpegArgs: camera.ffmpeg_args,
      rtmpPushUrl: camera.rtmp_push_url
    }
  end

  defp set_enabled(name, enabled) do
    with {:ok, camera} <- Store.set_camera_enabled(name, enabled),
         :ok <- Manager.restart(camera) do
      {:ok, stream_status(camera)}
    end
  end

  defp fetch_camera_config(name) do
    case Store.fetch_camera(name) do
      {:ok, %Camera{} = camera} -> {:ok, camera}
      :error -> {:error, :not_found}
    end
  end

  defp build_camera(raw_camera) do
    case raw_camera |> normalize_camera_map() |> Loader.build_camera() do
      {:ok, camera} -> {:ok, camera}
      {:error, reason} -> {:error, {:invalid_camera, reason}}
    end
  end

  defp merge_camera(%Camera{} = existing, raw_patch, name) do
    patch = normalize_camera_map(raw_patch)
    patch_name = Map.get(patch, "name")

    cond do
      is_binary(patch_name) and String.trim(patch_name) != name ->
        {:error, :name_mismatch}

      true ->
        existing
        |> Writer.camera_to_map()
        |> Map.merge(Map.put(patch, "name", name))
        |> then(&{:ok, &1})
    end
  end

  defp normalize_camera_map(raw) do
    Enum.reduce(raw, %{}, fn {key, value}, acc ->
      normalized_key =
        cond do
          is_binary(key) -> key
          is_atom(key) -> Map.get(@camera_keys, key, Atom.to_string(key))
          true -> key
        end

      Map.put(acc, normalized_key, value)
    end)
  end

  defp validate_camera_name(name) do
    cond do
      String.contains?(name, "/") -> {:error, :invalid_camera_name}
      name in [".", ".."] -> {:error, :invalid_camera_name}
      true -> :ok
    end
  end
end
