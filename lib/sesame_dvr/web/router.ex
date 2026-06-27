defmodule SesameDvr.Web.Router do
  @moduledoc false

  use Plug.Router

  import Plug.Conn

  require Logger

  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Web.AdminController
  alias SesameDvr.Web.AdminAuthController
  alias SesameDvr.Web.ArchiveController
  alias SesameDvr.Web.AgentController
  alias SesameDvr.Web.ConfigController
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.DashboardController
  alias SesameDvr.Web.FailoverController
  alias SesameDvr.Web.FlussonicStreamController
  alias SesameDvr.Web.HLSLiveRewriteStore
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.I18nController
  alias SesameDvr.Web.LiveController
  alias SesameDvr.Web.LogController
  alias SesameDvr.Web.MetricsController
  alias SesameDvr.Web.OnvifController
  alias SesameDvr.Web.PlaybackClientLimit
  alias SesameDvr.Web.PreviewController
  alias SesameDvr.Web.PushIngestController
  alias SesameDvr.Web.MultiBitrateLiveController
  alias SesameDvr.Web.PlayerController
  alias SesameDvr.Web.SessionController
  alias SesameDvr.Web.StatusController
  alias SesameDvr.Web.StaticLiveController
  alias SesameDvr.Web.StreamController
  alias SesameDvr.Web.SystemController
  alias SesameDvr.Web.WhepController
  alias SesameDvr.DVR.FMP4TimelineRewriter
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.RawFileIO

  @default_video_timescale 90_000
  @live_aliases MapSet.new([
                  "live.m3u8",
                  "index.m3u8",
                  "video.m3u8",
                  "live.fmp4.m3u8",
                  "index.fmp4.m3u8",
                  "video.fmp4.m3u8"
                ])
  @immutable_cache_control "public, max-age=31536000, immutable"
  @cors_allowed_methods "GET, HEAD, POST, PATCH, DELETE, OPTIONS"
  @cors_allowed_headers "accept, authorization, content-type, origin, range, x-management-token"
  @cors_exposed_headers "accept-ranges, cache-control, content-length, content-range, content-type, location"
  @slow_request_log_ms 2_000

  plug(:maybe_log_request)
  plug(:put_playback_cors_headers)
  plug(:maybe_send_playback_cors_preflight)
  plug(Plug.Head)
  plug(SesameDvr.Web.ManagementAuth)
  plug(:maybe_authorize_onvif_license)
  plug(:match)
  plug(:dispatch)

  get "/admin" do
    AdminController.index(conn)
  end

  get "/admin/status-icons/:variant/:asset" do
    AdminController.status_icon(conn, variant, asset)
  end

  get "/admin/:asset" do
    AdminController.asset(conn, asset)
  end

  get "/dashboard" do
    DashboardController.index(conn)
  end

  get "/dashboard/:asset" do
    DashboardController.asset(conn, asset)
  end

  get "/player/:asset" do
    PlayerController.asset(conn, asset)
  end

  get "/i18n/:asset" do
    I18nController.asset(conn, asset)
  end

  get "/api/i18n" do
    I18nController.show(conn)
  end

  get "/metrics" do
    MetricsController.show(conn)
  end

  get "/api/system/status" do
    SystemController.show(conn)
  end

  get "/api/system/native-io-gateway/phase-capture" do
    SystemController.native_io_gateway_phase_capture(conn)
  end

  get "/api/system/features" do
    SystemController.features(conn)
  end

  get "/api/admin/session" do
    AdminAuthController.session(conn)
  end

  post "/api/admin/login" do
    AdminAuthController.login(conn)
  end

  post "/api/admin/logout" do
    AdminAuthController.logout(conn)
  end

  get "/api/system/version" do
    SystemController.version(conn)
  end

  get "/api/system/license" do
    SystemController.license(conn)
  end

  post "/api/system/license/renew" do
    SystemController.renew_license(conn)
  end

  get "/api/system/update/status" do
    SystemController.update_status(conn)
  end

  post "/api/system/update/check" do
    SystemController.update_status(conn)
  end

  post "/api/system/update/start" do
    SystemController.start_update(conn)
  end

  get "/api/system/update/hot-patch/status" do
    SystemController.hot_patch_status(conn)
  end

  post "/api/system/update/hot-patch/start" do
    SystemController.start_hot_patch(conn)
  end

  post "/api/system/update/rollback" do
    SystemController.rollback_update(conn)
  end

  get "/api/system/history" do
    SystemController.history(conn)
  end

  get "/api/system/stream-bitrate-history" do
    SystemController.stream_bitrate_history(conn)
  end

  get "/api/system/archive-storage-map" do
    SystemController.archive_storage_map(conn)
  end

  post "/api/system/archive-storage-map/refresh" do
    SystemController.refresh_archive_storage_map(conn)
  end

  get "/api/system/runtime-tuning" do
    SystemController.runtime_tuning(conn)
  end

  patch "/api/system/runtime-tuning" do
    SystemController.update_runtime_tuning(conn)
  end

  post "/api/system/runtime-tuning/reset" do
    SystemController.reset_runtime_tuning(conn)
  end

  post "/api/system/runtime-tuning/persist-startup" do
    SystemController.persist_runtime_tuning_startup(conn)
  end

  get "/api/system/orphan-archives" do
    SystemController.orphan_archives(conn)
  end

  post "/api/system/orphan-archives/scan" do
    SystemController.scan_orphan_archives(conn)
  end

  delete "/api/system/orphan-archives" do
    SystemController.delete_orphan_archives(conn)
  end

  get "/api/system/beam_profile" do
    SystemController.beam_profile(conn)
  end

  get "/api/system/ingest_profile" do
    SystemController.ingest_profile(conn)
  end

  get "/api/system/reconciliation_profile" do
    SystemController.reconciliation_profile(conn)
  end

  get "/api/system/segment_index_profile" do
    SystemController.segment_index_profile(conn)
  end

  get "/api/system/debug-traces" do
    SystemController.debug_traces(conn)
  end

  post "/api/system/debug-traces/capture-next" do
    SystemController.debug_trace_capture_next(conn)
  end

  post "/api/system/debug-traces/manual" do
    SystemController.debug_trace_manual(conn)
  end

  delete "/api/system/debug-traces" do
    SystemController.debug_traces_clear(conn)
  end

  delete "/api/system/debug-traces/:trace_id" do
    SystemController.debug_trace_delete(conn, trace_id)
  end

  get "/api/storage/volumes" do
    SystemController.storage_volumes(conn)
  end

  get "/api/storage/catalog-jobs" do
    SystemController.storage_catalog_jobs(conn)
  end

  get "/api/storage/catalog-jobs/:job_id" do
    SystemController.storage_catalog_job(conn, job_id)
  end

  post "/api/storage/catalog-jobs/:job_id/cancel" do
    SystemController.storage_catalog_job_cancel(conn, job_id)
  end

  post "/api/storage/catalog-jobs/:job_id/concurrency" do
    SystemController.storage_catalog_job_concurrency(conn, job_id)
  end

  post "/api/storage/volumes/:volume_id/audit" do
    SystemController.audit_storage_volume(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/rebuild-catalog" do
    SystemController.rebuild_storage_volume_catalog(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/enable" do
    SystemController.enable_storage_volume(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/disable" do
    SystemController.disable_storage_volume(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/writable-on" do
    SystemController.storage_volume_writable_on(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/writable-off" do
    SystemController.storage_volume_writable_off(conn, volume_id)
  end

  post "/api/storage/volumes/:volume_id/drain" do
    SystemController.drain_storage_volume(conn, volume_id)
  end

  get "/api/config" do
    ConfigController.show(conn)
  end

  get "/api/config/multi-bitrate-streams" do
    ConfigController.multi_bitrate_streams(conn)
  end

  patch "/api/config" do
    ConfigController.update(conn)
  end

  post "/api/admin/management-token/rotate" do
    ConfigController.rotate_management_token(conn)
  end

  get "/api/agents" do
    AgentController.index(conn)
  end

  post "/api/agents/enroll" do
    AgentController.enroll(conn)
  end

  post "/api/agents" do
    AgentController.create(conn)
  end

  get "/api/agents/:id" do
    AgentController.show(conn, id)
  end

  patch "/api/agents/:id" do
    AgentController.update(conn, id)
  end

  put "/api/agents/:id" do
    AgentController.update(conn, id)
  end

  delete "/api/agents/:id" do
    AgentController.delete(conn, id)
  end

  post "/api/agents/:id/enrollment-password" do
    AgentController.set_enrollment_password(conn, id)
  end

  post "/api/agents/:id/revoke" do
    AgentController.revoke(conn, id)
  end

  post "/api/agents/:id/rotate-secret" do
    AgentController.rotate_secret(conn, id)
  end

  get "/api/agents/:id/cameras" do
    AgentController.cameras(conn, id)
  end

  get "/api/agents/:id/cameras/:camera_id/snapshot.jpg" do
    AgentController.snapshot(conn, id, camera_id)
  end

  get "/api/agents/:id/cameras/:camera_id/onvif/events" do
    AgentController.camera_onvif_events(conn, id, camera_id)
  end

  put "/api/agents/:id/cameras/:camera_id/config" do
    AgentController.update_camera_config(conn, id, camera_id)
  end

  delete "/api/agents/:id/cameras/:camera_id/config" do
    AgentController.delete_camera_config(conn, id, camera_id)
  end

  post "/api/agents/:id/onvif/events/batch" do
    AgentController.onvif_events_batch(conn, id)
  end

  post "/api/agents/:id/cameras/scan" do
    AgentController.scan_cameras(conn, id)
  end

  put "/api/agents/:id/cameras" do
    AgentController.replace_cameras(conn, id)
  end

  put "/api/agents/:id/remote-config" do
    AgentController.update_remote_config(conn, id)
  end

  post "/api/agents/:id/diagnostics" do
    AgentController.diagnostics(conn, id)
  end

  get "/api/agents/:id/logs" do
    AgentController.logs(conn, id)
  end

  get "/api/agents/:id/commands" do
    AgentController.commands(conn, id)
  end

  post "/api/agents/:id/commands" do
    AgentController.command(conn, id)
  end

  get "/agent/v1/connect" do
    AgentController.connect(conn)
  end

  get "/api/push-ingest/sessions" do
    PushIngestController.sessions(conn)
  end

  post "/api/push-ingest/rtmp/publish" do
    PushIngestController.rtmp_publish(conn)
  end

  post "/api/push-ingest/rtmp/update" do
    PushIngestController.rtmp_update(conn)
  end

  post "/api/push-ingest/rtmp/done" do
    PushIngestController.rtmp_done(conn)
  end

  get "/api/sessions" do
    SessionController.index(conn)
  end

  get "/api/logs" do
    LogController.index(conn)
  end

  get "/api/onvif/devices" do
    OnvifController.index(conn)
  end

  post "/api/onvif/devices/scan" do
    OnvifController.scan(conn)
  end

  post "/api/onvif/devices/scan-stream" do
    OnvifController.scan_stream(conn)
  end

  post "/api/onvif/devices/capabilities/check" do
    OnvifController.check_capabilities(conn)
  end

  get "/api/onvif/events/subscriptions" do
    OnvifController.event_collectors(conn)
  end

  post "/api/onvif/events/subscriptions/bulk" do
    OnvifController.bulk_event_collectors(conn)
  end

  post "/api/onvif/events/motion-ranges/rebuild" do
    OnvifController.rebuild_motion_ranges(conn)
  end

  get "/api/onvif/events/motion-ranges/rebuild" do
    OnvifController.motion_ranges_rebuild_status(conn)
  end

  post "/api/onvif/events/motion-ranges/rebuild/cancel" do
    OnvifController.cancel_motion_ranges_rebuild(conn)
  end

  post "/api/onvif/devices/bulk" do
    OnvifController.bulk_devices(conn)
  end

  post "/api/onvif/devices" do
    OnvifController.create(conn)
  end

  put "/api/onvif/devices/:id" do
    OnvifController.update(conn, id)
  end

  patch "/api/onvif/devices/:id" do
    OnvifController.update(conn, id)
  end

  delete "/api/onvif/devices/:id" do
    OnvifController.delete(conn, id)
  end

  get "/api/onvif/devices/:id/events" do
    OnvifController.events(conn, id)
  end

  get "/api/onvif/devices/:id/events/status" do
    OnvifController.event_status(conn, id)
  end

  delete "/api/onvif/devices/:id/events" do
    OnvifController.clear_events(conn, id)
  end

  post "/api/onvif/devices/:id/events/subscribe" do
    OnvifController.subscribe_events(conn, id)
  end

  post "/api/onvif/devices/:id/events/unsubscribe" do
    OnvifController.unsubscribe_events(conn, id)
  end

  post "/api/onvif/devices/:id/check" do
    OnvifController.check(conn, id)
  end

  get "/api/streams" do
    StreamController.index(conn)
  end

  get "/api/failover/streams/:name/health" do
    FailoverController.health(conn, name)
  end

  get "/api/failover/streams/:name/segments" do
    conn = fetch_query_params(conn)
    FailoverController.segments(conn, name, conn.params)
  end

  get "/api/failover/nodes/local/resources" do
    FailoverController.local_resources(conn)
  end

  post "/api/failover/placement/plan" do
    FailoverController.placement_plan(conn)
  end

  post "/api/failover/placement/apply" do
    FailoverController.placement_apply(conn)
  end

  post "/api/failover/streams/:name/repair-ack" do
    FailoverController.repair_ack(conn, name)
  end

  post "/api/failover/streams/:name/backup/start" do
    FailoverController.backup_start(conn, name)
  end

  post "/api/failover/streams/:name/backup/stop" do
    FailoverController.backup_stop(conn, name)
  end

  post "/api/failover/streams/:name/repair/run" do
    FailoverController.repair_run(conn, name)
  end

  post "/api/failover/streams/:name/cleanup/run" do
    FailoverController.cleanup_run(conn, name)
  end

  get "/api/streams/:name/logs" do
    StreamController.logs(conn, name)
  end

  get "/api/streams/:name/ffprobe" do
    StreamController.ffprobe(conn, name)
  end

  post "/api/streams/:name/ffprobe" do
    StreamController.refresh_ffprobe(conn, name)
  end

  post "/api/streams/:name/rebuild-catalog" do
    StreamController.rebuild_catalog(conn, name)
  end

  post "/api/streams/:name/rebuild-timelapse-manifest" do
    StreamController.rebuild_timelapse_manifest(conn, name)
  end

  put "/api/streams/:name/static-image" do
    StreamController.upload_static_image(conn, name)
  end

  put "/api/streams/:name/static-video" do
    StreamController.upload_static_video(conn, name)
  end

  post "/api/streams/bulk" do
    StreamController.bulk(conn)
  end

  get "/api/streams/bulk/:id" do
    StreamController.bulk_status(conn, id)
  end

  get "/api/streams/:name" do
    StreamController.show(conn, name)
  end

  post "/api/streams" do
    StreamController.create(conn)
  end

  put "/api/streams/:name" do
    StreamController.update(conn, name)
  end

  patch "/api/streams/:name" do
    StreamController.update(conn, name)
  end

  delete "/api/streams/:name" do
    StreamController.delete(conn, name)
  end

  post "/api/streams/:name/start" do
    StreamController.start(conn, name)
  end

  post "/api/streams/:name/stop" do
    StreamController.stop(conn, name)
  end

  post "/api/streams/:name/restart" do
    StreamController.restart(conn, name)
  end

  post "/api/streams/:name/push-token/rotate" do
    StreamController.rotate_push_token(conn, name)
  end

  post "/api/streams/:name/source-fallbacks/:index/push-token/rotate" do
    StreamController.rotate_source_fallback_push_token(conn, name, index)
  end

  post "/api/streams/:name/enable" do
    StreamController.enable(conn, name)
  end

  post "/api/streams/:name/disable" do
    StreamController.disable(conn, name)
  end

  get "/streamer/api/v3/streams" do
    FlussonicStreamController.index(conn)
  end

  get "/streamer/api/v3/streams/:name" do
    FlussonicStreamController.show(conn, name)
  end

  put "/streamer/api/v3/streams/:name" do
    FlussonicStreamController.put(conn, name)
  end

  get "/dvr/v/:volume_id/:camera/*relative_parts" do
    config = SesameDvr.Config.Store.get()
    relative = Path.join(relative_parts)

    cond do
      relative == "." ->
        send_resp(conn, 404, "Not found")

      ingest_request?(relative_parts) ->
        send_resp(conn, 404, "Not found")

      volume_id == LiveBuffer.memory_volume_id() ->
        send_live_buffer_memory_segment(conn, config, camera, relative, [camera | relative_parts])

      true ->
        case ArchiveStorage.volume(config, volume_id) do
          %{enabled: true} = volume ->
            full_path = ArchiveStorage.segment_path(volume, camera, relative)

            send_dvr_file(conn, resolve_hls_mp4_segment_alias(full_path), [
              camera | relative_parts
            ])

          _other ->
            send_resp(conn, 404, "Not found")
        end
    end
  end

  get "/dvr/t/:volume_id/:camera/*relative_parts" do
    config = SesameDvr.Config.Store.get()
    volume = ArchiveStorage.volume(config, volume_id)
    relative = Path.join(relative_parts)

    cond do
      not match?(%{enabled: true}, volume) ->
        send_resp(conn, 404, "Not found")

      relative == "." ->
        send_resp(conn, 404, "Not found")

      ingest_request?(relative_parts) ->
        send_resp(conn, 404, "Not found")

      true ->
        full_path = ArchiveStorage.timelapse_path(volume, camera, relative)
        send_dvr_file(conn, full_path, [camera | relative_parts])
    end
  end

  get "/dvr/:camera/static-live/:resource" do
    StaticLiveController.segment(conn, camera, resource)
  end

  get "/:camera/static-live/:resource" do
    StaticLiveController.segment(conn, camera, resource)
  end

  get "/dvr/*path_parts" do
    dvr_root = SesameDvr.Config.Store.get() |> ArchiveStorage.segments_root()
    requested = Path.join(path_parts)
    full_path = Path.expand(Path.join(dvr_root, requested))
    expanded_root = Path.expand(dvr_root)

    cond do
      not inside_root?(full_path, expanded_root) ->
        send_resp(conn, 404, "Not found")

      ingest_request?(path_parts) ->
        send_resp(conn, 404, "Not found")

      true ->
        send_dvr_file(conn, resolve_hls_mp4_segment_alias(full_path), path_parts)
    end
  end

  get "/dvr_segment_part" do
    ArchiveController.segment_part(conn)
  end

  get "/:camera/dvr.m3u8" do
    conn = fetch_query_params(conn)
    ArchiveController.playlist_from_query(conn, camera, conn.params)
  end

  get "/:camera/motion_dvr.m3u8" do
    conn = fetch_query_params(conn)
    ArchiveController.motion_playlist_from_query(conn, camera, conn.params)
  end

  get "/:camera/timelapse.m3u8" do
    conn = fetch_query_params(conn)
    ArchiveController.timelapse_playlist_from_query(conn, camera, conn.params)
  end

  get "/:camera/motion_dvr_map.json" do
    conn = fetch_query_params(conn)
    ArchiveController.motion_map_from_query(conn, camera, conn.params)
  end

  get "/:camera/motion-segment/*relative_parts" do
    ArchiveController.motion_segment(conn, camera, relative_parts)
  end

  get "/:camera/archive-segment/*relative_parts" do
    ArchiveController.archive_segment(conn, camera, relative_parts)
  end

  get "/:camera/embed.html" do
    PlayerController.index(conn, camera)
  end

  get "/:camera/playback_info.json" do
    PlayerController.playback_info(conn, camera)
  end

  post "/:camera/playback_warning.json" do
    PlayerController.playback_warning(conn, camera)
  end

  post "/:camera/whep/" do
    WhepController.play(conn, camera)
  end

  patch "/:camera/whep/:session_id" do
    WhepController.patch(conn, camera, session_id)
  end

  delete "/:camera/whep/:session_id" do
    WhepController.delete(conn, camera, session_id)
  end

  get "/:camera/recording_status.json" do
    StatusController.show(conn, camera)
  end

  get "/:camera/timeline_ranges.json" do
    StatusController.timeline_ranges(conn, camera)
  end

  get "/:camera/motion_events.json" do
    StatusController.motion_events(conn, camera)
  end

  get "/:camera/timelapse_segments.json" do
    StatusController.timelapse_segments(conn, camera)
  end

  get "/:stream/hls-segment/:variant/*relative_parts" do
    MultiBitrateLiveController.segment(conn, stream, variant, relative_parts)
  end

  get "/:camera/preview.mp4" do
    PreviewController.latest(conn, camera)
  end

  get "/:camera/preview.jpg" do
    PreviewController.latest_jpeg(conn, camera)
  end

  get "/:camera/:year/:month/:day/:hour/:minute/:resource" do
    PreviewController.show(conn, camera, year, month, day, hour, minute, resource)
  end

  get "/:camera/:resource" do
    cond do
      MapSet.member?(@live_aliases, resource) ->
        LiveController.show(conn, camera, resource)

      String.match?(resource, ~r/^\d+-preview\.jpg$/) ->
        PreviewController.timestamp_jpeg(conn, camera, resource)

      String.starts_with?(resource, "index-") ->
        ArchiveController.playlist_from_resource(conn, camera, resource)

      String.starts_with?(resource, "archive-") ->
        ArchiveController.export_mp4(conn, camera, resource)

      String.starts_with?(resource, "timelapse-") ->
        ArchiveController.export_mp4(conn, camera, resource)

      true ->
        send_resp(conn, 404, "Not found")
    end
  end

  match _ do
    send_resp(conn, 404, "Not found")
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end

  defp ingest_request?([first_part | _rest]), do: first_part == "_ingest"
  defp ingest_request?(_path_parts), do: false

  defp send_dvr_file(conn, full_path, path_parts) when is_binary(full_path) do
    case RawFileIO.stat(full_path) do
      {:ok, %{type: :regular, size: size}} ->
        case authorize_dvr_request(conn, path_parts) do
          :ok ->
            track_dvr_request(conn, path_parts)
            send_dvr_media_file(conn, full_path, size, path_parts)

          {:error, reason} ->
            ControllerHelpers.send_license_error(conn, reason)
        end

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_dvr_file(conn, _full_path, _path_parts), do: send_resp(conn, 404, "Not found")

  defp send_live_buffer_memory_segment(conn, config, camera, relative, path_parts)
       when is_binary(camera) and is_binary(relative) do
    with :ok <- authorize_dvr_request(conn, path_parts),
         relative <- String.replace_suffix(relative, ".mp4", ".fmp4"),
         {:ok, %{payload: payload} = entry} when is_binary(payload) <-
           ActualIndexState.live_buffer_memory_payload(
             LiveBuffer.memory_volume(config),
             camera,
             relative
           ) do
      track_dvr_request(conn, path_parts)
      send_dvr_memory_media(conn, payload, entry, path_parts)
    else
      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_live_buffer_memory_segment(conn, _config, _camera, _relative, _path_parts),
    do: send_resp(conn, 404, "Not found")

  defp send_dvr_media_file(conn, full_path, size, path_parts) do
    conn = fetch_query_params(conn)

    cond do
      hls_init_request?(conn) ->
        send_hls_init_file(conn, full_path)

      dvr_hls_timeline_rewrite_request?(conn) ->
        send_rewritten_dvr_media_file(conn, full_path, size, path_parts)

      true ->
        conn
        |> put_dvr_content_type(full_path)
        |> put_resp_header("cache-control", dvr_cache_control(full_path))
        |> put_resp_header("accept-ranges", "bytes")
        |> ControllerHelpers.send_ranged_file(full_path, size)
    end
  end

  defp send_hls_init_file(conn, full_path) do
    case MP4SegmentInfo.for_file(full_path) do
      {:ok, %{init: %{offset: offset, length: length}}} when length > 0 ->
        conn
        |> put_dvr_content_type(full_path)
        |> put_resp_header("cache-control", dvr_cache_control(full_path))
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(200, full_path, offset, length)

      _other ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp send_dvr_memory_media(conn, payload, entry, path_parts) do
    conn = fetch_query_params(conn)

    cond do
      hls_init_request?(conn) ->
        send_hls_init_memory(conn, payload, entry)

      dvr_hls_timeline_rewrite_request?(conn) ->
        send_rewritten_dvr_memory_media(conn, payload, entry, path_parts)

      true ->
        send_dvr_memory_range(conn, payload, entry, nil)
    end
  end

  defp send_hls_init_memory(conn, payload, %{init_byterange: %{offset: offset, length: length}})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 and
              offset + length <= byte_size(payload) do
    body = binary_part(payload, offset, length)

    conn
    |> put_dvr_memory_content_headers()
    |> put_resp_header("content-length", Integer.to_string(byte_size(body)))
    |> send_resp(200, body)
  end

  defp send_hls_init_memory(conn, _payload, _entry), do: send_resp(conn, 404, "Not found")

  defp hls_init_request?(conn) do
    Map.get(conn.query_params, "init") in ["1", "true"]
  end

  defp dvr_hls_timeline_rewrite_request?(conn) do
    is_binary(Map.get(conn.query_params, "base_us")) or
      is_binary(Map.get(conn.query_params, "frag_seq"))
  end

  defp send_rewritten_dvr_media_file(conn, full_path, size, path_parts) do
    case ControllerHelpers.range_request(conn, size) do
      :full ->
        send_rewritten_dvr_media_range(conn, full_path, size, path_parts, 0, size, nil, 200)

      {:ok, offset, length, content_range} ->
        send_rewritten_dvr_media_range(
          conn,
          full_path,
          size,
          path_parts,
          offset,
          length,
          content_range,
          206
        )

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_rewritten_dvr_memory_media(conn, payload, entry, path_parts) do
    size = byte_size(payload)

    case ControllerHelpers.range_request(conn, size) do
      :full ->
        send_rewritten_dvr_memory_range(conn, payload, entry, path_parts, 0, size, nil, 200)

      {:ok, offset, length, content_range} ->
        send_rewritten_dvr_memory_range(
          conn,
          payload,
          entry,
          path_parts,
          offset,
          length,
          content_range,
          206
        )

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_rewritten_dvr_memory_range(
         conn,
         payload,
         entry,
         path_parts,
         offset,
         length,
         content_range,
         status
       )
       when offset + length <= byte_size(payload) do
    chunk = binary_part(payload, offset, length)
    rewritten = rewrite_dvr_media_chunk(conn, payload, chunk, path_parts)

    conn
    |> put_dvr_memory_content_headers(entry)
    |> put_resp_header("accept-ranges", "bytes")
    |> maybe_put_dvr_content_range(content_range)
    |> put_resp_header("content-length", Integer.to_string(byte_size(rewritten)))
    |> maybe_put_dvr_memory_cache_control(entry)
    |> send_resp(status, rewritten)
  end

  defp send_rewritten_dvr_memory_range(
         conn,
         _payload,
         _entry,
         _path_parts,
         _offset,
         _length,
         _range,
         _status
       ),
       do: send_resp(conn, 404, "Not found")

  defp send_dvr_memory_range(conn, payload, entry, _path_parts) do
    size = byte_size(payload)

    case ControllerHelpers.range_request(conn, size) do
      :full ->
        send_dvr_memory_response(conn, payload, entry, nil, 200)

      {:ok, offset, length, content_range} ->
        body = binary_part(payload, offset, length)
        send_dvr_memory_response(conn, body, entry, content_range, 206)

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_dvr_memory_response(conn, body, entry, content_range, status) do
    conn
    |> put_dvr_memory_content_headers(entry)
    |> put_resp_header("accept-ranges", "bytes")
    |> maybe_put_dvr_content_range(content_range)
    |> put_resp_header("content-length", Integer.to_string(byte_size(body)))
    |> maybe_put_dvr_memory_cache_control(entry)
    |> send_resp(status, body)
  end

  defp send_rewritten_dvr_media_range(
         conn,
         full_path,
         _size,
         path_parts,
         offset,
         length,
         content_range,
         status
       ) do
    with {:ok, data} <- RawFileIO.read(full_path),
         true <- offset + length <= byte_size(data),
         chunk = binary_part(data, offset, length),
         rewritten <- rewrite_dvr_media_chunk(conn, data, chunk, path_parts) do
      conn
      |> put_dvr_content_type(full_path)
      |> put_resp_header("content-encoding", "identity")
      |> put_resp_header("cache-control", dvr_cache_control(full_path))
      |> put_resp_header("accept-ranges", "bytes")
      |> maybe_put_dvr_content_range(content_range)
      |> put_resp_header("content-length", Integer.to_string(byte_size(rewritten)))
      |> send_resp(status, rewritten)
    else
      _other -> send_resp(conn, 404, "Not found")
    end
  end

  defp rewrite_dvr_media_chunk(conn, data, chunk, path_parts) do
    timescale = FMP4TimelineRewriter.first_track_timescale(data) || @default_video_timescale
    track_timescales = FMP4TimelineRewriter.track_timescales(data)

    opts =
      []
      |> maybe_put_dvr_track_timescales(track_timescales)
      |> maybe_put_dvr_timeline(conn.query_params, timescale, path_parts)

    case FMP4TimelineRewriter.rewrite_media_timeline(chunk, opts) do
      {:ok, rewritten} -> rewritten
      {:error, _reason} -> chunk
    end
  end

  defp maybe_put_dvr_track_timescales(opts, track_timescales)
       when is_map(track_timescales) and map_size(track_timescales) > 0 do
    Keyword.put(opts, :track_timescales, track_timescales)
  end

  defp maybe_put_dvr_track_timescales(opts, _track_timescales), do: opts

  defp maybe_put_dvr_timeline(opts, query_params, timescale, path_parts) do
    with {base_time_us, ""} when base_time_us >= 0 <-
           Integer.parse(Map.get(query_params, "base_us", "")),
         {fragment_sequence, ""} when fragment_sequence >= 0 and fragment_sequence <= 0xFFFFFFFF <-
           Integer.parse(Map.get(query_params, "frag_seq", "")) do
      {base_time_us, fragment_sequence} =
        maybe_rebase_live_hls_timeline(path_parts, query_params, base_time_us, fragment_sequence)

      opts
      |> maybe_put_dvr_sequence_number(fragment_sequence)
      |> maybe_put_dvr_base_decode_time(timescale, base_time_us)
    else
      _other ->
        opts
        |> maybe_put_dvr_sequence_number(query_params)
        |> maybe_put_dvr_base_decode_time(timescale, query_params)
    end
  end

  defp maybe_rebase_live_hls_timeline(
         [camera | _relative_parts],
         %{"hls_session" => session_id},
         base_time_us,
         fragment_sequence
       )
       when is_binary(camera) do
    # VLC joins live HLS near the live edge, not necessarily at the first segment
    # listed in the sliding media playlist. Rebase by the first media segment
    # actually requested by this generated playlist session so the MP4 demuxer
    # sees mfhd/tfdt start at zero for its real playback start.
    HLSLiveRewriteStore.resolve(camera, session_id, base_time_us, fragment_sequence)
  end

  defp maybe_rebase_live_hls_timeline(
         _path_parts,
         _query_params,
         base_time_us,
         fragment_sequence
       ),
       do: {base_time_us, fragment_sequence}

  defp maybe_put_dvr_sequence_number(opts, sequence_number)
       when is_integer(sequence_number) and sequence_number >= 0 and
              sequence_number <= 0xFFFFFFFF do
    Keyword.put(opts, :sequence_number, sequence_number)
  end

  defp maybe_put_dvr_sequence_number(opts, %{"frag_seq" => value}) do
    case Integer.parse(value) do
      {sequence_number, ""} when sequence_number >= 0 and sequence_number <= 0xFFFFFFFF ->
        Keyword.put(opts, :sequence_number, sequence_number)

      _other ->
        opts
    end
  end

  defp maybe_put_dvr_sequence_number(opts, _query_params), do: opts

  defp maybe_put_dvr_base_decode_time(opts, timescale, base_time_us)
       when is_integer(timescale) and timescale > 0 and is_integer(base_time_us) and
              base_time_us >= 0 do
    opts
    |> Keyword.put(:base_time_us, base_time_us)
    |> Keyword.put(:base_decode_time, div(base_time_us * timescale, 1_000_000))
  end

  defp maybe_put_dvr_base_decode_time(opts, timescale, %{"base_us" => value})
       when is_integer(timescale) and timescale > 0 do
    case Integer.parse(value) do
      {base_time_us, ""} when base_time_us >= 0 ->
        opts
        |> Keyword.put(:base_time_us, base_time_us)
        |> Keyword.put(:base_decode_time, div(base_time_us * timescale, 1_000_000))

      _other ->
        opts
    end
  end

  defp maybe_put_dvr_base_decode_time(opts, _timescale, _query_params), do: opts

  defp maybe_put_dvr_content_range(conn, nil), do: conn

  defp maybe_put_dvr_content_range(conn, content_range),
    do: put_resp_header(conn, "content-range", content_range)

  defp put_dvr_memory_content_headers(conn) do
    conn
    |> put_resp_content_type("video/mp4", nil)
    |> put_resp_header("content-encoding", "identity")
    |> put_resp_header("cache-control", "no-cache")
  end

  defp put_dvr_memory_content_headers(conn, %{layout: :hls_passthrough}) do
    conn
    |> put_resp_content_type("video/mp2t", nil)
    |> put_resp_header("content-encoding", "identity")
    |> put_resp_header("cache-control", "no-cache")
  end

  defp put_dvr_memory_content_headers(conn, %{relative: relative}) when is_binary(relative) do
    if String.ends_with?(relative, ".ts") do
      conn
      |> put_resp_content_type("video/mp2t", nil)
      |> put_resp_header("content-encoding", "identity")
      |> put_resp_header("cache-control", "no-cache")
    else
      put_dvr_memory_content_headers(conn)
    end
  end

  defp put_dvr_memory_content_headers(conn, _entry), do: put_dvr_memory_content_headers(conn)

  defp maybe_put_dvr_memory_cache_control(conn, _entry) do
    put_resp_header(conn, "cache-control", "no-cache")
  end

  defp resolve_hls_mp4_segment_alias(full_path) when is_binary(full_path) do
    cond do
      RawFileIO.exists?(full_path, source: :web_router_hls_segment_exists) ->
        full_path

      String.ends_with?(full_path, ".mp4") ->
        fmp4_path = String.trim_trailing(full_path, ".mp4") <> ".fmp4"

        if RawFileIO.exists?(fmp4_path, source: :web_router_hls_fmp4_alias_exists),
          do: fmp4_path,
          else: full_path

      true ->
        full_path
    end
  end

  defp resolve_hls_mp4_segment_alias(full_path), do: full_path

  defp authorize_dvr_request(conn, [camera | _relative_parts]) do
    PlaybackClientLimit.authorize_hls(conn, camera)
  end

  defp authorize_dvr_request(_conn, _path_parts), do: :ok

  defp maybe_log_request(conn, _opts) do
    if hot_media_request?(conn) do
      conn
    else
      conn
      |> put_request_logger()
      |> put_slow_request_logger()
    end
  end

  defp put_request_logger(conn) do
    started_at = System.monotonic_time()
    request = request_log_label(conn)

    Logger.info(fn -> request end)

    register_before_send(conn, fn conn ->
      elapsed_us =
        System.monotonic_time()
        |> Kernel.-(started_at)
        |> System.convert_time_unit(:native, :microsecond)

      Logger.info(fn ->
        [
          connection_type(conn),
          ?\s,
          (conn.status || 0) |> Integer.to_string(),
          " in ",
          formatted_request_duration(elapsed_us),
          " for ",
          request
        ]
      end)

      conn
    end)
  end

  defp put_slow_request_logger(conn) do
    started_ms = System.monotonic_time(:millisecond)
    method = conn.method
    path = conn.request_path
    query_keys = query_keys(conn.query_string)

    register_before_send(conn, fn conn ->
      elapsed_ms = System.monotonic_time(:millisecond) - started_ms

      if elapsed_ms >= slow_request_log_ms() do
        Logger.warning(fn ->
          [
            "slow web request method=#{method} path=#{path} query_keys=#{Enum.join(query_keys, ",")} status=#{conn.status} duration_ms=#{elapsed_ms}",
            slow_request_details(conn, path)
          ]
        end)
      end

      conn
    end)
  end

  defp slow_request_details(conn, "/api/system/status") do
    conn.private
    |> Map.get(:sesame_dvr_system_status_metrics)
    |> format_system_status_metrics()
  end

  defp slow_request_details(_conn, _path), do: ""

  defp format_system_status_metrics(%{} = metrics) do
    pairs =
      [
        metric_pair("system_status_cache", map_value(metrics, :cache)),
        metric_pair("cache_age_ms", map_value(metrics, :cacheAgeMs)),
        metric_pair("build_in_progress_ms", map_value(metrics, :buildInProgressMs)),
        metric_pair("build_duration_ms", map_value(metrics, :buildDurationMs)),
        metric_pair("metric_total_ms", metric_total_ms(metrics)),
        metric_pair("top_phases", top_metric_phases(metrics))
      ]
      |> Enum.reject(&is_nil/1)

    case pairs do
      [] -> ""
      _non_empty -> " " <> Enum.join(pairs, " ")
    end
  end

  defp format_system_status_metrics(_metrics), do: ""

  defp metric_pair(_key, nil), do: nil
  defp metric_pair(key, value), do: key <> "=" <> to_string(value)

  defp metric_total_ms(metrics) do
    case map_value(map_value(metrics, :metricTimings), :totalMs) do
      value when is_number(value) -> round(value)
      _other -> nil
    end
  end

  defp top_metric_phases(metrics) do
    phases =
      metrics
      |> map_value(:metricTimings)
      |> map_value(:phases)

    if is_list(phases) do
      phases
      |> Enum.sort_by(fn phase -> metric_phase_duration_ms(phase) || 0 end, :desc)
      |> Enum.take(6)
      |> Enum.map(&format_metric_phase/1)
      |> Enum.reject(&(&1 == ""))
      |> case do
        [] -> nil
        values -> Enum.join(values, ",")
      end
    end
  end

  defp metric_phase_duration_ms(phase) do
    case map_value(phase, :durationMs) do
      value when is_number(value) -> value
      _other -> nil
    end
  end

  defp format_metric_phase(phase) do
    name = map_value(phase, :phase)
    duration_ms = metric_phase_duration_ms(phase)

    if is_nil(name) or is_nil(duration_ms) do
      ""
    else
      to_string(name) <> ":" <> Integer.to_string(round(duration_ms)) <> "ms"
    end
  end

  defp map_value(%{} = map, key) when is_atom(key) do
    case Map.fetch(map, key) do
      {:ok, value} -> value
      :error -> Map.get(map, Atom.to_string(key))
    end
  end

  defp map_value(_map, _key), do: nil

  defp slow_request_log_ms do
    case Application.get_env(:sesame_dvr, :web_slow_request_log_ms, @slow_request_log_ms) do
      value when is_integer(value) and value >= 0 -> value
      _other -> @slow_request_log_ms
    end
  end

  defp query_keys(query_string) when is_binary(query_string) and query_string != "" do
    query_string
    |> String.split("&", trim: true)
    |> Enum.map(fn part -> part |> String.split("=", parts: 2) |> hd() end)
    |> Enum.map(&URI.decode_www_form/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  rescue
    _error -> ["<parse_error>"]
  end

  defp query_keys(_query_string), do: []

  defp request_log_label(conn) do
    conn.method <> " " <> conn.request_path <> request_query_keys_suffix(conn.query_string)
  end

  defp request_query_keys_suffix(query_string) do
    case query_keys(query_string) do
      [] -> ""
      keys -> "?keys=" <> Enum.join(keys, ",")
    end
  end

  defp connection_type(%{state: :set_chunked}), do: "Chunked"
  defp connection_type(_conn), do: "Sent"

  defp formatted_request_duration(elapsed_us) when elapsed_us > 1_000 do
    [elapsed_us |> div(1_000) |> Integer.to_string(), "ms"]
  end

  defp formatted_request_duration(elapsed_us),
    do: [Integer.to_string(elapsed_us), <<194, 181, ?s>>]

  defp put_playback_cors_headers(conn, _opts) do
    if playback_cors_request?(conn) do
      conn
      |> put_resp_header("access-control-allow-origin", "*")
      |> put_resp_header("access-control-allow-methods", @cors_allowed_methods)
      |> put_resp_header("access-control-allow-headers", @cors_allowed_headers)
      |> put_resp_header("access-control-expose-headers", @cors_exposed_headers)
      |> put_resp_header("access-control-max-age", "3600")
    else
      conn
    end
  end

  defp maybe_send_playback_cors_preflight(%Plug.Conn{method: "OPTIONS"} = conn, _opts) do
    if playback_cors_request?(conn) do
      conn
      |> send_resp(204, "")
      |> halt()
    else
      conn
    end
  end

  defp maybe_send_playback_cors_preflight(conn, _opts), do: conn

  defp playback_cors_request?(%Plug.Conn{path_info: ["dvr" | _rest]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: ["dvr_segment_part"]}), do: true

  defp playback_cors_request?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]}),
    do: true

  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]}),
    do: true

  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]}),
    do: true

  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_dvr_map.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "embed.html"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "preview.mp4"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "preview.jpg"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "playback_info.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "recording_status.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "timeline_ranges.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "motion_events.json"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "whep"]}), do: true
  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, "whep", _session_id]}), do: true

  defp playback_cors_request?(%Plug.Conn{path_info: [_camera, resource]}) do
    MapSet.member?(@live_aliases, resource) or String.starts_with?(resource, "index-") or
      String.starts_with?(resource, "archive-") or String.starts_with?(resource, "timelapse-") or
      String.match?(resource, ~r/^\d+-preview\.jpg$/)
  end

  defp playback_cors_request?(%Plug.Conn{
         path_info: [_camera, _year, _month, _day, _hour, _minute, resource]
       }),
       do:
         String.ends_with?(resource, "-preview.jpg") or
           String.ends_with?(resource, "-preview.mp4")

  defp playback_cors_request?(_conn), do: false

  defp hot_media_request?(%Plug.Conn{path_info: ["dvr" | _rest]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: ["dvr_segment_part"]}), do: true

  defp hot_media_request?(%Plug.Conn{path_info: [_stream, "hls-segment", _variant | _rest]}),
    do: true

  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "motion-segment" | _rest]}),
    do: true

  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "archive-segment" | _rest]}),
    do: true

  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "dvr.m3u8"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "motion_dvr.m3u8"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "timelapse.m3u8"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "playback_warning.json"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "preview.jpg"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "whep"]}), do: true
  defp hot_media_request?(%Plug.Conn{path_info: [_camera, "whep", _session_id]}), do: true

  defp hot_media_request?(%Plug.Conn{path_info: [_camera, resource]}) do
    MapSet.member?(@live_aliases, resource) or String.starts_with?(resource, "index-") or
      String.match?(resource, ~r/^\d+-preview\.jpg$/)
  end

  defp hot_media_request?(%Plug.Conn{
         path_info: [_camera, _year, _month, _day, _hour, _minute, resource]
       }),
       do:
         String.ends_with?(resource, "-preview.jpg") or
           String.ends_with?(resource, "-preview.mp4")

  defp hot_media_request?(_conn), do: false

  defp dvr_cache_control(full_path) do
    basename = Path.basename(full_path)

    cond do
      StorageLayout.immutable_media_file?(basename) ->
        @immutable_cache_control

      String.match?(basename, ~r/^init-\d+\.mp4$/) ->
        @immutable_cache_control

      true ->
        "no-cache"
    end
  end

  defp put_dvr_content_type(conn, full_path) do
    basename = Path.basename(full_path)

    cond do
      String.ends_with?(basename, ".fmp4") ->
        put_resp_content_type(conn, "video/mp4", nil)

      String.ends_with?(basename, ".mp4") ->
        put_resp_content_type(conn, "video/mp4", nil)

      String.ends_with?(basename, ".ts") ->
        put_resp_content_type(conn, "video/mp2t", nil)

      true ->
        conn
    end
  end

  defp track_dvr_request(conn, [camera | relative_parts]) do
    HLSSessionStore.track(conn, camera, dvr_request_type(relative_parts))
  end

  defp track_dvr_request(_conn, _path_parts), do: :ok

  defp maybe_authorize_onvif_license(%Plug.Conn{path_info: ["api", "onvif" | _]} = conn, _opts) do
    case ControllerHelpers.authorize_license(conn, ["onvif"]) do
      {:ok, conn} ->
        conn

      {:error, conn, status, message} ->
        conn
        |> send_resp(status, message)
        |> halt()
    end
  end

  defp maybe_authorize_onvif_license(conn, _opts), do: conn

  defp dvr_request_type(relative_parts) do
    basename =
      relative_parts
      |> List.last()
      |> to_string()

    cond do
      String.match?(basename, ~r/^init(?:-\d+)?\.mp4$/) -> "hls-init"
      StorageLayout.segment_file?(basename) -> "hls-segment"
      true -> "hls-asset"
    end
  end
end
