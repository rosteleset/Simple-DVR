defmodule SesameDvr.Names do
  @moduledoc false

  def camera_supervisor(camera_name) do
    {:via, Registry, {SesameDvr.Registry, {:camera_supervisor, camera_name}}}
  end

  def ffmpeg_runner(camera_name) do
    {:via, Registry, {SesameDvr.Registry, {:ffmpeg_runner, camera_name}}}
  end

  def segment_index(camera_name) do
    {:via, Registry, {SesameDvr.Registry, {:segment_index, camera_name}}}
  end

  def onvif_event_subscriber(device_id) do
    {:via, Registry, {SesameDvr.Registry, {:onvif_event_subscriber, device_id}}}
  end
end
