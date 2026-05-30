defmodule SesameDvr.Failover.Log do
  @moduledoc false

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.EventLogStore

  def append(camera_name, level, message, meta \\ %{})

  def append(camera_name, level, message, meta)
      when is_binary(camera_name) and is_binary(message) do
    meta =
      meta
      |> normalize_meta()
      |> Map.put_new(:source, "failover")
      |> Map.put_new(:camera, camera_name)

    EventLogStore.append(level, message, meta)
    FFmpegLogStore.append(camera_name, level, message, meta)
    :ok
  catch
    :exit, _reason -> :ok
  end

  def append(_camera_name, _level, _message, _meta), do: :ok

  defp normalize_meta(meta) when is_map(meta), do: meta
  defp normalize_meta(_meta), do: %{}
end
