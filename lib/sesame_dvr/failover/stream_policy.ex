defmodule SesameDvr.Failover.StreamPolicy do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store

  def backup_stream?(%Camera{failover: %Camera.Failover{mode: "backup"}}), do: true
  def backup_stream?(%Camera{}), do: false

  def backup_stream?(stream_name) when is_binary(stream_name) do
    case fetch_camera(stream_name) do
      {:ok, camera} -> backup_stream?(camera)
      :error -> false
    end
  end

  def backup_stream?(_stream), do: false

  def count_playback?(stream_or_camera), do: not backup_stream?(stream_or_camera)

  defp fetch_camera(stream_name) do
    case Process.whereis(Store) do
      pid when is_pid(pid) ->
        Store.get()
        |> camera_by_name(stream_name)

      _other ->
        :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp camera_by_name(%Config{cameras: cameras}, stream_name) when is_list(cameras) do
    case Enum.find(cameras, &(&1.name == stream_name)) do
      %Camera{} = camera -> {:ok, camera}
      _other -> :error
    end
  end

  defp camera_by_name(_config, _stream_name), do: :error
end
