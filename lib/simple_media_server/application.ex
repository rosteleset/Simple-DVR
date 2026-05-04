defmodule SimpleMediaServer.Application do
  @moduledoc false

  use Application

  require Logger

  @impl true
  def start(_type, _args) do
    SimpleMediaServer.License.check_startup!()
    configure_logger()

    role = SimpleMediaServer.runtime_role()

    Logger.info("Starting Sesame DVR role=#{role}")

    base_children = [
      {SimpleMediaServer.Config.Store, []},
      {SimpleMediaServer.EventLogStore, []},
      {Registry, keys: :unique, name: SimpleMediaServer.Registry}
    ]

    children =
      base_children ++ role_children(role) ++ runtime_children(role)

    opts = [strategy: :one_for_one, name: SimpleMediaServer.Supervisor]
    Supervisor.start_link(children, opts)
  end

  defp role_children(:onvif) do
    onvif_children()
  end

  defp role_children(:dvr) do
    [{SimpleMediaServer.Onvif.EventStore, []} | dvr_children()]
  end

  defp role_children(:all) do
    onvif_children() ++ dvr_children()
  end

  defp dvr_children do
    [
      {SimpleMediaServer.Camera.RuntimeState, []},
      {SimpleMediaServer.Camera.FFmpegLogStore, []},
      {SimpleMediaServer.Camera.FFprobeStore, []},
      {SimpleMediaServer.SystemMetricsHistory, []},
      {SimpleMediaServer.Streams.BulkJobStore, []},
      {SimpleMediaServer.Web.HLSSessionStore, []},
      {SimpleMediaServer.Web.WebRTCSessionStore, []},
      {SimpleMediaServer.ReconciliationProfiler, []},
      {DynamicSupervisor,
       strategy: :one_for_one, name: SimpleMediaServer.SegmentIndexDynamicSupervisor},
      {DynamicSupervisor,
       strategy: :one_for_one, name: SimpleMediaServer.CameraDynamicSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.BulkTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.ArchiveTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.PreviewTaskSupervisor},
      {Task.Supervisor, name: SimpleMediaServer.FFprobeTaskSupervisor}
    ]
  end

  defp onvif_children do
    [
      {SimpleMediaServer.Onvif.EventStore, []},
      {DynamicSupervisor,
       strategy: :one_for_one, name: SimpleMediaServer.OnvifEventDynamicSupervisor}
    ]
  end

  defp runtime_children(role) do
    if Application.get_env(:simple_media_server, :start_runtime, true) do
      runtime_children_for_role(role)
    else
      []
    end
  end

  defp runtime_children_for_role(:onvif), do: onvif_runtime_children()

  defp runtime_children_for_role(:dvr), do: dvr_runtime_children()

  defp runtime_children_for_role(:all),
    do: dvr_runtime_children() ++ [{SimpleMediaServer.Onvif.Boot, []}]

  defp dvr_runtime_children do
    [
      {SimpleMediaServer.DVR.SegmentWatcher, []},
      {SimpleMediaServer.Boot, []},
      {SimpleMediaServer.Camera.RuntimeReconciler, []},
      {SimpleMediaServer.Retention.Scheduler, []},
      {SimpleMediaServer.Previews.Scheduler, []},
      {Bandit,
       plug: {SimpleMediaServer.Web.Router, []}, scheme: :http, port: SimpleMediaServer.app_port()}
    ]
  end

  defp onvif_runtime_children do
    [
      {SimpleMediaServer.Onvif.Boot, []},
      {Bandit,
       plug: {SimpleMediaServer.Web.OnvifRuntimeRouter, []},
       scheme: :http,
       ip: {127, 0, 0, 1},
       port: SimpleMediaServer.onvif_runtime_port()}
    ]
  end

  defp configure_logger do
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

  defp logger_message_to_binary({:format, format, args}),
    do: IO.iodata_to_binary(:io_lib.format(format, args))

  defp logger_message_to_binary({:report, report}), do: inspect(report)
  defp logger_message_to_binary(message) when is_binary(message), do: message
  defp logger_message_to_binary(message) when is_list(message), do: IO.iodata_to_binary(message)
  defp logger_message_to_binary(message), do: inspect(message)
end
