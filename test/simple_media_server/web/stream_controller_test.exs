defmodule SimpleMediaServer.Web.StreamControllerTest do
  use ExUnit.Case, async: false

  import Plug.Test

  alias SimpleMediaServer.Camera.Manager
  alias SimpleMediaServer.Camera.FFmpegLogStore
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Camera.RuntimeState
  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Config.Writer
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Web.Router

  setup do
    unique = System.unique_integer([:positive])
    dvr_root = Path.join(System.tmp_dir!(), "sms_stream_api_dvr_#{unique}")
    config_path = Path.join(System.tmp_dir!(), "sms_stream_api_config_#{unique}.json")
    rules_path = Path.join(System.tmp_dir!(), "sms_stream_api_rules_#{unique}.json")

    camera = %Camera{
      name: "api_cam_#{unique}",
      source: Path.join(dvr_root, "missing-input.mp4"),
      enabled: false
    }

    config = %Config{
      dvr_root: dvr_root,
      segment_duration: 4,
      live_window: 6,
      cleanup_interval_minutes: 5,
      cameras: [camera]
    }

    old_config_path = System.get_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH")
    old_rules_path = System.get_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH")
    old_management_token_env = System.get_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN")

    old_management_allow_remote_env =
      System.get_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE")

    old_management_token = Application.get_env(:simple_media_server, :management_token)

    old_management_allow_remote =
      Application.get_env(:simple_media_server, :management_allow_remote)

    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    System.put_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", config_path)
    System.put_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH", rules_path)
    System.delete_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN")
    System.delete_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE")
    Application.delete_env(:simple_media_server, :management_token)
    Application.delete_env(:simple_media_server, :management_allow_remote)
    :sys.replace_state(Store, fn _old_state -> config end)
    FFprobeStore.clear(camera.name)
    :ok = Manager.ensure_started(camera)

    on_exit(fn ->
      Manager.stop(camera.name)
      FFprobeStore.clear(camera.name)

      for camera <- Store.cameras() do
        Manager.stop(camera.name)
      end

      restore_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", old_config_path)
      restore_env("SIMPLE_MEDIA_SERVER_FFMPEG_ARGS_RULES_PATH", old_rules_path)
      restore_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN", old_management_token_env)
      restore_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_ALLOW_REMOTE", old_management_allow_remote_env)
      restore_app_env(:management_token, old_management_token)
      restore_app_env(:management_allow_remote, old_management_allow_remote)
      rm_rf_with_retries!(dvr_root)
      File.rm(config_path)
      File.rm(rules_path)
    end)

    {:ok, camera: camera, config_path: config_path}
  end

  test "lists and shows stream runtime status", %{camera: camera} do
    list_conn = conn(:get, "/api/streams") |> Router.call([])

    assert list_conn.status == 200
    assert %{"streams" => [stream]} = Jason.decode!(list_conn.resp_body)
    assert stream["name"] == camera.name
    assert stream["enabled"] == false
    assert stream["runtimeDesired"] == false
    assert stream["runtimeOverride"] == nil
    assert stream["supervisorRunning"] == false
    assert stream["ffmpegStartedAtUnix"] == nil
    assert stream["ffmpegUptimeSeconds"] == nil
    assert stream["ingestProducer"] == nil
    assert stream["effectiveIngestProducer"] == "ffmpeg_nif"
    refute Map.has_key?(stream, legacy_key("MirrorEnabled"))
    refute Map.has_key?(stream, legacy_key("MirrorActive"))
    refute Map.has_key?(stream, legacy_key("MirrorStats"))
    assert Map.has_key?(stream, "ffprobeSummary")

    assert %{
             "writing" => false,
             "latestUnix" => nil,
             "lagSeconds" => nil,
             "staleAfterSeconds" => 300
           } = stream["archiveStatus"]

    show_conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert show_conn.status == 200

    assert %{
             "name" => name,
             "running" => false,
             "runtimeDesired" => false,
             "runtimeOverride" => nil,
             "supervisorRunning" => false,
             "ffmpegStartedAtUnix" => nil,
             "ffmpegUptimeSeconds" => nil,
             "ingestProducer" => nil,
             "effectiveIngestProducer" => "ffmpeg_nif",
             "archiveStatus" => %{"writing" => false}
           } =
             Jason.decode!(show_conn.resp_body)

    assert name == camera.name
  end

  test "returns stream ffmpeg logs", %{camera: camera} do
    FFmpegLogStore.append(camera.name, :error, "sample ffmpeg error", %{source: "ffmpeg"})

    conn = conn(:get, "/api/streams/#{camera.name}/logs?limit=20") |> Router.call([])

    assert conn.status == 200

    assert %{"name" => name, "logs" => [%{"level" => "error", "message" => message}]} =
             Jason.decode!(conn.resp_body)

    assert name == camera.name
    assert message == "sample ffmpeg error"
  end

  test "reports source media failures when runtime is alive but no archive is indexed", %{
    camera: camera
  } do
    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: [],
      runner_pid: self()
    })

    FFprobeStore.put(camera.name, %{
      status: "error",
      timestamp: "2026-04-30T09:23:02Z",
      error: "ffprobe timed out after 60000ms"
    })

    conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveStatus" => %{
               "writing" => false,
               "reason" => "source_no_media_packets",
               "message" => message
             }
           } = Jason.decode!(conn.resp_body)

    assert message =~ "source has no media packets"
    assert message =~ "ffprobe timed out"
  end

  test "returns SimpleDVR global logs", %{camera: camera} do
    message = "sample SimpleDVR event #{System.unique_integer([:positive])}"
    EventLogStore.append(:info, message, %{source: "test", camera: camera.name})

    conn = conn(:get, "/api/logs?limit=50") |> Router.call([])

    assert conn.status == 200
    assert %{"logs" => logs} = Jason.decode!(conn.resp_body)

    assert Enum.any?(logs, fn entry ->
             entry["message"] == message and entry["source"] == "test" and
               entry["camera"] == camera.name
           end)
  end

  test "returns stream ffprobe info", %{camera: camera} do
    empty_conn = conn(:get, "/api/streams/#{camera.name}/ffprobe") |> Router.call([])

    assert empty_conn.status == 200
    assert %{"name" => name, "ffprobe" => nil} = Jason.decode!(empty_conn.resp_body)
    assert name == camera.name

    :ok =
      FFprobeStore.put(camera.name, %{
        status: "ok",
        source: camera.source,
        streams: [
          %{"codec_type" => "video", "codec_name" => "h264", "bit_rate" => "3000000"},
          %{"codec_type" => "audio", "codec_name" => "aac", "bit_rate" => "128000"}
        ],
        format: %{"format_name" => "rtsp", "bit_rate" => "3128000"}
      })

    conn = conn(:get, "/api/streams/#{camera.name}/ffprobe") |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => ^name,
             "ffprobe" => %{
               "status" => "ok",
               "streams" => [
                 %{"codec_type" => "video", "codec_name" => "h264"},
                 %{"codec_type" => "audio", "codec_name" => "aac"}
               ]
             }
           } = Jason.decode!(conn.resp_body)

    show_conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert show_conn.status == 200

    assert %{
             "ffprobeSummary" => %{
               "status" => "ok",
               "videoCodec" => "h264",
               "audioCodec" => "aac",
               "bitRate" => 3_128_000
             }
           } = Jason.decode!(show_conn.resp_body)
  end

  test "reports busy when ffprobe global limit is full", %{camera: camera} do
    :sys.replace_state(Store, fn config -> %{config | ffprobe_max_concurrency: 1} end)
    busy_name = "busy_ffprobe_#{System.unique_integer([:positive])}"

    on_exit(fn -> FFprobeStore.clear(busy_name) end)

    assert FFprobeStore.reserve(busy_name, "rtsp://example.invalid/busy", [], 60_000, 1) == :ok

    conn = conn(:post, "/api/streams/#{camera.name}/ffprobe") |> Router.call([])

    assert conn.status == 202
    assert %{"name" => name, "refresh" => "busy"} = Jason.decode!(conn.resp_body)
    assert name == camera.name
  end

  test "returns ffmpeg args recommendation from cached ffprobe", %{camera: camera} do
    :ok =
      FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
        status: "ok",
        source: camera.source,
        streams: [
          %{"codec_type" => "video", "codec_name" => "h264", "width" => 1920, "height" => 1080},
          %{"codec_type" => "audio", "codec_name" => "aac"}
        ],
        format: %{}
      })

    conn =
      conn(:get, "/api/streams/#{camera.name}/ffmpeg-args/recommendation")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => name,
             "videoCodec" => "h264",
             "audioCodec" => "aac",
             "ffmpegArgs" => [],
             "disableAudio" => false,
             "audioArgs" => [],
             "hlsAudioCompatible" => true,
             "rule" => %{"name" => "h264-hls"}
           } = Jason.decode!(conn.resp_body)

    assert name == camera.name
  end

  test "returns audio disable recommendation for HLS-incompatible audio", %{camera: camera} do
    :ok =
      FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
        status: "ok",
        source: camera.source,
        streams: [
          %{"codec_type" => "video", "codec_name" => "h264", "width" => 1920, "height" => 1080},
          %{"codec_type" => "audio", "codec_name" => "pcm_alaw"}
        ],
        format: %{}
      })

    conn =
      conn(:get, "/api/streams/#{camera.name}/ffmpeg-args/recommendation")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "audioCodec" => "pcm_alaw",
             "ffmpegArgs" => [],
             "disableAudio" => true,
             "audioArgs" => ["-an"],
             "hlsAudioCompatible" => false,
             "audioWarning" => audio_warning
           } = Jason.decode!(conn.resp_body)

    assert audio_warning =~ "Audio codec is not compatible"
  end

  test "returns disabled recommendation for incomplete video parameters", %{camera: camera} do
    :ok =
      FFprobeStore.complete(camera.name, camera.source, camera.ffmpeg_input_args, %{
        status: "ok",
        source: camera.source,
        streams: [
          %{"codec_type" => "video", "codec_name" => "h264", "width" => 0, "height" => 0},
          %{"codec_type" => "audio", "codec_name" => "aac"}
        ],
        format: %{}
      })

    conn =
      conn(:get, "/api/streams/#{camera.name}/ffmpeg-args/recommendation")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "enabled" => false,
             "videoCodec" => "h264",
             "videoParametersComplete" => false,
             "ffmpegArgs" => [],
             "warning" => warning
           } = Jason.decode!(conn.resp_body)

    assert warning =~ "Enabled will be unchecked"
  end

  test "runs bulk stream actions", %{camera: camera} do
    start_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "start", "names" => [camera.name, "missing_cam"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert start_conn.status == 202

    assert %{"id" => start_job_id, "action" => "start", "status" => "queued"} =
             Jason.decode!(start_conn.resp_body)

    assert %{"status" => "completed", "results" => results} = wait_bulk_job(start_job_id)
    assert Enum.any?(results, &(&1["name"] == camera.name and &1["status"] == "ok"))

    assert Enum.any?(
             results,
             &(&1["name"] == "missing_cam" and &1["status"] == "error" and
                 &1["error"] == "stream_not_found")
           )

    assert Enum.any?(
             results,
             &(&1["name"] == camera.name and get_in(&1, ["result", "enabled"]) == false and
                 get_in(&1, ["result", "runtimeOverride"]) == "started")
           )

    assert {:ok, %{enabled: false}} = Store.fetch_camera(camera.name)

    stop_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "stop", "names" => [camera.name]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert stop_conn.status == 202

    assert %{"id" => stop_job_id, "action" => "stop"} = Jason.decode!(stop_conn.resp_body)

    assert %{"status" => "completed", "results" => [%{"status" => "ok", "result" => stop_result}]} =
             wait_bulk_job(stop_job_id)

    assert stop_result["enabled"] == false
    assert stop_result["runtimeDesired"] == false
    assert stop_result["runtimeOverride"] == "stopped"
    assert {:ok, %{enabled: false}} = Store.fetch_camera(camera.name)

    enable_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "enable", "names" => [camera.name]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert enable_conn.status == 202

    assert %{"id" => enable_job_id, "action" => "enable"} = Jason.decode!(enable_conn.resp_body)

    assert %{
             "status" => "completed",
             "results" => [%{"status" => "ok", "result" => enable_result}]
           } =
             wait_bulk_job(enable_job_id)

    assert enable_result["enabled"] == true
    assert enable_result["runtimeDesired"] == true
    assert enable_result["runtimeOverride"] == nil
    assert {:ok, %{enabled: true}} = Store.fetch_camera(camera.name)

    disable_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "disable", "names" => [camera.name]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert disable_conn.status == 202

    assert %{"id" => disable_job_id, "action" => "disable"} =
             Jason.decode!(disable_conn.resp_body)

    assert %{"status" => "completed", "results" => [%{"status" => "ok"}]} =
             wait_bulk_job(disable_job_id)

    assert {:ok, %{enabled: false}} = Store.fetch_camera(camera.name)
  end

  test "returns bulk job status" do
    conn = conn(:get, "/api/streams/bulk/missing-job") |> Router.call([])

    assert conn.status == 404
    assert %{"error" => "bulk_job_not_found"} = Jason.decode!(conn.resp_body)
  end

  test "rejects invalid bulk stream actions" do
    empty_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "start", "names" => []})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert empty_conn.status == 400
    assert %{"error" => "empty_bulk_selection"} = Jason.decode!(empty_conn.resp_body)

    invalid_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{"action" => "restart", "names" => ["cam1"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert invalid_conn.status == 422
    assert %{"error" => "invalid_bulk_action"} = Jason.decode!(invalid_conn.resp_body)
  end

  test "adds, modifies, starts, stops, enables, disables, and deletes a stream", %{
    config_path: config_path
  } do
    name = "hot.cam_#{System.unique_integer([:positive])}"
    srs_name = String.replace(name, ".", "-")

    create_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "source" => Path.join(System.tmp_dir!(), "missing-new-input.mp4"),
          "enabled" => false,
          "retentionDays" => "6h",
          "ingestProducer" => "ffmpeg",
          "authMode" => "static",
          "authToken" => "stream-secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    assert %{
             "name" => ^name,
             "enabled" => false,
             "supervisorRunning" => false,
             "ingestProducer" => "ffmpeg",
             "effectiveIngestProducer" => "ffmpeg",
             "authMode" => "static",
             "authToken" => "stream-secret"
           } =
             Jason.decode!(create_conn.resp_body)

    assert {:ok, added} = Store.fetch_camera(name)
    assert added.retention_days == 0.25
    assert added.ingest_producer == "ffmpeg"
    assert added.auth_mode == "static"
    assert added.auth_token == "stream-secret"

    update_conn =
      conn(
        :put,
        "/api/streams/#{name}",
        Jason.encode!(%{
          "source" => Path.join(System.tmp_dir!(), "missing-updated-input.mp4"),
          "audioArgs" => ["-an"],
          "retensionDays" => "180m",
          "rtmpPushUrl" => "rtmp://127.0.0.1/live/#{name}",
          "ingestProducer" => nil,
          "authMode" => "authBackend",
          "authToken" => nil
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "source" => updated_source,
             "audioArgs" => ["-an"],
             "rtmpPushUrl" => updated_rtmp,
             "ingestProducer" => nil,
             "effectiveIngestProducer" => "ffmpeg_nif",
             "srsStreamName" => srs_stream_name,
             "authMode" => "authBackend",
             "authToken" => nil
           } =
             Jason.decode!(update_conn.resp_body)

    assert String.ends_with?(updated_source, "missing-updated-input.mp4")
    assert updated_rtmp == "rtmp://127.0.0.1/live/#{srs_name}"
    assert srs_stream_name == srs_name

    assert {:ok, updated} = Store.fetch_camera(name)
    assert String.ends_with?(updated.source, "missing-updated-input.mp4")
    assert updated.audio_args == ["-an"]
    assert updated.retention_days == 0.125
    assert updated.ingest_producer == nil
    assert updated.auth_mode == "authBackend"
    assert updated.auth_token == nil

    start_conn = conn(:post, "/api/streams/#{name}/start") |> Router.call([])

    assert start_conn.status == 200

    assert %{
             "enabled" => false,
             "runtimeDesired" => true,
             "runtimeOverride" => "started",
             "supervisorRunning" => true
           } = Jason.decode!(start_conn.resp_body)

    assert {:ok, %{enabled: false}} = Store.fetch_camera(name)

    stop_conn = conn(:post, "/api/streams/#{name}/stop") |> Router.call([])

    assert stop_conn.status == 200

    assert %{
             "enabled" => false,
             "runtimeDesired" => false,
             "runtimeOverride" => "stopped",
             "supervisorRunning" => false
           } =
             Jason.decode!(stop_conn.resp_body)

    assert {:ok, %{enabled: false}} = Store.fetch_camera(name)

    enable_conn = conn(:post, "/api/streams/#{name}/enable") |> Router.call([])

    assert enable_conn.status == 200

    assert %{
             "enabled" => true,
             "runtimeDesired" => true,
             "runtimeOverride" => nil,
             "supervisorRunning" => true
           } = Jason.decode!(enable_conn.resp_body)

    assert {:ok, %{enabled: true}} = Store.fetch_camera(name)

    disable_conn = conn(:post, "/api/streams/#{name}/disable") |> Router.call([])

    assert disable_conn.status == 200

    assert %{
             "enabled" => false,
             "runtimeDesired" => false,
             "runtimeOverride" => nil,
             "supervisorRunning" => false
           } = Jason.decode!(disable_conn.resp_body)

    assert {:ok, %{enabled: false}} = Store.fetch_camera(name)

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert Enum.any?(persisted["cameras"], &(&1["name"] == name and &1["enabled"] == false))

    delete_conn = conn(:delete, "/api/streams/#{name}") |> Router.call([])

    assert delete_conn.status == 200
    assert %{"name" => ^name, "deleted" => true} = Jason.decode!(delete_conn.resp_body)
    assert :error = Store.fetch_camera(name)
  end

  test "metadata-only stream updates do not restart ingest", %{camera: camera} do
    EventLogStore.clear()
    assert [] = EventLogStore.list(10)

    update_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "retensionDays" => "180m",
          "authMode" => "static",
          "authToken" => "stream-secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "retentionDays" => 0.125,
             "authMode" => "static",
             "authToken" => "stream-secret",
             "supervisorRunning" => false
           } = Jason.decode!(update_conn.resp_body)

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.retention_days == 0.125
    assert updated.auth_mode == "static"
    assert updated.auth_token == "stream-secret"

    events = EventLogStore.list(20)

    assert Enum.any?(events, fn entry ->
             entry.event == "stream_modified" and entry.camera == camera.name and
               entry.restartIngest == false
           end)

    refute Enum.any?(events, fn entry ->
             entry.event in [
               "camera_supervisor_stopped",
               "camera_supervisor_started",
               "segment_index_stopped",
               "segment_index_started"
             ]
           end)
  end

  test "rejects invalid stream payloads" do
    conn =
      conn(:post, "/api/streams", "[]")
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 400
    assert %{"error" => "json_object_required"} = Jason.decode!(conn.resp_body)
  end

  test "rejects invalid retention duration" do
    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "bad_retention",
          "source" => "rtsp://example.invalid/stream",
          "retentionDays" => "ten days"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422
    assert %{"error" => "invalid_stream", "reason" => reason} = Jason.decode!(conn.resp_body)
    assert reason =~ "invalid_retention_days"
  end

  test "reads and updates global admin config", %{config_path: config_path} do
    show_conn = conn(:get, "/api/config") |> Router.call([])

    assert show_conn.status == 200

    assert %{
             "authBackendUrl" => nil,
             "dvrRoot" => dvr_root,
             "ingestProducer" => "ffmpeg_nif",
             "previewJpegEnabled" => false,
             "rtmpPushEnabled" => true,
             "segmentDuration" => 4
           } = Jason.decode!(show_conn.resp_body)

    assert dvr_root == Store.get().dvr_root

    update_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "authBackendUrl" => "https://auth.example.test/play",
          "ingestProducer" => "ffmpeg",
          "previewJpegEnabled" => true,
          "rtmpPushEnabled" => false,
          "segmentDuration" => 6.5,
          "previewEnabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "authBackendUrl" => "https://auth.example.test/play",
             "ingestProducer" => "ffmpeg",
             "previewJpegEnabled" => true,
             "rtmpPushEnabled" => false,
             "segmentDuration" => 6.5,
             "previewEnabled" => false
           } = Jason.decode!(update_conn.resp_body)

    assert Store.get().auth_backend_url == "https://auth.example.test/play"
    assert Store.get().ingest_producer == "ffmpeg"
    assert Store.get().preview_jpeg_enabled == true
    assert Store.get().rtmp_push_enabled == false
    assert Store.get().segment_duration == 6.5
    assert Store.get().preview_enabled == false

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert persisted["authBackendUrl"] == "https://auth.example.test/play"
    assert persisted["ingestProducer"] == "ffmpeg"
    assert persisted["previewJpegEnabled"] == true
    assert persisted["rtmpPushEnabled"] == false
    assert persisted["segmentDuration"] == 6.5
    assert persisted["previewEnabled"] == false
    refute Map.has_key?(persisted, legacy_key("MirrorEnabled"))
    refute Map.has_key?(persisted, legacy_key("PruneMirroredLegacyEnabled"))
    refute Map.has_key?(persisted, legacy_key("PruneMirroredLegacyMinAgeSeconds"))
    assert is_list(persisted["cameras"])
  end

  test "rejects unknown global admin config fields" do
    conn =
      conn(:patch, "/api/config", Jason.encode!(%{"cameras" => []}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{"error" => "unknown_global_config_fields", "fields" => ["cameras"]} =
             Jason.decode!(conn.resp_body)
  end

  test "rejects removed archive mirror global config fields" do
    field = legacy_key("MirrorEnabled")

    conn =
      conn(:patch, "/api/config", Jason.encode!(%{field => true}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{"error" => "unknown_global_config_fields", "fields" => [^field]} =
             Jason.decode!(conn.resp_body)
  end

  test "rejects unsupported global ingest producer values" do
    conn =
      conn(:patch, "/api/config", Jason.encode!(%{"ingestProducer" => "membrane"}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422
    assert %{"error" => "invalid_global_config_value"} = Jason.decode!(conn.resp_body)
  end

  test "rejects management requests forwarded from non-local clients" do
    conn =
      conn(:get, "/api/streams")
      |> Plug.Conn.put_req_header("x-forwarded-for", "203.0.113.10")
      |> Router.call([])

    assert conn.status == 403
    assert %{"error" => "management_api_local_only"} = Jason.decode!(conn.resp_body)
  end

  test "requires configured management token" do
    Application.put_env(:simple_media_server, :management_token, "secret-token")

    without_token = conn(:get, "/api/streams") |> Router.call([])

    assert without_token.status == 401
    assert %{"error" => "management_api_unauthorized"} = Jason.decode!(without_token.resp_body)

    bad_token =
      conn(:get, "/api/streams")
      |> Plug.Conn.put_req_header("authorization", "Bearer wrong-token")
      |> Router.call([])

    assert bad_token.status == 401

    with_token =
      conn(:get, "/api/streams")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Router.call([])

    assert with_token.status == 200
  end

  test "remote management requires explicit allow flag and token" do
    denied =
      conn(:get, "/api/streams")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert denied.status == 403

    Application.put_env(:simple_media_server, :management_allow_remote, true)

    no_token =
      conn(:get, "/api/streams")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert no_token.status == 401

    Application.put_env(:simple_media_server, :management_token, "secret-token")

    allowed =
      conn(:get, "/api/streams")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Plug.Conn.put_req_header("x-management-token", "secret-token")
      |> Router.call([])

    assert allowed.status == 200
  end

  defp put_json_content_type(conn) do
    Plug.Conn.put_req_header(conn, "content-type", "application/json")
  end

  defp wait_bulk_job(job_id, attempts \\ 50)

  defp wait_bulk_job(job_id, 0) do
    flunk("bulk job #{job_id} did not finish")
  end

  defp wait_bulk_job(job_id, attempts) do
    conn = conn(:get, "/api/streams/bulk/#{job_id}") |> Router.call([])
    assert conn.status == 200
    job = Jason.decode!(conn.resp_body)

    if job["status"] in ["queued", "running"] do
      Process.sleep(25)
      wait_bulk_job(job_id, attempts - 1)
    else
      job
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:simple_media_server, key)
  defp restore_app_env(key, value), do: Application.put_env(:simple_media_server, key, value)

  defp legacy_key(suffix), do: "ems" <> "Lite" <> suffix

  defp rm_rf_with_retries!(path, attempts \\ 5)

  defp rm_rf_with_retries!(path, 1), do: File.rm_rf!(path)

  defp rm_rf_with_retries!(path, attempts) do
    File.rm_rf!(path)
  rescue
    File.Error ->
      Process.sleep(25)
      rm_rf_with_retries!(path, attempts - 1)
  end
end
