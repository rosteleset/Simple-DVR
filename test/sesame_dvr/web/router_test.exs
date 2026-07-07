defmodule SesameDvr.Web.RouterTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test
  import ExUnit.CaptureLog

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Camera.Push
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant, as: MultiBitrateVariant
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Ingest.PushEndpoint
  alias SesameDvr.License
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LicenseLease
  alias SesameDvr.Names
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Onvif.MotionTimelineCache
  alias SesameDvr.Retention.PathDeleteBlockState
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.InternalPlaybackToken
  alias SesameDvr.Web.Router
  alias SesameDvr.Web.SegmentPartCache
  alias SesameDvr.Web.StatusController
  alias SesameDvr.Storage.CameraIndexCache
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RecordingStatusCache
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Storage.TimelapseSegmentsCache
  alias SesameDvr.Timelapse.ManifestStore

  @license_now ~U[2026-04-28 12:00:00Z]
  @license_version %{
    buildId: "build-20260428",
    channel: "bootstrap-customer-specific",
    commitSha: "abcdef1234567890",
    protected: true,
    target: %{os: "linux", arch: "amd64"}
  }
  @first_unix DateTime.to_unix(~U[2024-02-28 10:00:00Z])
  @second_unix @first_unix + 4
  @third_unix @second_unix + 4
  @first_ms @first_unix * 1_000
  @second_ms @second_unix * 1_000
  @third_ms @third_unix * 1_000
  @first_relative "2024/02/28/10/#{@first_ms}.fmp4"
  @second_relative "2024/02/28/10/#{@second_ms}.fmp4"
  @third_relative "2024/02/28/10/#{@third_ms}.fmp4"
  @first_hls_relative "2024/02/28/10/#{@first_ms}.mp4"
  @second_hls_relative "2024/02/28/10/#{@second_ms}.mp4"
  @third_hls_relative "2024/02/28/10/#{@third_ms}.mp4"

  setup do
    dvr_root = Path.join(System.tmp_dir!(), "sms_router_#{System.unique_integer([:positive])}")
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream", retention_days: 1}

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    :sys.replace_state(Store, fn _old_state -> config end)
    FFmpegLogStore.clear(camera.name)
    FFprobeStore.clear(camera.name)
    put_recent_ffprobe_error(camera)
    HLSSessionStore.clear()
    SegmentPartCache.clear()
    RecordingStatusCache.clear()
    PathDeleteBlockState.clear()
    CameraIndexCache.clear()
    HourIndexCache.clear()
    TimelapseSegmentsCache.clear()
    MotionTimelineCache.clear()

    segments_root = Config.segments_root(config)

    segment_dir = Path.join([segments_root, camera.name, "2024", "02", "28", "10"])
    File.mkdir_p!(segment_dir)
    write_fmp4(segments_root, camera.name, @first_relative, 100)
    write_fmp4(segments_root, camera.name, @second_relative, 200)

    preview_dir = Path.join(segment_dir, ".previews")
    File.mkdir_p!(preview_dir)
    preview_mp4 = Path.join(preview_dir, "#{@first_ms}_preview.mp4")
    preview_jpg = Path.join(preview_dir, "#{@first_ms}_preview.jpg")
    File.write!(preview_mp4, "preview")
    File.write!(preview_jpg, "jpeg")

    preview_entry = %{
      volume_id: "default",
      hour_key: "2024/02/28/10",
      unix: @first_unix,
      unix_ms: @first_ms,
      full_path: Path.join([segments_root, camera.name, @first_relative])
    }

    assert :ok =
             PreviewActualIndex.upsert_preview(
               config,
               camera.name,
               preview_entry,
               :mp4,
               preview_mp4
             )

    assert :ok =
             PreviewActualIndex.upsert_preview(
               config,
               camera.name,
               preview_entry,
               :jpg,
               preview_jpg
             )

    pid = start_supervised!({SegmentIndex, camera})
    wait_for_entries(camera.name, 2)

    on_exit(fn ->
      HLSSessionStore.clear()
      SegmentPartCache.clear()
      PathDeleteBlockState.clear()
      CameraIndexCache.clear()
      HourIndexCache.clear()
      FFmpegLogStore.clear(camera.name)
      FFprobeStore.clear(camera.name)
      RecordingStatusCache.clear()
      TimelapseSegmentsCache.clear()
      MotionTimelineCache.clear()
      if Process.alive?(pid), do: GenServer.stop(pid)
      File.rm_rf!(dvr_root)
    end)

    {:ok,
     camera: camera, camera_name: camera.name, dvr_root: dvr_root, segments_root: segments_root}
  end

  test "request completion log includes the request path" do
    log =
      capture_log(fn ->
        conn = conn(:get, "/api/system/version?token=secret-token") |> Router.call([])
        assert conn.status == 200
      end)

    assert log =~ "GET /api/system/version?keys=token"
    assert log =~ "Sent 200 in "
    assert log =~ " for GET /api/system/version?keys=token"
    refute log =~ "secret-token"
  end

  test "serves live playlist", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert conn.status == 200

    assert get_resp_header(conn, "content-type") == [
             "application/vnd.apple.mpegurl; charset=utf-8"
           ]

    assert conn.resp_body =~ "#EXTM3U"
    assert conn.resp_body =~ "/dvr/#{camera_name}/#{@first_hls_relative}"
    assert conn.resp_body =~ "/dvr/#{camera_name}/#{@second_hls_relative}"

    assert conn.resp_body =~
             "/dvr/#{camera_name}/#{@first_hls_relative}?base_us=0&frag_seq=0"

    assert conn.resp_body =~
             "/dvr/#{camera_name}/#{@second_hls_relative}?base_us=4000000&frag_seq=1"
  end

  test "serves diagnostic whole-file live playlist with virtual segment slices", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    conn =
      conn(:get, "/#{camera_name}/index.fmp4.m3u8?mode=whole-file&hls_session=session-alpha1")
      |> Router.call([])

    assert conn.status == 200
    refute conn.resp_body =~ "#EXT-X-BYTERANGE"
    refute conn.resp_body =~ "BYTERANGE="

    [_, init_url] = Regex.run(~r/#EXT-X-MAP:URI="([^"]+)"/, conn.resp_body)
    [[media_url] | _rest] = Regex.scan(~r/^\/dvr_segment_part\?[^\n]+$/m, conn.resp_body)

    init_params = init_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    media_params = media_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()

    assert init_params["part"] == "init"
    assert init_params["cache"] == "live"
    assert media_params["part"] == "media"
    assert media_params["cache"] == "live"
    assert media_params["base_us"] == "0"
    assert media_params["frag_seq"] == "0"
    assert media_params["hls_session"] == "session-alpha1"

    first_path = Path.join([segments_root, camera_name, @first_relative])

    assert {:ok,
            %{
              init: %{offset: init_offset, length: init_length},
              media: %{length: media_length}
            }} = MP4SegmentInfo.for_file(first_path)

    fmp4 = File.read!(first_path)

    init_conn = conn(:get, init_url) |> Router.call([])

    assert init_conn.status == 200
    assert get_resp_header(init_conn, "cache-control") == ["no-cache"]
    assert init_conn.resp_body == binary_part(fmp4, init_offset, init_length)

    init_cached_conn = conn(:get, init_url) |> Router.call([])

    assert init_cached_conn.status == 200
    assert init_cached_conn.resp_body == init_conn.resp_body
    assert SegmentPartCache.stats().hits >= 1

    media_conn = conn(:get, media_url) |> Router.call([])

    assert media_conn.status == 200
    assert get_resp_header(media_conn, "cache-control") == ["no-cache"]
    assert byte_size(media_conn.resp_body) == media_length
  end

  test "keeps window-relative live fMP4 rewrite stable across sliding playlist updates", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    :sys.replace_state(Store, fn config -> %{config | live_window: 2} end)

    first_conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert first_conn.status == 200

    assert first_conn.resp_body =~ "/dvr/#{camera_name}/#{@first_hls_relative}"
    assert first_conn.resp_body =~ "/dvr/#{camera_name}/#{@second_hls_relative}"

    assert first_conn.resp_body =~
             "/dvr/#{camera_name}/#{@first_hls_relative}?base_us=0&frag_seq=0"

    assert first_conn.resp_body =~
             "/dvr/#{camera_name}/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    write_fmp4(segments_root, camera_name, @third_relative, 300)

    third_path = Path.join([segments_root, camera_name, @third_relative])

    SegmentIndex.segment_created(camera_name, third_path, %{
      relative: @third_relative,
      layout: :archive_fmp4,
      unix: @third_unix,
      unix_ms: @third_ms,
      hour_key: Path.dirname(@third_relative),
      duration: 4,
      duration_exact: true,
      fragment_count: 1,
      writer_committed: true
    })

    assert :ok = wait_for_latest_basename(camera_name, Path.basename(third_path))

    second_conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert second_conn.status == 200
    refute second_conn.resp_body =~ @first_hls_relative

    assert second_conn.resp_body =~ "/dvr/#{camera_name}/#{@second_hls_relative}"
    assert second_conn.resp_body =~ "/dvr/#{camera_name}/#{@third_hls_relative}"

    assert second_conn.resp_body =~
             "/dvr/#{camera_name}/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    assert second_conn.resp_body =~
             "/dvr/#{camera_name}/#{@third_hls_relative}?base_us=8000000&frag_seq=2"
  end

  test "serves failover health for local management requests", %{camera_name: camera_name} do
    conn = conn(:get, "/api/failover/streams/#{camera_name}/health") |> Router.call([])

    assert conn.status == 200
    body = Jason.decode!(conn.resp_body)

    assert body["streamName"] == camera_name
    assert body["role"] == "none"
    assert body["recordingState"] in ["stopped", "starting", "recording", "error"]
    assert body["liveState"] in ["online", "offline", "degraded"]
    assert is_binary(body["generation"])
  end

  test "persists failover repair ack ranges", %{camera_name: camera_name} do
    conn =
      conn(
        :post,
        "/api/failover/streams/#{camera_name}/repair-ack",
        Jason.encode!(%{ranges: [%{from: @first_unix, to: @second_unix}]})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert conn.status == 202
    body = Jason.decode!(conn.resp_body)

    assert body["streamName"] == camera_name
    assert body["status"] == "accepted"
    assert [%{"from" => @first_unix, "to" => @second_unix}] = body["acknowledgedRanges"]
  end

  test "manual backup start and stop require management auth" do
    ensure_failover_worker_started(SesameDvr.Failover.BackupTrigger)

    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)
    old_start_fun = Application.fetch_env(:sesame_dvr, :failover_backup_runtime_start_fun)
    old_stop_fun = Application.fetch_env(:sesame_dvr, :failover_backup_runtime_stop_fun)
    parent = self()

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
      restore_app_env(:failover_backup_runtime_start_fun, old_start_fun)
      restore_app_env(:failover_backup_runtime_stop_fun, old_stop_fun)
    end)

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    Application.put_env(:sesame_dvr, :failover_backup_runtime_start_fun, fn camera ->
      send(parent, {:manual_backup_start, camera.name})
      :ok
    end)

    Application.put_env(:sesame_dvr, :failover_backup_runtime_stop_fun, fn camera_name ->
      send(parent, {:manual_backup_stop, camera_name})
      :ok
    end)

    backup_name = "cam1-backup"
    add_backup_stream(backup_name)

    denied_conn =
      conn(:post, "/api/failover/streams/#{backup_name}/backup/start?token=viewer-token")
      |> Router.call([])

    assert denied_conn.status == 401

    start_conn =
      conn(:post, "/api/failover/streams/#{backup_name}/backup/start")
      |> put_req_header("x-management-token", "management-token")
      |> Router.call([])

    assert start_conn.status == 202

    assert %{"status" => "accepted", "result" => %{"state" => "recording_due_to_failover"}} =
             Jason.decode!(start_conn.resp_body)

    assert_receive {:manual_backup_start, ^backup_name}

    stop_conn =
      conn(:post, "/api/failover/streams/#{backup_name}/backup/stop")
      |> put_req_header("x-management-token", "management-token")
      |> Router.call([])

    assert stop_conn.status == 202

    assert %{"status" => "accepted", "result" => %{"state" => "standby"}} =
             Jason.decode!(stop_conn.resp_body)

    assert_receive {:manual_backup_stop, ^backup_name}
  end

  test "manual repair and cleanup endpoints require management auth", %{camera_name: camera_name} do
    ensure_failover_worker_started(SesameDvr.Failover.RepairWorker)
    ensure_failover_worker_started(SesameDvr.Failover.BackupCleanupWorker)

    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
    end)

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    denied_conn =
      conn(:post, "/api/failover/streams/#{camera_name}/repair/run?token=viewer-token")
      |> Router.call([])

    assert denied_conn.status == 401

    repair_conn =
      conn(:post, "/api/failover/streams/#{camera_name}/repair/run")
      |> put_req_header("x-management-token", "management-token")
      |> Router.call([])

    assert repair_conn.status == 202

    assert %{"status" => "accepted", "result" => %{"status" => "error"}} =
             Jason.decode!(repair_conn.resp_body)

    cleanup_conn =
      conn(:post, "/api/failover/streams/#{camera_name}/cleanup/run")
      |> put_req_header("x-management-token", "management-token")
      |> Router.call([])

    assert cleanup_conn.status == 202

    assert %{"status" => "accepted", "result" => %{"status" => "error"}} =
             Jason.decode!(cleanup_conn.resp_body)
  end

  test "serves fMP4 live playlist through a codec-aware master playlist when ffprobe cache is current",
       %{
         camera: camera,
         camera_name: camera_name,
         segments_root: segments_root
       } do
    put_current_ffprobe(camera)
    write_hvcc_init(segments_root, camera_name)

    conn =
      conn(:get, "/#{camera_name}/index.fmp4.m3u8?token=secret-token")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXT-X-STREAM-INF:"
    assert conn.resp_body =~ "AVERAGE-BANDWIDTH=2346000"
    assert conn.resp_body =~ "BANDWIDTH=3128000"
    assert conn.resp_body =~ "RESOLUTION=1920x1080"
    assert conn.resp_body =~ "FRAME-RATE=25.000"
    assert conn.resp_body =~ ~s(CODECS="hvc1.1.2.H150.90,mp4a.40.2")

    assert conn.resp_body =~
             ~r{/#{camera_name}/index\.fmp4\.m3u8\?media=1&hls_session=[A-Za-z0-9_-]+&token=secret-token}

    refute conn.resp_body =~ "#EXT-X-MAP"

    media_conn =
      conn(:get, "/#{camera_name}/index.fmp4.m3u8?media=1&token=secret-token")
      |> Router.call([])

    assert media_conn.status == 200
    refute media_conn.resp_body =~ "#EXT-X-STREAM-INF"

    assert media_conn.resp_body =~
             ~s(#EXT-X-MAP:URI="/dvr/#{camera_name}/#{@first_hls_relative}",BYTERANGE=)

    refute media_conn.resp_body =~
             ~s(#EXT-X-MAP:URI="/dvr/#{camera_name}/#{@second_hls_relative}",BYTERANGE=)

    assert media_conn.resp_body =~ "#EXT-X-BYTERANGE"

    assert media_conn.resp_body =~ "/dvr/#{camera_name}/#{@first_hls_relative}"
    assert media_conn.resp_body =~ "/dvr/#{camera_name}/#{@second_hls_relative}"

    assert media_conn.resp_body =~
             "/dvr/#{camera_name}/#{@first_hls_relative}?base_us=0&frag_seq=0"

    assert media_conn.resp_body =~
             "/dvr/#{camera_name}/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    alias_conn =
      conn(:get, "/#{camera_name}/live.m3u8?media=0&token=secret-token")
      |> Router.call([])

    assert alias_conn.status == 200
    assert alias_conn.resp_body =~ "#EXT-X-STREAM-INF:"

    assert alias_conn.resp_body =~
             ~r{/#{camera_name}/live\.m3u8\?media=1&hls_session=[A-Za-z0-9_-]+&token=secret-token}

    refute alias_conn.resp_body =~ "media=0"
  end

  test "serves independent multibitrate stream from canonical media playlists",
       %{
         camera: main_camera,
         camera_name: main_name,
         segments_root: segments_root
       } do
    sub_camera = %Camera{
      name: "cam1_sub",
      source: "rtsp://example.invalid/sub",
      auth_mode: "static",
      auth_token: "sub-secret"
    }

    group = %MultiBitrateStream{
      name: "cam1_auto",
      auth_mode: "static",
      auth_token: "group-secret",
      variants: [
        %MultiBitrateVariant{name: "main", stream_name: main_name, codecs: "avc1.640028"},
        %MultiBitrateVariant{
          name: "sub",
          stream_name: sub_camera.name,
          bandwidth: 700_000,
          resolution: "640x360"
        }
      ]
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [main_camera, sub_camera], multi_bitrate_streams: [group]}
    end)

    on_exit(fn -> FFprobeStore.clear(sub_camera.name) end)

    write_fmp4(segments_root, sub_camera.name, @first_relative, 300)
    sub_second = write_fmp4(segments_root, sub_camera.name, @second_relative, 400)
    start_supervised!({SegmentIndex, sub_camera}, id: {:segment_index, sub_camera.name})
    wait_for_entries(sub_camera.name, 2)

    put_current_ffprobe(main_camera)
    put_current_ffprobe(sub_camera)

    denied_conn = conn(:get, "/#{group.name}/index.m3u8") |> Router.call([])
    assert denied_conn.status == 403

    master_conn =
      conn(:get, "/#{group.name}/index.m3u8?token=group-secret")
      |> Router.call([])

    assert master_conn.status == 200
    assert master_conn.resp_body =~ "#EXT-X-STREAM-INF:"
    assert master_conn.resp_body =~ ~s(CODECS="avc1.640028,mp4a.40.2")

    assert master_conn.resp_body =~
             "/#{group.name}/index.m3u8?media=1&variant=main&anchor_ms=#{@first_ms}&token=group-secret"

    assert master_conn.resp_body =~
             "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}&token=group-secret"

    refute master_conn.resp_body =~ "/#{sub_camera.name}/index.m3u8"

    direct_sub_conn =
      conn(:get, "/#{sub_camera.name}/index.m3u8?media=1&token=group-secret")
      |> Router.call([])

    assert direct_sub_conn.status == 403

    sub_media_conn =
      conn(
        :get,
        "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}&token=group-secret"
      )
      |> Router.call([])

    assert sub_media_conn.status == 200
    refute sub_media_conn.resp_body =~ "#EXT-X-STREAM-INF"
    assert sub_media_conn.resp_body =~ "#EXT-X-MEDIA-SEQUENCE:0"

    assert sub_media_conn.resp_body =~
             "/#{group.name}/hls-segment/sub/#{@first_hls_relative}?base_us=0&frag_seq=0"

    assert sub_media_conn.resp_body =~
             "/#{group.name}/hls-segment/sub/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    refute sub_media_conn.resp_body =~ "?seq="
    refute sub_media_conn.resp_body =~ "&seq="

    refute sub_media_conn.resp_body =~ "/dvr/#{sub_camera.name}/#{@first_hls_relative}"
    refute sub_media_conn.resp_body =~ "/dvr/#{main_name}/#{@first_hls_relative}"
    assert sub_media_conn.resp_body =~ "#EXT-X-PROGRAM-DATE-TIME:2024-02-28T10:00:00.000Z"
    assert sub_media_conn.resp_body =~ "#EXT-X-PROGRAM-DATE-TIME:2024-02-28T10:00:04.000Z"

    segment_conn =
      conn(
        :get,
        "/#{group.name}/hls-segment/sub/#{@second_hls_relative}?base_us=4000000&frag_seq=1"
      )
      |> put_req_header(
        "range",
        "bytes=#{sub_second.init_length}-#{sub_second.init_length + sub_second.media_length - 1}"
      )
      |> Router.call([])

    assert segment_conn.status == 206
    assert get_resp_header(segment_conn, "content-type") == ["video/mp4"]
    assert get_resp_header(segment_conn, "content-encoding") == ["identity"]

    expected_base_decode_time = div(4_000_000 * 90_000, 1_000_000)
    assert segment_conn.resp_body =~ <<expected_base_decode_time::64>>
    refute segment_conn.resp_body =~ <<400::64>>
  end

  test "uses a common multibitrate live anchor across offset variants",
       %{
         camera: main_camera,
         camera_name: main_name,
         segments_root: segments_root
       } do
    sub_camera = %Camera{name: "cam1_late_sub", source: "rtsp://example.invalid/sub"}

    group = %MultiBitrateStream{
      name: "cam1_common_anchor",
      variants: [
        %MultiBitrateVariant{name: "main", stream_name: main_name, bandwidth: 1_400_000},
        %MultiBitrateVariant{name: "sub", stream_name: sub_camera.name, bandwidth: 700_000}
      ]
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [main_camera, sub_camera], multi_bitrate_streams: [group]}
    end)

    on_exit(fn -> FFprobeStore.clear(sub_camera.name) end)

    write_fmp4(segments_root, sub_camera.name, @second_relative, 400)
    write_fmp4(segments_root, sub_camera.name, @third_relative, 500)
    start_supervised!({SegmentIndex, sub_camera}, id: {:segment_index, sub_camera.name})
    wait_for_entries(sub_camera.name, 2)

    put_current_ffprobe(main_camera)
    put_current_ffprobe(sub_camera)

    master_conn = conn(:get, "/#{group.name}/index.m3u8") |> Router.call([])

    assert master_conn.status == 200

    assert master_conn.resp_body =~
             "/#{group.name}/index.m3u8?media=1&variant=main&anchor_ms=#{@first_ms}"

    assert master_conn.resp_body =~
             "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}"

    refute master_conn.resp_body =~ "variant=sub&anchor_ms=#{@second_ms}"

    sub_media_conn =
      conn(:get, "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}")
      |> Router.call([])

    assert sub_media_conn.status == 200

    assert sub_media_conn.resp_body =~
             "/#{group.name}/hls-segment/sub/#{@second_hls_relative}?base_us=4000000"

    refute sub_media_conn.resp_body =~ "/#{group.name}/hls-segment/sub/#{@first_hls_relative}"
  end

  test "keeps multibitrate proxy timestamps stable after the live window slides",
       %{
         camera: main_camera,
         camera_name: main_name,
         segments_root: segments_root
       } do
    sub_camera = %Camera{name: "cam1_anchor_sub", source: "rtsp://example.invalid/sub"}

    group = %MultiBitrateStream{
      name: "cam1_anchor_auto",
      variants: [
        %MultiBitrateVariant{name: "main", stream_name: main_name, bandwidth: 1_400_000},
        %MultiBitrateVariant{name: "sub", stream_name: sub_camera.name, bandwidth: 700_000}
      ]
    }

    :sys.replace_state(Store, fn config ->
      %{
        config
        | live_window: 2,
          cameras: [main_camera, sub_camera],
          multi_bitrate_streams: [group]
      }
    end)

    write_fmp4(segments_root, sub_camera.name, @first_relative, 300)
    write_fmp4(segments_root, sub_camera.name, @second_relative, 400)
    start_supervised!({SegmentIndex, sub_camera}, id: {:segment_index, sub_camera.name})
    wait_for_entries(sub_camera.name, 2)

    master_conn = conn(:get, "/#{group.name}/index.m3u8") |> Router.call([])

    assert master_conn.status == 200

    assert master_conn.resp_body =~
             "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}"

    write_fmp4(segments_root, main_name, @third_relative, 500)
    SegmentIndex.archive_changed(main_name, :test)
    wait_for_entries(main_name, 3)

    write_fmp4(segments_root, sub_camera.name, @third_relative, 600)
    SegmentIndex.archive_changed(sub_camera.name, :test)
    wait_for_entries(sub_camera.name, 3)

    media_conn =
      conn(:get, "/#{group.name}/index.m3u8?media=1&variant=sub&anchor_ms=#{@first_ms}")
      |> Router.call([])

    assert media_conn.status == 200
    assert media_conn.resp_body =~ "#EXT-X-MEDIA-SEQUENCE:1"
    refute media_conn.resp_body =~ "/#{group.name}/hls-segment/sub/#{@first_hls_relative}"

    assert media_conn.resp_body =~
             "/#{group.name}/hls-segment/sub/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    assert media_conn.resp_body =~
             "/#{group.name}/hls-segment/sub/#{@third_hls_relative}?base_us=8000000&frag_seq=2"
  end

  test "aligns multibitrate media playlists to the slowest variant live edge",
       %{
         camera: main_camera,
         camera_name: main_name,
         segments_root: segments_root
       } do
    sub_camera = %Camera{name: "cam1_slow_sub", source: "rtsp://example.invalid/sub"}

    group = %MultiBitrateStream{
      name: "cam1_synced",
      variants: [
        %MultiBitrateVariant{name: "main", stream_name: main_name, bandwidth: 1_400_000},
        %MultiBitrateVariant{name: "sub", stream_name: sub_camera.name, bandwidth: 700_000}
      ]
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [main_camera, sub_camera], multi_bitrate_streams: [group]}
    end)

    write_fmp4(segments_root, main_name, @third_relative, 500)
    SegmentIndex.archive_changed(main_name, :test)
    wait_for_entries(main_name, 3)

    write_fmp4(segments_root, sub_camera.name, @first_relative, 300)
    write_fmp4(segments_root, sub_camera.name, @second_relative, 400)
    start_supervised!({SegmentIndex, sub_camera}, id: {:segment_index, sub_camera.name})
    wait_for_entries(sub_camera.name, 2)

    main_media_conn =
      conn(:get, "/#{group.name}/index.m3u8?media=1&variant=main")
      |> Router.call([])

    assert main_media_conn.status == 200
    assert main_media_conn.resp_body =~ "/#{group.name}/hls-segment/main/#{@first_hls_relative}"
    assert main_media_conn.resp_body =~ "/#{group.name}/hls-segment/main/#{@second_hls_relative}"
    refute main_media_conn.resp_body =~ "/#{group.name}/hls-segment/main/#{@third_hls_relative}"
  end

  test "serves live-only static image top-level playlist as HLS master",
       %{camera_name: camera_name} do
    :sys.replace_state(Store, fn config ->
      cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | source: "/var/dvr/static-sources/#{camera_name}.jpg",
                source_type: "image",
                archive_enabled: false
            }

          camera ->
            camera
        end)

      %{config | cameras: cameras}
    end)

    conn =
      conn(:get, "/#{camera_name}/index.m3u8?token=secret-token")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXT-X-STREAM-INF:BANDWIDTH=400000,CODECS=\"avc1.42e01f\""
    assert conn.resp_body =~ "/#{camera_name}/index.m3u8?media=1&hls_session="
  end

  test "serves live-only static image media playlist with synthetic segment URLs",
       %{camera_name: camera_name} do
    :sys.replace_state(Store, fn config ->
      cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | source: "/var/dvr/static-sources/#{camera_name}.jpg",
                source_type: "image",
                archive_enabled: false
            }

          camera ->
            camera
        end)

      %{config | cameras: cameras}
    end)

    conn =
      conn(:get, "/#{camera_name}/index.m3u8?media=1&hls_session=static123&token=secret-token")
      |> Router.call([])

    assert conn.status == 200
    refute conn.resp_body =~ "#EXT-X-STREAM-INF"

    assert conn.resp_body =~
             ~r/#EXT-X-TARGETDURATION:4\n#EXT-X-INDEPENDENT-SEGMENTS\n#EXT-X-START:TIME-OFFSET=-4\.000,PRECISE=YES\n#EXT-X-MEDIA-SEQUENCE:/

    assert conn.resp_body =~ "/#{camera_name}/static-live/"
    assert conn.resp_body =~ "dur_ms=4000"
    assert conn.resp_body =~ "base_us="
    assert conn.resp_body =~ "frag_seq="
    assert conn.resp_body =~ "hls_session="
  end

  test "serves synthetic fMP4 segment for live-only static image", %{
    camera_name: camera_name
  } do
    source = "/var/dvr/static-sources/#{camera_name}.jpg"

    :sys.replace_state(Store, fn config ->
      cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{camera | source: source, source_type: "image", archive_enabled: false}

          camera ->
            camera
        end)

      %{config | cameras: cameras}
    end)

    old_fun = Application.fetch_env(:sesame_dvr, :static_image_fmp4_segment_fun)

    Application.put_env(:sesame_dvr, :static_image_fmp4_segment_fun, fn ^camera_name,
                                                                        ^source,
                                                                        4.0,
                                                                        0,
                                                                        0 ->
      {:ok, "static-mp4"}
    end)

    on_exit(fn -> restore_app_env(:static_image_fmp4_segment_fun, old_fun) end)

    conn =
      conn(:get, "/#{camera_name}/static-live/0.fmp4?dur_ms=4000&base_us=0&frag_seq=0")
      |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["video/mp4; charset=utf-8"]
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
    assert conn.resp_body == "static-mp4"
  end

  test "adds CORS headers to playback media responses", %{camera_name: camera_name} do
    conn =
      conn(:get, "/#{camera_name}/index.fmp4.m3u8")
      |> put_req_header("origin", "https://video.freedom1.ru")
      |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "access-control-allow-origin") == ["*"]

    assert get_resp_header(conn, "access-control-allow-methods") == [
             "GET, HEAD, POST, PATCH, DELETE, OPTIONS"
           ]

    assert get_resp_header(conn, "access-control-expose-headers") == [
             "accept-ranges, cache-control, content-length, content-range, content-type, location"
           ]

    refute conn.resp_body =~ "#EXT-X-STREAM-INF"

    segment_conn =
      conn(:get, "/dvr/#{camera_name}/#{@first_relative}")
      |> put_req_header("origin", "https://video.freedom1.ru")
      |> Router.call([])

    assert segment_conn.status == 200
    assert get_resp_header(segment_conn, "access-control-allow-origin") == ["*"]
  end

  test "answers playback CORS preflight without opening management API", %{
    camera_name: camera_name
  } do
    preflight_conn =
      conn(:options, "/#{camera_name}/index.fmp4.m3u8")
      |> put_req_header("origin", "https://video.freedom1.ru")
      |> put_req_header("access-control-request-method", "GET")
      |> Router.call([])

    assert preflight_conn.status == 204
    assert get_resp_header(preflight_conn, "access-control-allow-origin") == ["*"]

    assert get_resp_header(preflight_conn, "access-control-allow-headers") == [
             "accept, authorization, content-type, origin, range, x-management-token"
           ]

    api_conn =
      conn(:options, "/api/streams")
      |> put_req_header("origin", "https://video.freedom1.ru")
      |> Router.call([])

    refute get_resp_header(api_conn, "access-control-allow-origin") == ["*"]
  end

  test "checks static auth on HLS playlist without adding token to segment urls", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{camera | auth_mode: "static", auth_token: "secret-token"}

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])
    assert denied_conn.status == 403

    allowed_conn = conn(:get, "/#{camera_name}/live.m3u8?token=secret-token") |> Router.call([])
    assert allowed_conn.status == 200
    assert allowed_conn.resp_body =~ "/dvr/#{camera_name}/#{@first_hls_relative}"
    refute allowed_conn.resp_body =~ "token=secret-token"

    segment_body = File.read!(Path.join([segments_root, camera_name, @first_relative]))

    segment_conn =
      conn(:get, "/dvr/#{camera_name}/#{@first_relative}")
      |> Router.call([])

    assert segment_conn.status == 200
    assert segment_conn.resp_body == segment_body

    range_conn =
      conn(:get, "/dvr/#{camera_name}/#{@first_relative}")
      |> put_req_header("range", "bytes=0-2")
      |> Router.call([])

    assert range_conn.status == 206
    assert range_conn.resp_body == binary_part(segment_body, 0, 3)
    assert get_resp_header(range_conn, "accept-ranges") == ["bytes"]

    assert get_resp_header(range_conn, "content-range") == [
             "bytes 0-2/#{byte_size(segment_body)}"
           ]
  end

  test "admin session bypasses auth backend on HLS playlists", %{camera_name: camera_name} do
    password_hash = AdminPassword.hash_password("admin-secret")

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | auth_mode: "authBackend"}
          camera -> camera
        end)

      %{
        config
        | admin_ui_password_hash: password_hash,
          auth_backend_url: nil,
          cameras: updated_cameras
      }
    end)

    denied_conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])
    assert denied_conn.status == 403

    session_token = AdminPassword.issue_session_token(password_hash)

    allowed_conn =
      conn(:get, "/#{camera_name}/live.m3u8")
      |> put_req_header("cookie", "#{AdminPassword.cookie_name()}=#{session_token}")
      |> Router.call([])

    assert allowed_conn.status == 200
    assert allowed_conn.resp_body =~ "#EXTM3U"
  end

  test "serves volume-addressed DVR media through ArchiveStorage", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume_root = Path.join(dvr_root, "volume-a")
    relative = "2026/05/09/19/1778353200000.fmp4"
    full_path = Path.join([volume_root, "segments", camera_name, relative])
    File.mkdir_p!(Path.dirname(full_path))
    File.write!(full_path, "volume-segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [
              %Volume{id: "archive-a", root: volume_root},
              %Volume{id: "archive-off", root: Path.join(dvr_root, "disabled"), enabled: false}
            ],
            write_policy: %WritePolicy{type: "single", volume_id: "archive-a"}
          }
      }
    end)

    conn =
      conn(:get, "/dvr/v/archive-a/#{camera_name}/#{relative}")
      |> put_req_header("origin", "https://video.freedom1.ru")
      |> put_req_header("range", "bytes=0-5")
      |> Router.call([])

    assert conn.status == 206
    assert conn.resp_body == "volume"
    assert get_resp_header(conn, "content-type") == ["video/mp4"]
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
    assert get_resp_header(conn, "content-range") == ["bytes 0-5/14"]
    assert get_resp_header(conn, "cache-control") == ["public, max-age=31536000, immutable"]
    assert get_resp_header(conn, "access-control-allow-origin") == ["*"]

    alias_conn =
      conn(:get, "/dvr/v/archive-a/#{camera_name}/2026/05/09/19/1778353200000.m4s")
      |> put_req_header("range", "bytes=7-13")
      |> Router.call([])

    assert alias_conn.status == 404

    disabled_conn =
      conn(:get, "/dvr/v/archive-off/#{camera_name}/#{relative}")
      |> Router.call([])

    assert disabled_conn.status == 404
  end

  test "rejects traversal in volume-addressed DVR media", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume_root = Path.join(dvr_root, "volume-a")
    outside_path = Path.join(dvr_root, "outside.fmp4")
    File.write!(outside_path, "secret")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [%Volume{id: "archive-a", root: volume_root}],
            write_policy: %WritePolicy{type: "single", volume_id: "archive-a"}
          }
      }
    end)

    conn =
      conn(:get, "/dvr/v/archive-a/#{camera_name}/../../outside.fmp4")
      |> Router.call([])

    assert conn.status == 404
  end

  test "checks static auth on native WHEP", %{
    camera_name: camera_name
  } do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{camera | auth_mode: "static", auth_token: "secret-token"}

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert denied_conn.status == 403

    allowed_conn =
      conn(:post, "/#{camera_name}/whep/?token=secret-token", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert allowed_conn.status in [400, 503]
    refute allowed_conn.resp_body =~ "SRS"
  end

  test "WHEP fails closed when video codec metadata is unavailable", %{camera_name: camera_name} do
    conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 503
    assert conn.resp_body == "WHEP codec metadata unavailable"
  end

  test "WHEP rejects unsupported video codec before native offer", %{camera: camera} do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "ok",
      streams: [
        %{"codec_type" => "video", "codec_name" => "vp9"},
        %{"codec_type" => "audio", "codec_name" => "aac"}
      ]
    })

    conn =
      conn(:post, "/#{camera.name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 415
    assert conn.resp_body == "Unsupported WHEP video codec: vp9"
  end

  test "license gate blocks WHEP and MP4 export after lease grace expires", %{
    camera_name: camera_name
  } do
    configure_license_guard!(
      ["protected", "webrtc", "archive"],
      lease: %{features: ["protected", "webrtc", "archive"], valid_until: "2026-04-28T10:30:00Z"},
      grace_period_seconds: 3_600
    )

    whep_conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert whep_conn.status == 403
    assert whep_conn.resp_body =~ "lease_expired"
    first_unix = @first_unix

    export_conn =
      conn(:get, "/#{camera_name}/archive-#{first_unix}-4.mp4")
      |> Router.call([])

    assert export_conn.status == 403
    assert export_conn.resp_body =~ "lease_expired"
  end

  test "license gate blocks disabled WHEP feature", %{camera_name: camera_name} do
    configure_license_guard!(["protected", "archive"])

    conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 403
    assert conn.resp_body =~ "feature_disabled"
  end

  test "license gate blocks disabled ONVIF feature" do
    configure_license_guard!(["protected", "archive"])

    conn =
      conn(:get, "/api/onvif/devices")
      |> Router.call([])

    assert conn.status == 403
    assert conn.resp_body =~ "feature_disabled"
  end

  test "license gate blocks disabled failover feature", %{camera_name: camera_name} do
    configure_license_guard!(["protected", "archive"])

    health_conn =
      conn(:get, "/api/failover/streams/#{camera_name}/health")
      |> Router.call([])

    assert health_conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "dvr_failover"} =
             Jason.decode!(health_conn.resp_body)

    resources_conn =
      conn(:get, "/api/failover/nodes/local/resources")
      |> Router.call([])

    assert resources_conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "dvr_failover"} =
             Jason.decode!(resources_conn.resp_body)
  end

  test "license gate blocks failover stream configuration" do
    configure_license_guard!(["protected", "archive"])

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "cam1-backup",
          "source" => "rtsp://example.invalid/cam1-backup",
          "enabled" => false,
          "failover" => %{
            "mode" => "backup",
            "peerUrl" =>
              "https://master.example.invalid/api/failover/streams/cam1?token=viewer-token"
          }
        })
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "dvr_failover"} =
             Jason.decode!(conn.resp_body)
  end

  test "maps native WHEP license rejection to a license response", %{
    camera: camera,
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "webrtc"])
    put_current_ffprobe(camera)
    old_offer_fun = Application.fetch_env(:sesame_dvr, :webrtc_whep_offer_fun)

    Application.put_env(:sesame_dvr, :webrtc_whep_offer_fun, fn ^camera_name,
                                                                "bad",
                                                                _video_codec,
                                                                _audio_codec ->
      {:error, "feature_disabled:webrtc_whep,webrtc"}
    end)

    on_exit(fn -> restore_app_env(:webrtc_whep_offer_fun, old_offer_fun) end)

    conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 403
    assert conn.resp_body == "License blocked: feature_disabled"
  end

  test "WHEP uses runtime codec metadata from push ingest pull source", %{
    camera: camera,
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "webrtc"])
    stream_name = "#{camera_name}-push"

    push_camera = %{
      camera
      | source: "push://#{stream_name}",
        source_type: "push",
        push: %Push{transport: "rtmp", stream_name: stream_name}
    }

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [push_camera],
          whep_external_base_url: "https://whep.example.test/dvr/",
          webrtc_udp_port_range: {40_000, 40_100}
      }
    end)

    assert :stored =
             FFprobeStore.put_runtime_metadata(camera_name, PushEndpoint.pull_url(stream_name), %{
               streams: [%{"codec_type" => "video", "codec_name" => "h264"}],
               format: %{}
             })

    old_offer_fun = Application.fetch_env(:sesame_dvr, :webrtc_whep_offer_fun)

    Application.put_env(:sesame_dvr, :webrtc_whep_offer_fun, fn ^camera_name,
                                                                "offer",
                                                                "h264",
                                                                "none",
                                                                {40_000, 40_100} ->
      {:ok, %{session_id: "rtc-push-test", answer_sdp: "answer"}}
    end)

    on_exit(fn -> restore_app_env(:webrtc_whep_offer_fun, old_offer_fun) end)

    conn =
      conn(:post, "/#{camera_name}/whep/", "offer")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 201
    assert conn.resp_body == "answer"

    assert get_resp_header(conn, "location") == [
             "https://whep.example.test/dvr/#{camera_name}/whep/rtc-push-test"
           ]
  end

  test "WHEP uses static image offer path without ffprobe metadata", %{
    camera: camera,
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "webrtc"])
    source = "/var/dvr/static-sources/#{camera_name}.jpg"

    static_camera = %{
      camera
      | source: source,
        source_type: "image",
        archive_enabled: false
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [static_camera], webrtc_udp_port_range: {40_000, 40_100}}
    end)

    old_offer_fun = Application.fetch_env(:sesame_dvr, :webrtc_static_image_whep_offer_fun)

    Application.put_env(:sesame_dvr, :webrtc_static_image_whep_offer_fun, fn ^camera_name,
                                                                             ^source,
                                                                             "offer",
                                                                             {40_000, 40_100} ->
      {:ok, %{session_id: "rtc-static-test", answer_sdp: "answer"}}
    end)

    on_exit(fn -> restore_app_env(:webrtc_static_image_whep_offer_fun, old_offer_fun) end)

    conn =
      conn(:post, "/#{camera_name}/whep/", "offer")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert conn.status == 201
    assert conn.resp_body == "answer"
  end

  test "WHEP accepts trickled ICE candidate SDP fragments", %{camera_name: camera_name} do
    configure_license_guard!(["protected", "webrtc"])
    parent = self()
    old_add_fun = Application.fetch_env(:sesame_dvr, :webrtc_add_ice_candidate_fun)

    Application.put_env(:sesame_dvr, :webrtc_add_ice_candidate_fun, fn ^camera_name,
                                                                       "rtc-test",
                                                                       candidate,
                                                                       opts ->
      send(parent, {:ice_candidate, candidate, opts})
      :ok
    end)

    on_exit(fn -> restore_app_env(:webrtc_add_ice_candidate_fun, old_add_fun) end)

    body = """
    m=video 9 UDP/TLS/RTP/SAVPF 96
    a=mid:0
    a=ice-ufrag:ufrag-test
    a=candidate:1 1 UDP 2122260223 192.0.2.10 54321 typ host
    """

    conn =
      conn(:patch, "/#{camera_name}/whep/rtc-test", body)
      |> put_req_header("content-type", "application/trickle-ice-sdpfrag")
      |> Router.call([])

    assert conn.status == 204

    assert_receive {:ice_candidate, "candidate:1 1 UDP 2122260223 192.0.2.10 54321 typ host",
                    opts}

    assert opts[:sdp_mid] == "0"
    assert opts[:sdp_mline_index] == 0
    assert opts[:username_fragment] == "ufrag-test"
  end

  test "WHEP accepts trickled end-of-candidates markers", %{camera_name: camera_name} do
    configure_license_guard!(["protected", "webrtc"])
    parent = self()
    old_add_fun = Application.fetch_env(:sesame_dvr, :webrtc_add_ice_candidate_fun)

    Application.put_env(:sesame_dvr, :webrtc_add_ice_candidate_fun, fn ^camera_name,
                                                                       "rtc-test",
                                                                       candidate,
                                                                       opts ->
      send(parent, {:ice_candidate, candidate, opts})
      :ok
    end)

    on_exit(fn -> restore_app_env(:webrtc_add_ice_candidate_fun, old_add_fun) end)

    conn =
      conn(:patch, "/#{camera_name}/whep/rtc-test", "a=end-of-candidates\n")
      |> put_req_header("content-type", "application/trickle-ice-sdpfrag")
      |> Router.call([])

    assert conn.status == 204
    assert_receive {:ice_candidate, "", []}
  end

  test "valid lease feature override allows archive playlist but blocks WHEP", %{
    camera_name: camera_name
  } do
    configure_license_guard!(
      ["protected", "webrtc", "archive"],
      lease: %{features: ["protected", "archive"], valid_until: "2026-04-28T13:00:00Z"}
    )

    whep_conn =
      conn(:post, "/#{camera_name}/whep/", "bad")
      |> put_req_header("content-type", "application/sdp")
      |> Router.call([])

    assert whep_conn.status == 403
    assert whep_conn.resp_body =~ "feature_disabled"
    first_unix = @first_unix

    playlist_conn =
      conn(:get, "/#{camera_name}/index-#{first_unix}-4.fmp4.m3u8")
      |> Router.call([])

    assert playlist_conn.status == 200
    assert playlist_conn.resp_body =~ "#EXTM3U"
  end

  test "bootstrap offline license works without lease", %{camera_name: camera_name} do
    configure_license_guard!(["protected", "hls_playlist"], lease: :none)

    conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXTM3U"
  end

  test "client user limit counts IP and user-agent instead of raw HLS requests", %{
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "hls_playlist"],
      lease: :none,
      limits: %{"maxClientUsers" => 1}
    )

    first_conn =
      conn(:get, "/#{camera_name}/live.m3u8")
      |> put_req_header("x-forwarded-for", "198.51.100.10")
      |> put_req_header("user-agent", "same-browser")
      |> Router.call([])

    assert first_conn.status == 200

    same_client_segment_conn =
      conn(:get, "/dvr/#{camera_name}/#{@first_relative}")
      |> put_req_header("x-forwarded-for", "198.51.100.10")
      |> put_req_header("user-agent", "same-browser")
      |> Router.call([])

    assert same_client_segment_conn.status == 200

    same_client_playlist_conn =
      conn(:get, "/#{camera_name}/live.m3u8")
      |> put_req_header("x-forwarded-for", "198.51.100.10")
      |> put_req_header("user-agent", "same-browser")
      |> Router.call([])

    assert same_client_playlist_conn.status == 200

    other_client_conn =
      conn(:get, "/#{camera_name}/live.m3u8")
      |> put_req_header("x-forwarded-for", "198.51.100.11")
      |> put_req_header("user-agent", "same-browser")
      |> Router.call([])

    assert other_client_conn.status == 403
    assert other_client_conn.resp_body == "License blocked: max_client_users_exceeded"
  end

  test "protected runtime does not use Elixir fallback for live playlist", %{
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "hls_playlist"], lease: :none)

    with_protected_version(fn ->
      clear_segment_index_native_resource(camera_name)

      conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

      assert conn.status == 500
      assert conn.resp_body == "License blocked: segment_index_native_live_playlist_unavailable"
    end)
  end

  test "protected runtime does not use Elixir fallback for archive playlist", %{
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "hls_playlist"], lease: :none)
    first_unix = @first_unix

    with_protected_version(fn ->
      clear_segment_index_native_resource(camera_name)

      conn =
        conn(:get, "/#{camera_name}/index-#{first_unix}-4.fmp4.m3u8?media=1")
        |> Router.call([])

      assert conn.status == 500

      assert conn.resp_body ==
               "License blocked: segment_index_native_archive_playlist_unavailable"
    end)
  end

  test "license gate blocks HLS playlist when neither hls_playlist nor archive is enabled", %{
    camera_name: camera_name
  } do
    configure_license_guard!(["protected", "webrtc"])

    conn = conn(:get, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert conn.status == 403
    assert conn.resp_body =~ "feature_disabled"
  end

  test "does not serve ffmpeg ingest staging files", %{segments_root: segments_root} do
    staging_path = Path.join([segments_root, "_ingest", "cam1", "2024", "02", "28", "10"])
    File.mkdir_p!(staging_path)
    File.write!(Path.join(staging_path, "#{@first_ms}.fmp4"), "transient")

    conn =
      conn(:get, "/dvr/_ingest/cam1/#{@first_relative}")
      |> Router.call([])

    assert conn.status == 404
  end

  test "rewrites DVR fMP4 media byte-ranges when live HLS timeline params are present", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    path = Path.join([segments_root, camera_name, @first_relative])

    assert {:ok, %{init: %{length: init_length}, media: %{length: media_length}}} =
             MP4SegmentInfo.for_file(path)

    conn =
      conn(
        :get,
        "/dvr/#{camera_name}/#{@first_hls_relative}?base_us=4000000&frag_seq=7"
      )
      |> put_req_header("range", "bytes=#{init_length}-#{init_length + media_length - 1}")
      |> Router.call([])

    assert conn.status == 206

    assert get_resp_header(conn, "content-range") == [
             "bytes #{init_length}-#{init_length + media_length - 1}/#{init_length + media_length}"
           ]

    assert conn.resp_body =~ "mfhd" <> <<0, 0, 0, 0, 7::32>>
    assert conn.resp_body =~ "tfdt" <> <<1, 0, 0, 0, 360_000::64>>
  end

  test "returns observed HLS client sessions", %{camera_name: camera_name} do
    conn(:get, "/#{camera_name}/live.m3u8")
    |> put_req_header("user-agent", "hls-test-client")
    |> Router.call([])

    conn = conn(:get, "/api/sessions") |> Router.call([])

    assert conn.status == 200

    assert %{
             "hls" => %{
               "activeTtlSeconds" => active_ttl_seconds,
               "sessions" => [
                 %{
                   "protocol" => "hls",
                   "ip" => "127.0.0.1",
                   "stream" => ^camera_name,
                   "userAgent" => "hls-test-client",
                   "types" => ["live-playlist"],
                   "requests" => 1
                 }
               ]
             },
             "playbackClients" => %{
               "hls" => 1,
               "identity" => "ip_user_agent",
               "total" => 1,
               "webrtc" => 0
             },
             "webrtc" => %{"sessions" => []}
           } = Jason.decode!(conn.resp_body)

    assert active_ttl_seconds > 0
  end

  test "serves head for live playlist", %{camera_name: camera_name} do
    conn = conn(:head, "/#{camera_name}/live.m3u8") |> Router.call([])

    assert conn.status == 200

    assert get_resp_header(conn, "content-type") == [
             "application/vnd.apple.mpegurl; charset=utf-8"
           ]
  end

  test "returns recording ranges json", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/recording_status.json") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "cache-control") == ["no-store"]

    assert [%{"stream" => ^camera_name, "ranges" => [%{"from" => _, "duration" => duration}]}] =
             Jason.decode!(conn.resp_body)

    assert is_integer(duration)
  end

  test "checks static auth on recording ranges json", %{camera_name: camera_name} do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{camera | auth_mode: "static", auth_token: "secret-token"}

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/#{camera_name}/recording_status.json") |> Router.call([])
    assert denied_conn.status == 403

    allowed_conn =
      conn(:get, "/#{camera_name}/recording_status.json?token=secret-token") |> Router.call([])

    assert allowed_conn.status == 200
  end

  test "failover health accepts the camera playback token from peer url", %{
    camera_name: camera_name
  } do
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
    end)

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | auth_mode: "static",
                auth_token: "viewer-token",
                failover: %Camera.Failover{mode: "master"}
            }

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/api/failover/streams/#{camera_name}/health") |> Router.call([])
    assert denied_conn.status == 401

    playback_token_conn =
      conn(:get, "/api/failover/streams/#{camera_name}/health?token=viewer-token")
      |> Router.call([])

    assert playback_token_conn.status == 200
  end

  test "failover segment manifest accepts the camera playback token from peer url", %{
    camera_name: camera_name
  } do
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
    end)

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | auth_mode: "static",
                auth_token: "viewer-token",
                failover: %Camera.Failover{mode: "master"}
            }

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    path = "/api/failover/streams/#{camera_name}/segments?from=#{@first_unix}&to=#{@third_unix}"

    denied_conn = conn(:get, path) |> Router.call([])
    assert denied_conn.status == 401

    allowed_conn = conn(:get, path <> "&token=viewer-token") |> Router.call([])
    assert allowed_conn.status == 200

    assert %{
             "streamName" => ^camera_name,
             "from" => @first_unix,
             "to" => @third_unix,
             "segments" => [
               %{
                 "unix" => @first_unix,
                 "relative" => @first_relative,
                 "mediaUrl" => first_media_url,
                 "sizeBytes" => first_size
               },
               %{
                 "unix" => @second_unix,
                 "relative" => @second_relative,
                 "mediaUrl" => second_media_url
               }
               | _
             ]
           } = Jason.decode!(allowed_conn.resp_body)

    assert first_media_url == "/dvr/#{camera_name}/#{@first_hls_relative}"
    assert second_media_url == "/dvr/#{camera_name}/#{@second_hls_relative}"
    assert is_integer(first_size)
    assert first_size > 0

    assert Enum.any?(FFmpegLogStore.list(camera_name, 10), fn entry ->
             Map.get(entry, :event) == "failover_repair_started" and
               Map.get(entry, :role) == "backup" and
               Map.get(entry, :remoteSegments) == 2
           end)
  end

  test "failover repair ack accepts the camera playback token from peer url", %{
    camera_name: camera_name
  } do
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
    end)

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | auth_mode: "static",
                auth_token: "viewer-token",
                failover: %Camera.Failover{mode: "backup"}
            }

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    payload = Jason.encode!(%{ranges: [%{from: @first_unix, to: @second_unix}]})
    path = "/api/failover/streams/#{camera_name}/repair-ack"

    denied_conn =
      conn(:post, path, payload)
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert denied_conn.status == 401

    allowed_conn =
      conn(:post, path <> "?token=viewer-token", payload)
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert allowed_conn.status == 202

    assert %{
             "streamName" => ^camera_name,
             "status" => "accepted",
             "acknowledgedRanges" => [%{"from" => @first_unix, "to" => @second_unix}]
           } = Jason.decode!(allowed_conn.resp_body)

    logs = FFmpegLogStore.list(camera_name, 10)

    assert Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_completed"))
    assert Enum.any?(logs, &(Map.get(&1, :event) == "failover_repair_delete_requested"))
  end

  test "returns failover local node resources" do
    conn = conn(:get, "/api/failover/nodes/local/resources") |> Router.call([])

    assert conn.status == 200

    assert %{"node" => %{"nodeId" => node_id, "storageWritableBytes" => writable_bytes}} =
             Jason.decode!(conn.resp_body)

    assert is_binary(node_id)
    assert is_integer(writable_bytes)
  end

  test "returns failover placement dry-run plan and applies matching local patches" do
    payload = %{
      nodes: [
        %{nodeId: "node-a", physicalHost: "host-a", storageWritableBytes: 20_000_000},
        %{nodeId: "node-b", physicalHost: "host-b", storageWritableBytes: 20_000_000}
      ],
      streams: [
        %{
          streamName: "cam1",
          masterNodeId: "node-a",
          bitrateBytesPerSec: 100_000,
          maxCoveredDowntimeSec: 60,
          safetyFactor: 1.0
        }
      ]
    }

    plan_conn =
      conn(:post, "/api/failover/placement/plan", Jason.encode!(payload))
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert plan_conn.status == 200
    plan = Jason.decode!(plan_conn.resp_body)
    assert [%{"streamName" => "cam1", "backupNodeId" => "node-b"}] = plan["assignments"]

    apply_conn =
      conn(
        :post,
        "/api/failover/placement/apply",
        Jason.encode!(%{
          targetNodeId: "node-a",
          dryRun: true,
          patches: [
            %{
              nodeId: "node-a",
              operation: "updateStream",
              streamName: "cam1",
              patch: %{failover: %{mode: "master"}}
            },
            %{
              nodeId: "node-b",
              operation: "updateStream",
              streamName: "cam1-backup",
              patch: %{failover: %{mode: "backup"}}
            }
          ]
        })
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert apply_conn.status == 202

    assert %{"applied" => 1, "skipped" => 1, "failed" => 0} =
             Jason.decode!(apply_conn.resp_body)
  end

  test "management token from peer url does not bypass archive playback auth", %{
    camera_name: camera_name
  } do
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:management_token, old_management_token)
    end)

    Application.put_env(:sesame_dvr, :management_token, "service-token")

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{
              camera
              | auth_mode: "static",
                auth_token: "viewer-token",
                failover: %Camera.Failover{mode: "master"}
            }

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    conn =
      conn(:get, "/#{camera_name}/recording_status.json?token=service-token") |> Router.call([])

    assert conn.status == 403
  end

  test "returns timeline ranges json for player without changing recording_status shape", %{
    camera_name: camera_name
  } do
    conn = conn(:get, "/#{camera_name}/timeline_ranges.json?bucket=60") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "cache-control") == ["no-store"]

    assert %{
             "stream" => ^camera_name,
             "archiveStart" => archive_start,
             "archiveEnd" => archive_end,
             "bucketSeconds" => 60,
             "ranges" => [%{"from" => range_from, "duration" => duration}]
           } = Jason.decode!(conn.resp_body)

    assert is_integer(archive_start)
    assert is_integer(archive_end)
    assert is_integer(range_from)
    assert is_integer(duration)
    assert archive_end > archive_start
  end

  test "auth backend archive capability hides timeline ranges", %{camera_name: camera_name} do
    url = start_auth_backend_response(~s({"allowed_dvr_ranges":[]}))

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | auth_mode: "authBackend"}
          camera -> camera
        end)

      %{config | auth_backend_url: url, cameras: updated_cameras}
    end)

    conn = conn(:get, "/#{camera_name}/timeline_ranges.json?token=user-token") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveEnabled" => false,
             "ranges" => [],
             "archiveStart" => nil,
             "archiveEnd" => nil
           } = Jason.decode!(conn.resp_body)
  end

  test "timeline ranges visually merge segment boundary micro gaps", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/06/23/11"
    first_ms = DateTime.to_unix(~U[2026-06-23 11:17:27Z], :millisecond)
    second_ms = first_ms + 11_000
    unix = div(first_ms, 1_000)
    second_unix = div(second_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment")
    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert {:ok, %{segments: [_first, _second]}} =
             HourIndex.ensure(camera_name, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: config.segment_duration,
               force_hour_index_rebuild: true
             )

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    CatalogReader.clear_cache()
    CameraIndexCache.clear()
    RecordingStatusCache.clear()

    timeline_conn =
      conn(:get, "/#{camera_name}/timeline_ranges.json?from=#{unix}&to=#{unix + 30}&bucket=1")
      |> Router.call([])

    assert timeline_conn.status == 200

    assert %{
             "ranges" => [%{"from" => ^unix, "duration" => 15}],
             "bucketSeconds" => 1
           } = Jason.decode!(timeline_conn.resp_body)

    recording_conn =
      conn(:get, "/#{camera_name}/recording_status.json?from=#{unix}&to=#{unix + 30}")
      |> Router.call([])

    assert recording_conn.status == 200

    assert [
             %{
               "ranges" => [
                 %{"from" => ^unix, "duration" => 4},
                 %{"from" => ^second_unix, "duration" => 4}
               ]
             }
           ] = Jason.decode!(recording_conn.resp_body)
  end

  test "storage timeline ranges use camera index without loading per-hour indexes", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    unix = div(unix_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])

    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          },
          preview_jpeg_enabled: true,
          preview_mp4_cache_enabled: true
      }
    end)

    config = Store.get()

    assert %{status: "ok"} =
             CatalogAudit.audit(config,
               status_snapshot: %{volumes: [%{id: volume.id, online: true, writable: true}]}
             )

    assert SesameDvr.Storage.HourIndex.paths(hour_path) != []
    Enum.each(SesameDvr.Storage.HourIndex.paths(hour_path), &File.rm!/1)
    assert SesameDvr.Storage.HourIndex.paths(hour_path) == []
    CatalogReader.clear_cache()

    conn = conn(:get, "/#{camera_name}/timeline_ranges.json") |> Router.call([])

    assert conn.status == 200

    assert %{
             "stream" => ^camera_name,
             "ranges" => [%{"from" => ^unix, "duration" => 4}],
             "archiveStart" => ^unix,
             "archiveEnd" => archive_end
           } = Jason.decode!(conn.resp_body)

    assert archive_end == unix + 4
  end

  test "recording status cache keeps request cache until TTL after camera index changes", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    unix = div(first_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [%{from: ^unix, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    assert %{
             cacheEntries: 1,
             watchedCameras: 1,
             syncBuilds: 1,
             syncBuildMsLast: first_build_ms,
             syncBuildMsMin: min_build_ms,
             syncBuildMsAvg: avg_build_ms,
             syncBuildMsMax: max_build_ms
           } = RecordingStatusCache.stats()

    assert is_integer(first_build_ms) and first_build_ms >= 0
    assert is_integer(min_build_ms) and min_build_ms >= 0
    assert is_number(avg_build_ms) and avg_build_ms >= min_build_ms
    assert is_integer(max_build_ms) and max_build_ms >= avg_build_ms

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment")

    assert {:ok, _hour_index} =
             HourIndex.ensure(camera_name, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: config.segment_duration,
               force_hour_index_rebuild: true
             )

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)
    assert %{pending: 0} = RecordingStatusCache.stats()

    assert [%{from: ^unix, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    assert %{syncBuilds: 1} = RecordingStatusCache.stats()

    Process.sleep(2)

    assert [%{from: ^unix, duration: 8}] =
             RecordingStatusCache.ranges(config, camera_name,
               status_snapshot: status_snapshot,
               recording_status_cache_ttl_ms: 1
             )

    assert %{syncBuilds: 2, syncBuildMsTotal: total_build_ms} = RecordingStatusCache.stats()
    assert is_integer(total_build_ms) and total_build_ms >= first_build_ms
  end

  test "recording status overlays actual hour cache before cidx catches up", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    unix = div(first_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    assert [%{from: ^unix, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment")

    assert {:ok, fresh_hour_index} =
             HourIndex.ensure(camera_name, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: config.segment_duration,
               force_hour_index_rebuild: true
             )

    HourIndexCache.put_latest(volume.id, hour_path, fresh_hour_index,
      native_cidx_already_enqueued: true
    )

    assert [%{from: ^unix, duration: 8}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    assert %{syncBuilds: 1} = RecordingStatusCache.stats()
  end

  test "recording status reads CIDX actual without legacy delete-state overlay", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_unix = div(first_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    first_path = Path.join(hour_path, "#{first_ms}.fmp4")
    second_path = Path.join(hour_path, "#{second_ms}.fmp4")
    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(hour_path)
    File.write!(first_path, "segment")
    File.write!(second_path, "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert :ok =
             ActualIndexState.segment_committed(
               volume,
               camera_name,
               hour_key,
               hour_path,
               first_path,
               %{
                 unix_ms: first_ms,
                 duration_ms: 4_000,
                 bytes: 7,
                 native_hour_index: %{generation: 1}
               }
             )

    assert :ok =
             ActualIndexState.segment_committed(
               volume,
               camera_name,
               hour_key,
               hour_path,
               second_path,
               %{
                 unix_ms: second_ms,
                 duration_ms: 4_000,
                 bytes: 7,
                 native_hour_index: %{generation: 2}
               }
             )

    assert [%{from: ^first_unix, duration: 8}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    :ok =
      PathDeleteBlockState.mark_delete_queued(%{
        type: :file,
        path: first_path,
        volume_id: volume.id,
        camera: camera_name,
        hour_key: hour_key,
        hour_path: hour_path
      })

    assert [%{from: ^first_unix, duration: 8}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)

    :ok =
      PathDeleteBlockState.mark_delete_failed(
        %{
          type: :file,
          path: first_path,
          volume_id: volume.id,
          camera: camera_name,
          hour_key: hour_key,
          hour_path: hour_path
        },
        :eacces
      )

    assert [%{from: ^first_unix, duration: 8}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)
  end

  test "recording status treats stale volume index as a conservative prefilter", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    unix = div(first_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    segment_path = Path.join(hour_path, "#{first_ms}.fmp4")
    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(hour_path)
    File.write!(segment_path, "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert {:ok, _stale_volume_index} =
             SesameDvr.Storage.VolumeIndex.save(volume, %{cameras: %{}})

    assert :ok =
             ActualIndexState.segment_committed(
               volume,
               camera_name,
               hour_key,
               hour_path,
               segment_path,
               %{
                 unix_ms: first_ms,
                 duration_ms: 4_000,
                 bytes: 7,
                 native_hour_index: %{generation: 1}
               }
             )

    assert [%{from: ^unix, duration: 4}] =
             RecordingStatusCache.ranges(config, camera_name, status_snapshot: status_snapshot)
  end

  test "storage timeline ranges with explicit window read fresh hour indexes", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    unix = div(first_ms, 1_000)
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])

    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          },
          preview_jpeg_enabled: true,
          preview_mp4_cache_enabled: true
      }
    end)

    config = Store.get()

    assert %{status: "ok"} =
             CatalogAudit.audit(config,
               status_snapshot: %{volumes: [%{id: volume.id, online: true, writable: true}]}
             )

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment")

    assert {:ok, %{segments: [_first, _second]}} =
             HourIndex.ensure(camera_name, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: config.segment_duration,
               force_hour_index_rebuild: true
             )

    CatalogReader.clear_cache()
    CameraIndexCache.clear()
    HourIndexCache.clear()

    stale_conn = conn(:get, "/#{camera_name}/timeline_ranges.json") |> Router.call([])

    assert stale_conn.status == 200

    assert %{
             "ranges" => [%{"from" => ^unix, "duration" => 4}],
             "archiveStart" => ^unix,
             "archiveEnd" => stale_archive_end
           } = Jason.decode!(stale_conn.resp_body)

    assert stale_archive_end == unix + 4

    window_conn =
      conn(:get, "/#{camera_name}/timeline_ranges.json?from=#{unix}&to=#{unix + 20}")
      |> Router.call([])

    assert window_conn.status == 200

    assert %{
             "ranges" => [%{"from" => ^unix, "duration" => 8}],
             "archiveStart" => ^unix,
             "archiveEnd" => window_archive_end
           } = Jason.decode!(window_conn.resp_body)

    assert window_archive_end == unix + 8

    broad_window_conn =
      conn(:get, "/#{camera_name}/timeline_ranges.json?from=#{unix}&to=#{unix + 3_600}")
      |> Router.call([])

    assert broad_window_conn.status == 200

    assert %{
             "ranges" => [%{"from" => ^unix, "duration" => 8}],
             "archiveStart" => ^unix,
             "archiveEnd" => broad_window_archive_end
           } = Jason.decode!(broad_window_conn.resp_body)

    assert broad_window_archive_end == unix + 8

    broad_recording_conn =
      conn(:get, "/#{camera_name}/recording_status.json?from=#{unix}&to=#{unix + 3_600}")
      |> Router.call([])

    assert broad_recording_conn.status == 200

    assert [%{"ranges" => [%{"from" => ^unix, "duration" => 8}]}] =
             Jason.decode!(broad_recording_conn.resp_body)
  end

  test "explicit recording and timeline windows do not expose stale camera index bounds", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    stale_hour_key = "2026/06/03/18"
    fresh_hour_key = "2026/06/06/18"
    stale_ms = DateTime.to_unix(~U[2026-06-03 18:02:49Z], :millisecond)
    fresh_ms = DateTime.to_unix(~U[2026-06-06 18:02:49Z], :millisecond)
    stale_unix = div(stale_ms, 1_000)
    fresh_unix = div(fresh_ms, 1_000)

    stale_hour_path =
      Path.join([volume.root, "segments", camera_name | String.split(stale_hour_key, "/")])

    fresh_hour_path =
      Path.join([volume.root, "segments", camera_name | String.split(fresh_hour_key, "/")])

    status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

    File.mkdir_p!(stale_hour_path)
    File.write!(Path.join(stale_hour_path, "#{stale_ms}.fmp4"), "stale-segment")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    File.mkdir_p!(fresh_hour_path)
    File.write!(Path.join(fresh_hour_path, "#{fresh_ms}.fmp4"), "fresh-segment")

    assert {:ok, %{segments: [_fresh]}} =
             HourIndex.ensure(camera_name, fresh_hour_key, fresh_hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
               segment_duration: config.segment_duration,
               force_hour_index_rebuild: true
             )

    CatalogReader.clear_cache()
    CameraIndexCache.clear()
    HourIndexCache.clear()
    RecordingStatusCache.clear()

    timeline_conn =
      conn(:get, "/#{camera_name}/timeline_ranges.json?from=#{fresh_unix}&to=#{fresh_unix + 20}")
      |> Router.call([])

    assert timeline_conn.status == 200

    assert %{
             "ranges" => [%{"from" => ^fresh_unix, "duration" => 4}],
             "archiveStart" => ^fresh_unix,
             "archiveEnd" => timeline_archive_end
           } = Jason.decode!(timeline_conn.resp_body)

    assert timeline_archive_end == fresh_unix + 4

    recording_conn =
      conn(:get, "/#{camera_name}/recording_status.json?from=#{fresh_unix}&to=#{fresh_unix + 20}")
      |> Router.call([])

    assert recording_conn.status == 200

    assert [%{"ranges" => [%{"from" => ^fresh_unix, "duration" => 4}]}] =
             Jason.decode!(recording_conn.resp_body)

    refute recording_conn.resp_body =~ Integer.to_string(stale_unix)
  end

  test "recording status and timeline do not expose live-buffer ranges when archive is disabled",
       %{
         camera_name: camera_name
       } do
    :sys.replace_state(Store, fn config ->
      updated =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | archive_enabled: false}
          camera -> camera
        end)

      %{config | cameras: updated}
    end)

    recording_conn = conn(:get, "/#{camera_name}/recording_status.json") |> Router.call([])

    timeline_conn =
      conn(:get, "/#{camera_name}/timeline_ranges.json?bucket=60") |> Router.call([])

    assert recording_conn.status == 200

    assert [%{"archiveEnabled" => false, "ranges" => []}] =
             Jason.decode!(recording_conn.resp_body)

    assert timeline_conn.status == 200

    assert %{
             "archiveEnabled" => false,
             "archiveStart" => nil,
             "archiveEnd" => nil,
             "ranges" => []
           } = Jason.decode!(timeline_conn.resp_body)
  end

  test "normalizes recording range durations for JSON response" do
    assert [
             %{from: 1000, duration: 5, extra: "kept"},
             %{"from" => 2000, "duration" => 1}
           ] =
             StatusController.normalize_ranges_for_response([
               %{from: 1000.9, duration: 4.75, extra: "kept"},
               %{"from" => 2000.1, "duration" => 0.25}
             ])
  end

  test "returns archive gap reasons for unavailable storage volumes", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    root = Path.join(dvr_root, "multi-volume")
    volume_a = %Volume{id: "dvr-a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "dvr-b", root: Path.join(root, "missing")}
    hour_path = Path.join([volume_a.root, "segments", camera_name, "2026", "05", "09", "16"])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "1778342400000.fmp4"), "segment-a")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume_a, volume_b],
            write_policy: %WritePolicy{type: "single", volume_id: volume_a.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} =
             SesameDvr.Storage.CatalogAudit.audit(config,
               status_snapshot: %{
                 volumes: [
                   %{id: volume_a.id, online: true, writable: true},
                   %{id: volume_b.id, online: false, state: "offline", lastError: "root_missing"}
                 ]
               }
             )

    conn = conn(:get, "/#{camera_name}/recording_status.json") |> Router.call([])

    assert conn.status == 200

    assert [
             %{
               "stream" => ^camera_name,
               "ranges" => [%{"from" => 1_778_342_400, "duration" => 4}],
               "gapReasons" => [
                 %{
                   "reason" => "volume_offline",
                   "volumeId" => "dvr-b",
                   "detail" => "root_missing"
                 }
               ]
             }
           ] = Jason.decode!(conn.resp_body)
  end

  test "recording status includes hot SegmentIndex tail before catalog catches up", %{
    camera: camera,
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    assert :ok = stop_supervised(SegmentIndex)

    :sys.replace_state(Store, fn config ->
      %{config | storage: Config.default_storage(dvr_root)}
    end)

    config = Store.get()
    status_snapshot = %{volumes: [%{id: "default", online: true, writable: true}]}

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)
    CatalogReader.clear_cache()

    pid = start_supervised!({SegmentIndex, camera})
    assert :sys.get_state(pid).catalog_storage_mode == true
    first_unix = @first_unix
    hot_unix = first_unix + 60

    hot_path =
      write_archive_fmp4_segment_at_unix(Path.join(dvr_root, "segments"), camera_name, hot_unix)

    relative = Path.relative_to(hot_path, Path.join([dvr_root, "segments", camera_name]))

    SegmentIndex.segment_created(camera_name, hot_path, %{
      relative: relative,
      volume_id: "default",
      layout: :archive_fmp4,
      unix: hot_unix,
      hour_key: Path.dirname(relative),
      duration: 4,
      duration_exact: true,
      writer_committed: true
    })

    assert :ok = wait_for_latest_basename(camera_name, Path.basename(hot_path))

    conn = conn(:get, "/#{camera_name}/recording_status.json") |> Router.call([])

    assert conn.status == 200

    assert [%{"ranges" => ranges}] = Jason.decode!(conn.resp_body)
    assert Enum.any?(ranges, &(&1["from"] == first_unix and &1["duration"] == 8))
    assert Enum.any?(ranges, &(&1["from"] == hot_unix and &1["duration"] == 4))
  end

  test "serves preview file", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/2024/02/28/10/00/00-preview.mp4") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "preview"
    assert get_resp_header(conn, "content-type") == ["video/mp4"]
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
  end

  test "serves latest preview alias", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/preview.mp4") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "preview"
  end

  test "serves latest mp4 preview from PIDX when mp4 preview cache is disabled", %{
    camera_name: camera_name
  } do
    :sys.replace_state(Store, fn config -> %{config | preview_mp4_cache_enabled: false} end)

    conn = conn(:get, "/#{camera_name}/preview.mp4") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "preview"
  end

  test "serves date-based mp4 preview from PIDX when mp4 preview cache is disabled",
       %{
         camera_name: camera_name
       } do
    :sys.replace_state(Store, fn config -> %{config | preview_mp4_cache_enabled: false} end)

    conn = conn(:get, "/#{camera_name}/2024/02/28/10/00/04-preview.mp4") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "preview"
  end

  test "serves latest jpeg preview", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/preview.jpg") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "jpeg"
    assert get_resp_header(conn, "content-type") == ["image/jpeg"]
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
  end

  test "serves source-shard previews for catalog-backed fmp4 entries", %{
    camera_name: camera_name,
    dvr_root: dvr_root
  } do
    generate_camera_name = "#{camera_name}_generate"
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond) + 123
    preview_unix_ms = div(unix_ms, 1_000) * 1_000
    missing_preview_unix_ms = unix_ms + 4_000
    generated_mp4_unix_ms = DateTime.to_unix(~U[2026-05-09 12:30:00Z], :millisecond) + 456
    generated_jpeg_unix_ms = DateTime.to_unix(~U[2026-05-09 12:45:00Z], :millisecond) + 789

    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])

    generate_hour_path =
      Path.join([volume.root, "segments", generate_camera_name | String.split(hour_key, "/")])

    preview_dir = Path.join(hour_path, ".previews")
    generate_preview_dir = Path.join(generate_hour_path, ".previews")

    File.mkdir_p!(preview_dir)
    File.mkdir_p!(generate_hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    File.write!(
      Path.join(hour_path, "#{missing_preview_unix_ms}.fmp4"),
      "segment-without-preview"
    )

    File.write!(
      Path.join(generate_hour_path, "#{generated_mp4_unix_ms}.fmp4"),
      "segment-generate-mp4"
    )

    File.write!(
      Path.join(generate_hour_path, "#{generated_jpeg_unix_ms}.fmp4"),
      "segment-generate-jpeg"
    )

    adjacent_jpeg_path = Path.join(preview_dir, "#{preview_unix_ms}_preview.jpg")
    adjacent_mp4_path = Path.join(preview_dir, "#{preview_unix_ms}_preview.mp4")
    File.write!(adjacent_jpeg_path, "adjacent-jpeg")
    File.write!(adjacent_mp4_path, "adjacent-mp4")

    old_mp4_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    old_jpeg_export_fun = Application.fetch_env(:sesame_dvr, :preview_jpeg_export_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration_seconds ->
      send(test_pid, {:preview_mp4_export, input_url, output_path, duration_seconds})
      File.write!(output_path, "generated-mp4")
      :ok
    end)

    Application.put_env(:sesame_dvr, :preview_jpeg_export_fun, fn input_url, output_path, width ->
      send(test_pid, {:preview_jpeg_export, input_url, output_path, width})
      File.write!(output_path, "generated-jpeg")
      :ok
    end)

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_mp4_export_fun)
      restore_app_env(:preview_jpeg_export_fun, old_jpeg_export_fun)
    end)

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [
            %Camera{name: generate_camera_name, source: "rtsp://example.invalid/generate"}
            | config.cameras
          ],
          preview_jpeg_enabled: true,
          preview_mp4_cache_enabled: true,
          storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} =
             SesameDvr.Storage.CatalogAudit.audit(config,
               status_snapshot: %{volumes: [%{id: volume.id, online: true, writable: true}]}
             )

    assert :ok =
             PreviewActualIndex.preview_generated(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera_name,
               hour_key,
               adjacent_jpeg_path,
               preview_unix_ms,
               :jpg,
               Path.join(hour_path, "#{unix_ms}.fmp4"),
               "",
               []
             )

    assert :ok =
             PreviewActualIndex.preview_generated(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera_name,
               hour_key,
               adjacent_mp4_path,
               preview_unix_ms,
               :mp4,
               Path.join(hour_path, "#{unix_ms}.fmp4"),
               "",
               []
             )

    latest_jpeg_conn = conn(:get, "/#{camera_name}/preview.jpg") |> Router.call([])
    assert latest_jpeg_conn.status == 200
    assert latest_jpeg_conn.resp_body == "adjacent-jpeg"

    latest_mp4_conn = conn(:get, "/#{camera_name}/preview.mp4") |> Router.call([])
    assert latest_mp4_conn.status == 200
    assert latest_mp4_conn.resp_body == "adjacent-mp4"

    timestamp_conn =
      conn(:get, "/#{camera_name}/#{div(unix_ms, 1_000)}-preview.jpg") |> Router.call([])

    assert timestamp_conn.status == 200
    assert timestamp_conn.resp_body == "adjacent-jpeg"

    date_mp4_conn =
      conn(:get, "/#{camera_name}/2026/05/09/12/00/00-preview.mp4") |> Router.call([])

    assert date_mp4_conn.status == 200
    assert date_mp4_conn.resp_body == "adjacent-mp4"

    date_jpeg_conn =
      conn(:get, "/#{camera_name}/2026/05/09/12/00/00-preview.jpg") |> Router.call([])

    assert date_jpeg_conn.status == 200
    assert date_jpeg_conn.resp_body == "adjacent-jpeg"

    date_fallback_conn =
      conn(:get, "/#{camera_name}/2026/05/09/12/00/04-preview.mp4") |> Router.call([])

    assert date_fallback_conn.status == 200
    assert date_fallback_conn.resp_body == "adjacent-mp4"

    generated_jpeg_conn =
      conn(:get, "/#{generate_camera_name}/#{div(generated_jpeg_unix_ms, 1_000)}-preview.jpg")
      |> Router.call([])

    assert generated_jpeg_conn.status == 404

    generated_jpeg_path = Path.join(generate_preview_dir, "#{generated_jpeg_unix_ms}_preview.jpg")
    generated_jpeg_segment = Path.join(generate_hour_path, "#{generated_jpeg_unix_ms}.fmp4")
    refute File.exists?(generated_jpeg_path)

    refute_receive {:preview_jpeg_export, ^generated_jpeg_segment, ^generated_jpeg_path, _width},
                   50

    refute_receive {:preview_mp4_export, ^generated_jpeg_segment, _path, _duration}, 50

    generated_mp4_conn =
      conn(:get, "/#{generate_camera_name}/2026/05/09/12/30/00-preview.mp4")
      |> Router.call([])

    assert generated_mp4_conn.status == 404

    generated_mp4_path = Path.join(generate_preview_dir, "#{generated_mp4_unix_ms}_preview.mp4")
    generated_mp4_segment = Path.join(generate_hour_path, "#{generated_mp4_unix_ms}.fmp4")
    refute File.exists?(generated_mp4_path)

    refute_receive {:preview_mp4_export, ^generated_mp4_segment, ^generated_mp4_path, _duration},
                   50

    refute_receive {:preview_jpeg_export, ^generated_mp4_segment, _path, _width}, 50
  end

  test "serves latest source-shard preview from recent indexed entry when newest entry is not ready",
       %{
         camera_name: camera_name,
         dvr_root: dvr_root
       } do
    volume = %Volume{id: "archive-a", root: Path.join(dvr_root, "volume-a")}
    hour_key = "2026/05/09/12"
    ready_unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    newest_unix_ms = ready_unix_ms + 30_000

    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    preview_dir = Path.join(hour_path, ".previews")

    File.mkdir_p!(preview_dir)
    File.write!(Path.join(hour_path, "#{ready_unix_ms}.fmp4"), "ready-segment")
    File.write!(Path.join(hour_path, "#{newest_unix_ms}.fmp4"), "newest-segment")
    ready_jpeg_path = Path.join(preview_dir, "#{ready_unix_ms}_preview.jpg")
    ready_mp4_path = Path.join(preview_dir, "#{ready_unix_ms}_preview.mp4")
    File.write!(ready_jpeg_path, "ready-jpeg")
    File.write!(ready_mp4_path, "ready-mp4")

    :sys.replace_state(Store, fn config ->
      %{
        config
        | storage: %Storage{
            mode: "multi_volume",
            volumes: [volume],
            write_policy: %WritePolicy{type: "single", volume_id: volume.id}
          }
      }
    end)

    config = Store.get()

    assert %{status: "ok"} =
             SesameDvr.Storage.CatalogAudit.audit(config,
               status_snapshot: %{volumes: [%{id: volume.id, online: true, writable: true}]}
             )

    assert :ok =
             PreviewActualIndex.preview_generated(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera_name,
               hour_key,
               ready_jpeg_path,
               ready_unix_ms,
               :jpg,
               Path.join(hour_path, "#{ready_unix_ms}.fmp4"),
               "",
               []
             )

    assert :ok =
             PreviewActualIndex.preview_generated(
               volume.id,
               volume.root,
               HourIndex.writer_id_for_volume(volume),
               camera_name,
               hour_key,
               ready_mp4_path,
               ready_unix_ms,
               :mp4,
               Path.join(hour_path, "#{ready_unix_ms}.fmp4"),
               "",
               []
             )

    latest_jpeg_conn = conn(:get, "/#{camera_name}/preview.jpg") |> Router.call([])
    assert latest_jpeg_conn.status == 200
    assert latest_jpeg_conn.resp_body == "ready-jpeg"

    latest_mp4_conn = conn(:get, "/#{camera_name}/preview.mp4") |> Router.call([])
    assert latest_mp4_conn.status == 200
    assert latest_mp4_conn.resp_body == "ready-mp4"
  end

  test "serves latest jpeg preview for camera names ending in digits", %{
    segments_root: segments_root
  } do
    camera_name = "cam-318"
    relative = "2024/02/28/10/#{@first_ms}.fmp4"

    :sys.replace_state(Store, fn config ->
      %{
        config
        | cameras: [%Camera{name: camera_name, source: "rtsp://example.invalid"} | config.cameras]
      }
    end)

    segment_dir = Path.join([segments_root, camera_name, "2024", "02", "28", "10"])
    write_fmp4(segments_root, camera_name, relative, 100)

    preview_dir = Path.join(segment_dir, ".previews")
    File.mkdir_p!(preview_dir)
    preview_path = Path.join(preview_dir, "#{@first_ms}_preview.jpg")
    File.write!(preview_path, "digits-jpeg")

    config = Store.get()

    assert :ok =
             PreviewActualIndex.upsert_preview(
               config,
               camera_name,
               %{
                 volume_id: "default",
                 hour_key: "2024/02/28/10",
                 unix: @first_unix,
                 unix_ms: @first_ms,
                 full_path: Path.join([segments_root, camera_name, relative])
               },
               :jpg,
               preview_path
             )

    conn = conn(:get, "/#{camera_name}/preview.jpg") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "digits-jpeg"
  end

  test "serves timestamp jpeg preview", %{camera_name: camera_name} do
    first_unix = DateTime.to_unix(~U[2024-02-28 10:00:00Z])

    conn = conn(:get, "/#{camera_name}/#{first_unix}-preview.jpg") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "jpeg"
    assert get_resp_header(conn, "content-type") == ["image/jpeg"]
  end

  test "serves nearest timestamp jpeg preview from indexed adjacent previews", %{
    camera_name: camera_name
  } do
    requested_unix = DateTime.to_unix(~U[2024-02-28 10:00:04Z])

    conn = conn(:get, "/#{camera_name}/#{requested_unix}-preview.jpg") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "jpeg"
    assert get_resp_header(conn, "content-type") == ["image/jpeg"]
  end

  test "does not serve preview files absent from PIDX Actual", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    unix_ms = DateTime.to_unix(~U[2024-02-28 11:30:00Z], :millisecond)
    segment_dir = Path.join([segments_root, camera_name, "2024", "02", "28", "11"])
    preview_dir = Path.join(segment_dir, ".previews")

    File.mkdir_p!(preview_dir)
    File.write!(Path.join(segment_dir, "#{unix_ms}.fmp4"), "unindexed-segment")
    File.write!(Path.join(preview_dir, "#{unix_ms}_preview.jpg"), "unindexed-preview")

    conn =
      conn(:get, "/#{camera_name}/#{div(unix_ms, 1_000)}-preview.jpg")
      |> Router.call([])

    assert conn.status == 404
  end

  test "checks static auth on preview endpoints", %{camera_name: camera_name} do
    old_export_fun = Application.fetch_env(:sesame_dvr, :archive_export_nif_fun)
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:archive_export_nif_fun, old_export_fun)
      restore_app_env(:management_token, old_management_token)
    end)

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera ->
            %{camera | auth_mode: "static", auth_token: "secret-token"}

          camera ->
            camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/#{camera_name}/preview.jpg") |> Router.call([])
    assert denied_conn.status == 403

    allowed_conn = conn(:get, "/#{camera_name}/preview.jpg?token=secret-token") |> Router.call([])
    assert allowed_conn.status == 200
    assert allowed_conn.resp_body == "jpeg"

    denied_mp4_conn = conn(:get, "/#{camera_name}/preview.mp4") |> Router.call([])
    assert denied_mp4_conn.status == 403

    allowed_mp4_conn =
      conn(:get, "/#{camera_name}/preview.mp4?token=secret-token") |> Router.call([])

    assert allowed_mp4_conn.status == 200
    assert allowed_mp4_conn.resp_body == "preview"

    first_unix = DateTime.to_unix(~U[2024-02-28 10:00:00Z])

    denied_timestamp_conn =
      conn(:get, "/#{camera_name}/#{first_unix}-preview.jpg")
      |> Router.call([])

    assert denied_timestamp_conn.status == 403

    allowed_timestamp_conn =
      conn(:get, "/#{camera_name}/#{first_unix}-preview.jpg?token=secret-token")
      |> Router.call([])

    assert allowed_timestamp_conn.status == 200
    assert allowed_timestamp_conn.resp_body == "jpeg"

    denied_date_mp4_conn =
      conn(:get, "/#{camera_name}/2024/02/28/10/00/00-preview.mp4")
      |> Router.call([])

    assert denied_date_mp4_conn.status == 403

    allowed_date_mp4_conn =
      conn(:get, "/#{camera_name}/2024/02/28/10/00/00-preview.mp4?token=secret-token")
      |> Router.call([])

    assert allowed_date_mp4_conn.status == 200
    assert allowed_date_mp4_conn.resp_body == "preview"

    denied_date_jpg_conn =
      conn(:get, "/#{camera_name}/2024/02/28/10/00/00-preview.jpg")
      |> Router.call([])

    assert denied_date_jpg_conn.status == 403

    allowed_date_jpg_conn =
      conn(:get, "/#{camera_name}/2024/02/28/10/00/00-preview.jpg?token=secret-token")
      |> Router.call([])

    assert allowed_date_jpg_conn.status == 200
    assert allowed_date_jpg_conn.resp_body == "jpeg"

    denied_archive_mp4_conn =
      conn(:get, "/#{camera_name}/archive-#{first_unix}-4.mp4")
      |> Router.call([])

    assert denied_archive_mp4_conn.status == 403

    parent = self()

    Application.put_env(:sesame_dvr, :management_token, "management-token")

    Application.put_env(:sesame_dvr, :archive_export_nif_fun, fn playlist_url, tmp_file ->
      send(parent, {:archive_export_url, playlist_url})
      File.write!(tmp_file, "exported-mp4")
      :ok
    end)

    allowed_archive_mp4_conn =
      conn(:get, "/#{camera_name}/archive-#{first_unix}-4.mp4")
      |> put_req_header("authorization", "Bearer management-token")
      |> Router.call([])

    assert allowed_archive_mp4_conn.status == 200
    assert allowed_archive_mp4_conn.resp_body == "exported-mp4"
    assert_receive {:archive_export_url, playlist_url}

    uri = URI.parse(playlist_url)
    params = URI.decode_query(uri.query || "")
    assert is_binary(params[InternalPlaybackToken.query_param()])
    refute Map.has_key?(params, "token")

    internal_playlist_conn =
      conn(:get, uri.path <> "?" <> uri.query)
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> Router.call([])

    assert internal_playlist_conn.status == 200
  end

  test "exports timelapse MP4 through timelapse HLS playlist", %{camera_name: camera_name} do
    old_export_fun = Application.fetch_env(:sesame_dvr, :archive_export_nif_fun)
    old_management_token = Application.fetch_env(:sesame_dvr, :management_token)

    on_exit(fn ->
      restore_app_env(:archive_export_nif_fun, old_export_fun)
      restore_app_env(:management_token, old_management_token)
    end)

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | timelapse_enabled: true}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    config = :sys.get_state(Store)
    camera = Enum.find(config.cameras, &(&1.name == camera_name))

    assert :ok =
             ManifestStore.add_chunk(config, camera, %{
               "volumeId" => "default",
               "relative" =>
                 "_chunks/v1/2024/02/28/10/#{@first_ms}_#{@third_ms}_3_timelapse_chunk.mp4",
               "startUnixMs" => @first_ms,
               "lastSlotUnixMs" => @third_ms,
               "endUnixMs" => @third_ms + 4_000,
               "frameCount" => 3,
               "duration" => 4.0,
               "initByterange" => %{"offset" => 0, "length" => 16},
               "segmentByterange" => %{"offset" => 16, "length" => 128}
             })

    parent = self()
    Application.put_env(:sesame_dvr, :management_token, "management-token")

    Application.put_env(:sesame_dvr, :archive_export_nif_fun, fn playlist_url, tmp_file ->
      send(parent, {:timelapse_export_url, playlist_url})
      File.write!(tmp_file, "timelapse-mp4")
      :ok
    end)

    first_unix = @first_unix
    duration = 3_600

    conn =
      conn(:get, "/#{camera_name}/timelapse-#{first_unix}-#{duration}.mp4")
      |> put_req_header("authorization", "Bearer management-token")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "timelapse-mp4"

    assert get_resp_header(conn, "content-disposition") == [
             ~s(attachment; filename="#{camera_name}-timelapse-#{first_unix}-#{duration}.mp4")
           ]

    assert_receive {:timelapse_export_url, playlist_url}
    uri = URI.parse(playlist_url)
    params = URI.decode_query(uri.query || "")

    assert uri.path == "/#{camera_name}/timelapse.m3u8"
    assert params["start"] == "2024-02-28T10:00:00Z"
    assert params["end"] == "2024-02-28T11:00:00Z"
    assert is_binary(params[InternalPlaybackToken.query_param()])

    internal_playlist_conn =
      conn(:get, uri.path <> "?" <> uri.query)
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> Router.call([])

    assert internal_playlist_conn.status == 200
    assert internal_playlist_conn.resp_body =~ "_timelapse_chunk.mp4"
  end

  test "serves timelapse HLS playlist from materialized manifest", %{
    camera_name: camera_name
  } do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | timelapse_enabled: true}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    config = :sys.get_state(Store)
    camera = Enum.find(config.cameras, &(&1.name == camera_name))

    assert :ok =
             ManifestStore.add_chunk(config, camera, %{
               "volumeId" => "default",
               "relative" =>
                 "_chunks/v1/2024/02/28/10/#{@first_ms}_#{@third_ms}_3_timelapse_chunk.mp4",
               "startUnixMs" => @first_ms,
               "lastSlotUnixMs" => @third_ms,
               "endUnixMs" => @third_ms + 4_000,
               "frameCount" => 3,
               "duration" => 4.0,
               "initByterange" => %{"offset" => 0, "length" => 16},
               "segmentByterange" => %{"offset" => 16, "length" => 128}
             })

    conn = conn(:get, "/#{camera_name}/timelapse.m3u8") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXTM3U"
    assert conn.resp_body =~ "_timelapse_chunk.mp4"
    refute conn.resp_body =~ "_timelapse.mp4"
  end

  test "serves timelapse segment state for chunks and pending raw slots", %{
    camera_name: camera_name
  } do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | timelapse_enabled: true}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    config = :sys.get_state(Store)
    hour_key = "2024/02/28/10"
    raw_slot_ms = @first_ms + 60_000
    second_raw_slot_ms = @first_ms + 120_000

    assert :ok =
             TimelapseCameraIndex.upsert_entry(config, camera_name, :chunk, %{
               volume_id: "default",
               hour_key: hour_key,
               relative:
                 "_chunks/v1/2024/02/28/10/#{@first_ms}_#{@first_ms}_1_timelapse_chunk.mp4",
               start_unix_ms: @first_ms,
               last_slot_unix_ms: @first_ms,
               end_unix_ms: raw_slot_ms,
               unix_ms: @first_ms,
               frame_count: 1,
               duration: 0.04,
               init_byterange: %{offset: 0, length: 16},
               segment_byterange: %{offset: 16, length: 128}
             })

    for slot_ms <- [@first_ms, raw_slot_ms, second_raw_slot_ms] do
      assert :ok =
               TimelapseCameraIndex.upsert_entry(config, camera_name, :raw, %{
                 volume_id: "default",
                 hour_key: hour_key,
                 relative: "#{hour_key}/#{slot_ms}_#{slot_ms + 123}_timelapse.mp4",
                 slot_unix_ms: slot_ms,
                 source_unix_ms: slot_ms + 123,
                 unix_ms: slot_ms,
                 unix: div(slot_ms, 1_000)
               })
    end

    conn =
      conn(
        :get,
        "/#{camera_name}/timelapse_segments.json?from=#{@first_unix}&to=#{@first_unix + 240}"
      )
      |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "cache-control") == ["no-store"]

    assert %{
             "timelapseEnabled" => true,
             "chunkCount" => 1,
             "rawCount" => 3,
             "rawPendingCount" => 2,
             "chunks" => [
               %{"from" => @first_unix, "duration" => 60, "frames" => 1}
             ],
             "raw" => [
               %{"from" => raw_from, "duration" => 120, "frames" => 2}
             ]
           } = Jason.decode!(conn.resp_body)

    assert raw_from == @first_unix + 60
  end

  test "caches timelapse segment state by camera and requested window", %{
    camera_name: camera_name
  } do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: ^camera_name} = camera -> %{camera | timelapse_enabled: true}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    config = :sys.get_state(Store)
    hour_key = "2024/02/28/10"

    assert :ok =
             TimelapseCameraIndex.upsert_entry(config, camera_name, :raw, %{
               volume_id: "default",
               hour_key: hour_key,
               relative: "#{hour_key}/#{@first_ms}_#{@first_ms + 123}_timelapse.mp4",
               slot_unix_ms: @first_ms,
               source_unix_ms: @first_ms + 123,
               unix_ms: @first_ms,
               unix: @first_unix
             })

    TimelapseSegmentsCache.clear()

    path = "/#{camera_name}/timelapse_segments.json?from=#{@first_unix}&to=#{@first_unix + 240}"

    first_conn = conn(:get, path) |> Router.call([])
    assert first_conn.status == 200
    assert %{"rawCount" => 1} = Jason.decode!(first_conn.resp_body)
    assert %{cacheEntries: 1, misses: 1, hits: 0, syncBuilds: 1} = TimelapseSegmentsCache.stats()

    second_conn = conn(:get, path) |> Router.call([])
    assert second_conn.status == 200
    assert Jason.decode!(second_conn.resp_body) == Jason.decode!(first_conn.resp_body)
    assert %{cacheEntries: 1, misses: 1, hits: 1, syncBuilds: 1} = TimelapseSegmentsCache.stats()

    new_slot_ms = @first_ms + 60_000

    assert :ok =
             TimelapseCameraIndex.upsert_entry(config, camera_name, :raw, %{
               volume_id: "default",
               hour_key: hour_key,
               relative: "#{hour_key}/#{new_slot_ms}_#{new_slot_ms + 123}_timelapse.mp4",
               slot_unix_ms: new_slot_ms,
               source_unix_ms: new_slot_ms + 123,
               unix_ms: new_slot_ms,
               unix: div(new_slot_ms, 1_000)
             })

    third_conn = conn(:get, path) |> Router.call([])
    assert third_conn.status == 200
    assert %{"rawCount" => 2} = Jason.decode!(third_conn.resp_body)

    assert %{misses: 2, hits: 1, syncBuilds: 2, invalidations: invalidations} =
             TimelapseSegmentsCache.stats()

    assert invalidations >= 1
  end

  test "serves fMP4 archive playlist through a codec-aware master playlist when ffprobe cache is current",
       %{
         camera: camera,
         camera_name: camera_name,
         segments_root: segments_root
       } do
    put_current_ffprobe(camera)
    write_hvcc_init(segments_root, camera_name)
    first_unix = @first_unix

    conn =
      conn(:get, "/#{camera_name}/index-#{first_unix}-4.fmp4.m3u8?token=secret-token")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXT-X-STREAM-INF:"
    assert conn.resp_body =~ ~s(CODECS="hvc1.1.2.H150.90,mp4a.40.2")

    assert conn.resp_body =~
             "/#{camera_name}/index-#{first_unix}-4.fmp4.m3u8?media=1&token=secret-token"

    media_conn =
      conn(:get, "/#{camera_name}/index-#{first_unix}-4.fmp4.m3u8?media=1&token=secret-token")
      |> Router.call([])

    assert media_conn.status == 200
    refute media_conn.resp_body =~ "#EXT-X-STREAM-INF"
    assert media_conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:VOD"
    assert media_conn.resp_body =~ "/#{camera_name}/archive-segment/#{@first_hls_relative}"

    query_conn =
      conn(
        :get,
        "/#{camera_name}/dvr.m3u8?start=2024-02-28T10:00:00Z&end=2024-02-28T10:00:04Z&token=secret-token"
      )
      |> Router.call([])

    assert query_conn.status == 200
    assert query_conn.resp_body =~ "#EXT-X-STREAM-INF:"

    assert query_conn.resp_body =~
             "/#{camera_name}/dvr.m3u8?media=1&start=2024-02-28T10:00:00Z&end=2024-02-28T10:00:04Z&token=secret-token"
  end

  test "serves motion-only archive playlist and media time map", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    root = Path.join(System.tmp_dir!(), "sms_router_events_#{System.unique_integer([:positive])}")
    dir = Path.join(root, "events")
    motion_dir = Path.join(root, "motion-event-ranges")
    old_event_state = :sys.get_state(EventStore)
    old_motion_ranges_dir = Application.fetch_env(:sesame_dvr, :motion_event_ranges_dir)
    third_unix = @first_unix + 32
    {:ok, third_relative} = StorageLayout.archive_fmp4_relative_for_unix(third_unix)
    third_hls_relative = String.trim_trailing(third_relative, ".fmp4") <> ".mp4"
    first_proxy = "/#{camera_name}/motion-segment/#{@first_hls_relative}?base_us=0&frag_seq=0"

    second_proxy =
      "/#{camera_name}/motion-segment/#{@second_hls_relative}?base_us=4000000&frag_seq=1"

    third_proxy =
      "/#{camera_name}/motion-segment/#{third_hls_relative}?base_us=8000000&frag_seq=2"

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_event_state end)
      restore_app_env(:motion_event_ranges_dir, old_motion_ranges_dir)
      MotionTimelineCache.clear()
      MotionEventRangeStore.reset_metrics!()
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_dir)
    MotionTimelineCache.clear()
    MotionEventRangeStore.reset_metrics!()
    :sys.replace_state(EventStore, fn _state -> %{dir: dir, motion_dir: motion_dir} end)

    :sys.replace_state(Store, fn config ->
      %{
        config
        | onvif_devices: [
            %OnvifDevice{
              id: "dev1",
              name: "front yard",
              host: "camera.local",
              source_streams: [camera_name]
            }
          ]
      }
    end)

    third_segment = write_fmp4(segments_root, camera_name, third_relative, 300)
    SegmentIndex.archive_changed(camera_name, :test)
    wait_for_entries(camera_name, 3)

    for {offset, motion} <- [{1, true}, {2, false}, {33, true}, {34, false}] do
      assert :ok =
               EventStore.append(
                 "dev1",
                 %{
                   topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                   eventTime: event_iso(@first_unix + offset),
                   motion: motion
                 },
                 nil
               )
    end

    map_conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr_map.json?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 40)}"
      )
      |> Router.call([])

    assert map_conn.status == 200

    assert %{
             "archiveFrom" => @first_unix,
             "mediaDuration" => 12.0,
             "windows" => [
               %{"from" => @first_unix, "to" => first_window_to},
               %{"from" => second_window_from, "to" => _second_window_to}
             ],
             "segments" => [
               %{
                 "mediaFrom" => first_media_from,
                 "mediaTo" => 4.0,
                 "archiveFrom" => @first_unix,
                 "uri" => first_uri
               },
               %{
                 "mediaFrom" => 4.0,
                 "mediaTo" => 8.0,
                 "archiveFrom" => @second_unix,
                 "uri" => second_uri
               },
               %{
                 "mediaFrom" => 8.0,
                 "mediaTo" => 12.0,
                 "archiveFrom" => ^third_unix,
                 "discontinuity" => true,
                 "uri" => third_uri
               }
             ]
           } = Jason.decode!(map_conn.resp_body)

    assert first_media_from == 0.0
    assert first_uri == first_proxy
    assert second_uri == second_proxy
    assert third_uri == third_proxy
    assert first_window_to == @first_unix + 7
    assert second_window_from == @first_unix + 28

    limited_map_conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr_map.json?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 40)}&motionWindow=8"
      )
      |> Router.call([])

    assert limited_map_conn.status == 200

    assert %{
             "archiveTo" => limited_archive_to,
             "mediaDuration" => 8.0,
             "windows" => [
               %{"from" => limited_first_from, "to" => limited_first_to},
               %{"from" => limited_second_from, "to" => limited_second_to}
             ],
             "segments" => [
               %{"uri" => ^first_proxy},
               %{"uri" => ^second_proxy}
             ]
           } = Jason.decode!(limited_map_conn.resp_body)

    assert limited_archive_to == @first_unix + 29.0
    assert limited_first_from == @first_unix
    assert limited_first_to == @first_unix + 7
    assert limited_second_from == @first_unix + 28
    assert limited_second_to == @first_unix + 29.0

    event_aware_map_conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr_map.json?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 40)}&motionWindow=12"
      )
      |> Router.call([])

    assert event_aware_map_conn.status == 200

    assert %{
             "archiveTo" => event_aware_archive_to,
             "mediaDuration" => 12.0,
             "segments" => [
               %{"uri" => ^first_proxy},
               %{"uri" => ^second_proxy},
               %{"uri" => ^third_proxy}
             ]
           } = Jason.decode!(event_aware_map_conn.resp_body)

    assert event_aware_archive_to == third_unix + 4.0

    playlist_conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr.m3u8?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 40)}"
      )
      |> Router.call([])

    assert playlist_conn.status == 200
    assert playlist_conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:VOD"
    refute playlist_conn.resp_body =~ "#EXT-X-DISCONTINUITY"
    assert playlist_conn.resp_body =~ "#EXT-X-PROGRAM-DATE-TIME:2024-02-28T10:00:00.000Z"
    assert playlist_conn.resp_body =~ first_proxy
    assert playlist_conn.resp_body =~ second_proxy
    assert playlist_conn.resp_body =~ third_proxy

    third_media_offset = third_segment.init_length
    third_media_end = third_segment.init_length + third_segment.media_length - 1

    segment_conn =
      conn(:get, third_proxy)
      |> put_req_header("range", "bytes=#{third_media_offset}-#{third_media_end}")
      |> Router.call([])

    assert segment_conn.status == 206
    assert segment_conn.resp_body =~ <<720_000::64>>
    refute segment_conn.resp_body =~ <<300::64>>

    sliding_playlist_conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr.m3u8?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 8)}&sliding=1&window=300&rate=16&clientStartedMs=0&maxEnd=#{event_iso(@first_unix + 40)}"
      )
      |> Router.call([])

    assert sliding_playlist_conn.status == 200
    assert get_resp_header(sliding_playlist_conn, "cache-control") == ["no-cache"]
    assert sliding_playlist_conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:EVENT"
    refute sliding_playlist_conn.resp_body =~ "#EXT-X-ENDLIST"
    assert sliding_playlist_conn.resp_body =~ third_proxy
  end

  test "serves empty motion archive playlist when the requested window has no events", %{
    camera_name: camera_name
  } do
    conn =
      conn(
        :get,
        "/#{camera_name}/motion_dvr.m3u8?start=#{event_iso(@first_unix)}&end=#{event_iso(@first_unix + 40)}"
      )
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:VOD"
    assert conn.resp_body =~ "#EXT-X-TARGETDURATION:4"
    assert conn.resp_body =~ "#EXT-X-ENDLIST"
    refute conn.resp_body =~ "#EXTINF"
  end

  test "serves sliding archive media playlist as event playlist", %{camera_name: camera_name} do
    conn =
      conn(
        :get,
        "/#{camera_name}/dvr.m3u8?media=1&start=2024-02-28T10:00:00Z&end=2024-02-28T10:00:04Z&sliding=1&window=300&rate=16&clientStartedMs=0"
      )
      |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "cache-control") == ["no-cache"]
    assert conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:EVENT"
    assert conn.resp_body =~ "#EXT-X-MEDIA-SEQUENCE:0"
    refute conn.resp_body =~ "#EXT-X-ENDLIST"
    assert conn.resp_body =~ "/#{camera_name}/archive-segment/#{@first_hls_relative}"
  end

  test "serves explicit-storage archive media playlist from catalog without SegmentIndex actor",
       %{
         camera_name: camera_name,
         dvr_root: dvr_root
       } do
    :sys.replace_state(Store, fn config ->
      %{config | storage: Config.default_storage(dvr_root)}
    end)

    config = Store.get()
    status_snapshot = %{volumes: [%{id: "default", online: true, writable: true}]}

    assert %{status: "ok"} =
             CatalogAudit.audit(config,
               status_snapshot: status_snapshot,
               include_mp4_info: true
             )

    CatalogReader.clear_cache()

    assert :ok = stop_supervised(SegmentIndex)
    first_unix = @first_unix

    conn =
      conn(:get, "/#{camera_name}/index-#{first_unix}-8.fmp4.m3u8?media=1")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "#EXT-X-PLAYLIST-TYPE:VOD"
    assert conn.resp_body =~ "/#{camera_name}/archive-segment/#{@first_hls_relative}"
    assert conn.resp_body =~ "/#{camera_name}/archive-segment/#{@second_hls_relative}"
  end

  test "archive playback trusts catalog indexes instead of validating segment files",
       %{
         camera_name: camera_name,
         dvr_root: dvr_root,
         segments_root: segments_root
       } do
    :sys.replace_state(Store, fn config ->
      %{config | storage: Config.default_storage(dvr_root)}
    end)

    config = Store.get()
    status_snapshot = %{volumes: [%{id: "default", online: true, writable: true}]}

    assert %{status: "ok"} =
             CatalogAudit.audit(config,
               status_snapshot: status_snapshot,
               include_mp4_info: true
             )

    File.rm!(Path.join([segments_root, camera_name, @first_relative]))
    CatalogReader.clear_cache()
    SesameDvr.Storage.CameraIndexCache.clear()
    SesameDvr.Storage.HourIndexCache.clear()

    assert :ok = stop_supervised(SegmentIndex)

    conn =
      conn(:get, "/#{camera_name}/index-#{@first_unix}-8.fmp4.m3u8?media=1")
      |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body =~ "/#{camera_name}/archive-segment/#{@first_hls_relative}"
    assert conn.resp_body =~ "/#{camera_name}/archive-segment/#{@second_hls_relative}"
  end

  test "serves archive playlist with VLC-safe self-initializing fmp4 discontinuities", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    first_unix = @first_unix
    {:ok, first_relative} = StorageLayout.archive_fmp4_relative_for_unix(first_unix + 8)
    {:ok, second_relative} = StorageLayout.archive_fmp4_relative_for_unix(first_unix + 12)

    first = write_fmp4(segments_root, camera_name, first_relative, 100)
    second = write_fmp4(segments_root, camera_name, second_relative, 200)
    first_hls_relative = String.trim_trailing(first_relative, ".fmp4") <> ".mp4"
    second_hls_relative = String.trim_trailing(second_relative, ".fmp4") <> ".mp4"
    first_proxy = "/#{camera_name}/archive-segment/#{first_hls_relative}?base_us=0&frag_seq=0"

    second_proxy =
      "/#{camera_name}/archive-segment/#{second_hls_relative}?base_us=4000000&frag_seq=1"

    SegmentIndex.archive_changed(camera_name, :test)
    wait_for_entries(camera_name, 4)

    conn = conn(:get, "/#{camera_name}/index-#{first_unix + 8}-8.fmp4.m3u8") |> Router.call([])

    assert conn.status == 200

    assert conn.resp_body =~
             ~s(#EXT-X-MAP:URI="#{first_proxy}",BYTERANGE=)

    assert conn.resp_body =~
             ~s(#{first_proxy}\n#EXT-X-DISCONTINUITY\n#EXT-X-MAP:URI="#{second_proxy}",BYTERANGE=)

    assert conn.resp_body =~ "#EXT-X-BYTERANGE:#{first.media_length}@#{first.init_length}"
    assert conn.resp_body =~ "#EXT-X-BYTERANGE:#{second.media_length}@#{second.init_length}"
    assert conn.resp_body |> String.split("#EXT-X-BYTERANGE:") |> length() == 3
    assert conn.resp_body =~ first_proxy
    assert conn.resp_body =~ second_proxy

    init_conn =
      conn(:get, first_proxy)
      |> put_req_header("range", "bytes=0-#{first.init_length - 1}")
      |> Router.call([])

    assert init_conn.status == 206
    assert byte_size(init_conn.resp_body) == first.init_length

    second_media_start = second.init_length
    second_media_end = second.init_length + second.media_length - 1

    segment_conn =
      conn(:get, second_proxy)
      |> put_req_header("range", "bytes=#{second_media_start}-#{second_media_end}")
      |> Router.call([])

    assert segment_conn.status == 206
    assert segment_conn.resp_body =~ <<360_000::64>>
    refute segment_conn.resp_body =~ <<200::64>>
  end

  test "serves diagnostic whole-file archive playlist with virtual segment slices", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    first_unix = @first_unix
    {:ok, first_relative} = StorageLayout.archive_fmp4_relative_for_unix(first_unix + 8)
    {:ok, second_relative} = StorageLayout.archive_fmp4_relative_for_unix(first_unix + 12)

    first = write_fmp4(segments_root, camera_name, first_relative, 100)
    _second = write_fmp4(segments_root, camera_name, second_relative, 200)

    SegmentIndex.archive_changed(camera_name, :test)
    wait_for_entries(camera_name, 4)

    conn =
      conn(:get, "/#{camera_name}/index-#{first_unix + 8}-8.fmp4.m3u8?mode=whole-file")
      |> Router.call([])

    assert conn.status == 200
    refute conn.resp_body =~ "#EXT-X-BYTERANGE"
    refute conn.resp_body =~ "BYTERANGE="

    [_, init_url] = Regex.run(~r/#EXT-X-MAP:URI="([^"]+)"/, conn.resp_body)
    [[media_url] | _rest] = Regex.scan(~r/^\/dvr_segment_part\?[^\n]+$/m, conn.resp_body)

    init_params = init_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    media_params = media_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()

    assert init_params["part"] == "init"
    assert media_params["part"] == "media"
    assert media_params["offset"] == Integer.to_string(first.init_length)
    assert media_params["length"] == Integer.to_string(first.media_length)

    fmp4 = File.read!(Path.join([segments_root, camera_name, first_relative]))

    init_conn = conn(:get, init_url) |> Router.call([])

    assert init_conn.status == 200
    assert init_conn.resp_body == binary_part(fmp4, 0, first.init_length)

    init_cached_conn = conn(:get, init_url) |> Router.call([])

    assert init_cached_conn.status == 200
    assert init_cached_conn.resp_body == init_conn.resp_body
    assert SegmentPartCache.stats().hits >= 1

    media_conn = conn(:get, media_url) |> Router.call([])

    assert media_conn.status == 200
    assert media_conn.resp_body == binary_part(fmp4, first.init_length, first.media_length)
  end

  test "serves ranged preview response", %{camera_name: camera_name} do
    conn =
      conn(:get, "/#{camera_name}/preview.mp4")
      |> put_req_header("range", "bytes=0-2")
      |> Router.call([])

    assert conn.status == 206
    assert conn.resp_body == "pre"
    assert get_resp_header(conn, "content-type") == ["video/mp4"]
    assert get_resp_header(conn, "accept-ranges") == ["bytes"]
    assert get_resp_header(conn, "content-range") == ["bytes 0-2/7"]
    assert get_resp_header(conn, "content-length") == ["3"]
  end

  test "falls back to nearby preview in the same hour", %{camera_name: camera_name} do
    conn = conn(:get, "/#{camera_name}/2024/02/28/10/07/00-preview.mp4") |> Router.call([])

    assert conn.status == 200
    assert conn.resp_body == "preview"
  end

  test "serves immutable cache headers for immutable dvr assets", %{
    camera_name: camera_name,
    segments_root: segments_root
  } do
    versioned_init = "init-1709114400.mp4"
    File.write!(Path.join([segments_root, camera_name, versioned_init]), "init")

    segment_conn =
      conn(:get, "/dvr/#{camera_name}/#{@first_relative}")
      |> Router.call([])

    assert get_resp_header(segment_conn, "cache-control") == [
             "public, max-age=31536000, immutable"
           ]

    versioned_init_conn = conn(:get, "/dvr/#{camera_name}/#{versioned_init}") |> Router.call([])

    assert get_resp_header(versioned_init_conn, "cache-control") == [
             "public, max-age=31536000, immutable"
           ]
  end

  defp wait_for_entries(camera_name, min_count, attempts \\ 50)

  defp wait_for_entries(_camera_name, _min_count, 0), do: :ok

  defp wait_for_entries(camera_name, min_count, attempts) do
    snapshot = SegmentIndex.live_entries(camera_name, 0)

    if snapshot.total_count >= min_count do
      :ok
    else
      Process.sleep(20)
      wait_for_entries(camera_name, min_count, attempts - 1)
    end
  end

  defp wait_for_latest_basename(camera_name, basename, attempts \\ 50)

  defp wait_for_latest_basename(_camera_name, _basename, 0), do: :timeout

  defp wait_for_latest_basename(camera_name, basename, attempts) do
    case SegmentIndex.latest_entry(camera_name) do
      %{relative: relative} ->
        if Path.basename(relative) == basename do
          :ok
        else
          Process.sleep(20)
          wait_for_latest_basename(camera_name, basename, attempts - 1)
        end

      _other ->
        Process.sleep(20)
        wait_for_latest_basename(camera_name, basename, attempts - 1)
    end
  end

  defp event_iso(unix), do: unix |> DateTime.from_unix!() |> DateTime.to_iso8601()

  defp write_archive_fmp4_segment_at_unix(segments_root, camera_name, unix) do
    datetime = DateTime.from_unix!(unix)

    hour_path =
      Path.join([
        segments_root,
        camera_name,
        Integer.to_string(datetime.year),
        pad2(datetime.month),
        pad2(datetime.day),
        pad2(datetime.hour)
      ])

    File.mkdir_p!(hour_path)
    path = Path.join(hour_path, "#{unix * 1_000}.fmp4")
    File.write!(path, "segment")
    path
  end

  defp pad2(value), do: value |> Integer.to_string() |> String.pad_leading(2, "0")

  defp put_current_ffprobe(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "ok",
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "hevc",
          "profile" => "Main",
          "level" => "123",
          "width" => "1920",
          "height" => "1080",
          "avg_frame_rate" => "25/1",
          "bit_rate" => "3000000"
        },
        %{"codec_type" => "audio", "codec_name" => "aac", "bit_rate" => "128000"}
      ],
      format: %{"bit_rate" => "3128000"}
    })
  end

  defp put_recent_ffprobe_error(%Camera{} = camera) do
    FFprobeStore.complete(camera.name, camera.source, %{
      status: "error",
      source: camera.source,
      error: "test ffprobe cache miss throttle"
    })
  end

  defp write_hvcc_init(segments_root, camera_name) do
    _ = {segments_root, camera_name}
    :ok
  end

  defp write_fmp4(segments_root, camera_name, relative, base_decode_time) do
    path = Path.join([segments_root, camera_name, relative])
    File.mkdir_p!(Path.dirname(path))

    ftyp = box("ftyp", "isom")
    moov = box("moov", ["metadata", hvcc_payload()])
    styp = box("styp", "msdh")

    moof =
      box(
        "moof",
        box("mfhd", <<0, 0, 0, 0, 1::32>>) <>
          box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>))
      )

    mdat = box("mdat", "media")

    File.write!(path, [ftyp, moov, styp, moof, mdat])

    %{
      init_length: byte_size(ftyp) + byte_size(moov),
      media_length: byte_size(styp) + byte_size(moof) + byte_size(mdat)
    }
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end

  defp hvcc_payload do
    [
      "hvcC",
      <<
        1,
        0x21,
        0x40,
        0x00,
        0x00,
        0x00,
        0x90,
        0x00,
        0x00,
        0x00,
        0x00,
        0x00,
        150
      >>
    ]
  end

  defp clear_segment_index_native_resource(camera_name) do
    :sys.replace_state(Names.segment_index(camera_name), fn state ->
      %{state | native_resource: nil}
    end)
  end

  defp with_protected_version(fun) when is_function(fun, 0) do
    old_version_info_path = Application.fetch_env(:sesame_dvr, :version_info_path)

    path =
      Path.join(
        System.tmp_dir!(),
        "sms_router_version_#{System.unique_integer([:positive])}.json"
      )

    File.write!(path, Jason.encode!(@license_version))
    Application.put_env(:sesame_dvr, :version_info_path, path)

    try do
      fun.()
    after
      restore_app_env(:version_info_path, old_version_info_path)
      File.rm(path)
    end
  end

  defp configure_license_guard!(features, opts \\ []) do
    old_state = :sys.get_state(LicenseGuard)
    {private_key, public_key} = rsa_key_pair()

    license_path =
      write_license_document(
        valid_license_document(private_key, features, Keyword.get(opts, :limits))
      )

    lease_opts =
      case Keyword.get(opts, :lease, :not_configured) do
        :none ->
          [
            path: missing_license_path("sms_missing_license_lease"),
            required: false,
            now: @license_now,
            version_info: @license_version
          ]

        :not_configured ->
          [
            path: missing_license_path("sms_missing_license_lease"),
            required: false,
            now: @license_now,
            version_info: @license_version
          ]

        %{features: lease_features, valid_until: valid_until} ->
          lease_path =
            write_license_document(valid_lease_document(private_key, lease_features, valid_until))

          [
            path: lease_path,
            required: true,
            now: @license_now,
            version_info: @license_version,
            grace_period_seconds: Keyword.get(opts, :grace_period_seconds, 86_400)
          ]
      end

    :sys.replace_state(LicenseGuard, fn state ->
      %{
        state
        | status_opts: [
            path: license_path,
            required: true,
            fingerprint: "host-fp",
            now: @license_now,
            public_key: public_key,
            version_info: @license_version
          ],
          lease_opts: lease_opts,
          refresh_interval_ms: 0
      }
    end)

    LicenseGuard.refresh()

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn state ->
        %{
          state
          | status_opts: old_state.status_opts,
            lease_opts: old_state.lease_opts,
            refresh_interval_ms: old_state.refresh_interval_ms
        }
      end)

      LicenseGuard.refresh()
    end)
  end

  defp valid_license_document(private_key, features, limits) do
    payload =
      %{
        "schema" => "sesame-dvr-license-v2",
        "licenseId" => "lic-router-test",
        "customerId" => "customer-test",
        "serverName" => "router-test",
        "fingerprints" => ["host-fp"],
        "issuedAt" => "2026-04-28T00:00:00Z",
        "keyId" => "production-test",
        "features" => features,
        "artifact" => %{"channels" => ["bootstrap-customer-specific"], "protected" => true}
      }
      |> maybe_put_limits(limits)

    License.build_document(payload, private_key)
  end

  defp maybe_put_limits(payload, limits) when is_map(limits),
    do: Map.put(payload, "limits", limits)

  defp maybe_put_limits(payload, _limits), do: payload

  defp valid_lease_document(private_key, features, valid_until) do
    License.build_document(
      %{
        "schema" => LicenseLease.schema(),
        "licenseId" => "lic-router-test",
        "fingerprint" => "host-fp",
        "features" => features,
        "issuedAt" => "2026-04-28T11:00:00Z",
        "validUntil" => valid_until,
        "buildChannel" => "bootstrap-customer-specific",
        "keyId" => "production-test"
      },
      private_key
    )
  end

  defp write_license_document(document) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_router_license_#{System.unique_integer([:positive])}.json"
      )

    File.write!(path, Jason.encode!(document))
    on_exit(fn -> File.rm(path) end)
    path
  end

  defp missing_license_path(prefix) do
    Path.join(System.tmp_dir!(), "#{prefix}_#{System.unique_integer([:positive])}.json")
  end

  defp add_backup_stream(name) do
    backup = %Camera{
      name: name,
      source: "rtsp://example.invalid/#{name}",
      enabled: false,
      failover: %Camera.Failover{
        mode: "backup",
        peer_url: "https://master.example.invalid/api/failover/streams/cam1?token=viewer-token"
      }
    }

    :sys.replace_state(Store, fn config ->
      %{config | cameras: [backup | Enum.reject(config.cameras, &(&1.name == name))]}
    end)
  end

  defp ensure_failover_worker_started(module) do
    case Process.whereis(module) do
      pid when is_pid(pid) -> pid
      _other -> start_supervised!({module, []})
    end
  end

  defp start_auth_backend_response(body) do
    {:ok, listener} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, {_addr, port}} = :inet.sockname(listener)

    spawn_link(fn ->
      {:ok, socket} = :gen_tcp.accept(listener)
      _request = :gen_tcp.recv(socket, 0, 2_000)
      response = http_response(body)
      :ok = :gen_tcp.send(socket, response)
      :gen_tcp.close(socket)
      :gen_tcp.close(listener)
    end)

    on_exit(fn ->
      :gen_tcp.close(listener)
    end)

    "http://127.0.0.1:#{port}/auth"
  end

  defp http_response(body) do
    [
      "HTTP/1.1 200 OK\r\n",
      "content-type: application/json\r\n",
      "content-length: #{byte_size(body)}\r\n",
      "connection: close\r\n",
      "\r\n",
      body
    ]
  end

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 1024, 65_537})
    public_key = License.public_key_from_private(private_key)
    {private_key, public_key}
  end

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
