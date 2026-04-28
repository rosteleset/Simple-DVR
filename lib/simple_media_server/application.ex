defmodule SimpleMediaServer.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    SimpleMediaServer.License.check_startup!()

    base_children = [
      {SimpleMediaServer.Config.Store, []},
      {SimpleMediaServer.EventLogStore, []},
      {SimpleMediaServer.DVR.EmsLiteMirrorStats, []},
      {SimpleMediaServer.Camera.RuntimeState, []},
      {SimpleMediaServer.Camera.FFmpegLogStore, []},
      {SimpleMediaServer.Camera.FFprobeStore, []},
      {SimpleMediaServer.Camera.FFprobeRetry, []},
      {SimpleMediaServer.Streams.BulkJobStore, []},
      {SimpleMediaServer.Web.HLSSessionStore, []},
      {Registry, keys: :unique, name: SimpleMediaServer.Registry},
      {DynamicSupervisor,
       strategy: :one_for_one, name: SimpleMediaServer.SegmentIndexDynamicSupervisor},
      {DynamicSupervisor,
       strategy: :one_for_one, name: SimpleMediaServer.CameraDynamicSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.BulkTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.ArchiveTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.PreviewTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.FFprobeTaskSupervisor}
    ]

    children = base_children ++ runtime_children()

    opts = [strategy: :one_for_one, name: SimpleMediaServer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp runtime_children do
    if Application.get_env(:simple_media_server, :start_runtime, true) do
      [
        {SimpleMediaServer.SRS.StreamMonitor, []},
        {SimpleMediaServer.DVR.SegmentWatcher, []},
        {SimpleMediaServer.Boot, []},
        {SimpleMediaServer.Camera.RuntimeReconciler, []},
        {SimpleMediaServer.Retention.Scheduler, []},
        {SimpleMediaServer.Previews.Scheduler, []},
        {Bandit,
         plug: {SimpleMediaServer.Web.Router, []},
         scheme: :http,
         port: SimpleMediaServer.app_port()}
      ]
    else
      []
    end
  end
end
