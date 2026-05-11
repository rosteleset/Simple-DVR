defmodule SesameDvr.Camera.Supervisor do
  @moduledoc false

  use Supervisor

  alias SesameDvr.Config.Camera
  alias SesameDvr.Names

  def child_spec(%Camera{} = camera) do
    %{
      id: {__MODULE__, camera.name},
      start: {__MODULE__, :start_link, [camera]},
      restart: :transient,
      type: :supervisor
    }
  end

  def start_link(%Camera{} = camera) do
    Supervisor.start_link(__MODULE__, camera, name: Names.camera_supervisor(camera.name))
  end

  @impl true
  def init(%Camera{} = camera) do
    children = [
      {SesameDvr.Camera.FFmpegRunner, camera}
    ]

    Supervisor.init(children, strategy: :one_for_one)
  end
end
