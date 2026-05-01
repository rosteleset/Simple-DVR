defmodule SimpleMediaServer.Names do
  @moduledoc false

  def camera_supervisor(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:camera_supervisor, camera_name}}}
  end

  def ffmpeg_runner(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:ffmpeg_runner, camera_name}}}
  end

  def segment_index(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:segment_index, camera_name}}}
  end

  def onvif_event_subscriber(device_id) do
    {:via, Registry, {SimpleMediaServer.Registry, {:onvif_event_subscriber, device_id}}}
  end
end
