defmodule SimpleMediaServer.Names do
  @moduledoc false

  def camera_supervisor(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:camera_supervisor, camera_name}}}
  end

  def ffmpeg_runner(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:ffmpeg_runner, camera_name}}}
  end

  def srs_stream_monitor(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:srs_stream_monitor, camera_name}}}
  end

  def segment_index(camera_name) do
    {:via, Registry, {SimpleMediaServer.Registry, {:segment_index, camera_name}}}
  end
end
