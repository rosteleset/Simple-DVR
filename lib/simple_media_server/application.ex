defmodule SimpleMediaServer.Application do
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    SimpleMediaServer.License.check_startup!()
    configure_logger()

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

  defp configure_logger do
    # Malformed RTP packets are expected on some field cameras. The Membrane
    # depayloaders log the full packet payload on every warning, which can fill
    # syslog and burn CPU while formatting huge buffers.
    :logger.set_module_level(Membrane.RTP.H264.Depayloader, :error)
    :logger.set_module_level(Membrane.RTP.H265.Depayloader, :error)
    :logger.set_module_level(Membrane.Core.ProcessHelper, :critical)

    :logger.remove_primary_filter(:simple_media_server_rtsp_connection_failure_reports)

    :logger.add_primary_filter(
      :simple_media_server_rtsp_connection_failure_reports,
      {&drop_rtsp_connection_failure_report/2, []}
    )
  end

  defp drop_rtsp_connection_failure_report(%{level: :error, msg: msg}, _config) do
    if logger_message_contains?(msg, "RTSP connection failed, reason:"), do: :stop, else: :ignore
  end

  defp drop_rtsp_connection_failure_report(_event, _config), do: :ignore

  defp logger_message_contains?(msg, needle) do
    msg
    |> logger_message_to_binary()
    |> String.contains?(needle)
  rescue
    _error -> false
  end

  defp logger_message_to_binary({:string, message}), do: IO.iodata_to_binary(message)
  defp logger_message_to_binary({:format, format, args}), do: IO.iodata_to_binary(:io_lib.format(format, args))
  defp logger_message_to_binary({:report, report}), do: inspect(report)
  defp logger_message_to_binary(message) when is_binary(message), do: message
  defp logger_message_to_binary(message) when is_list(message), do: IO.iodata_to_binary(message)
  defp logger_message_to_binary(message), do: inspect(message)
end
