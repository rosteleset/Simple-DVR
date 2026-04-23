defmodule SimpleMediaServer.Camera.Supervisor do
  @moduledoc false

  use Supervisor

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Names

  def start_link(%Camera{} = camera) do
    Supervisor.start_link(__MODULE__, camera, name: Names.camera_supervisor(camera.name))
  end

  @impl true
  def init(%Camera{} = camera) do
    children = [
      {SimpleMediaServer.DVR.SegmentIndex, camera},
      {SimpleMediaServer.DVR.SegmentWatcher, camera},
      {SimpleMediaServer.Camera.FFmpegRunner, camera},
      {SimpleMediaServer.SRS.StreamMonitor, camera}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
