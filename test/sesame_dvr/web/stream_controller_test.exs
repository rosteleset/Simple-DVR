defmodule SesameDvr.Web.StreamControllerTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog
  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Camera.Manager
  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.ManagementToken
  alias SesameDvr.Web.Router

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

    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")
    old_rules_path = System.get_env("SESAME_DVR_FFMPEG_ARGS_RULES_PATH")
    old_state_dir = System.get_env("SESAME_DVR_STATE_DIR")
    old_env_file = System.get_env("SESAME_DVR_ENV_FILE")
    old_management_token_env = System.get_env("SESAME_DVR_MANAGEMENT_TOKEN")

    old_management_allow_remote_env =
      System.get_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE")

    old_management_token = Application.get_env(:sesame_dvr, :management_token)

    old_management_allow_remote =
      Application.get_env(:sesame_dvr, :management_allow_remote)

    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)
    System.put_env("SESAME_DVR_FFMPEG_ARGS_RULES_PATH", rules_path)
    System.delete_env("SESAME_DVR_STATE_DIR")
    System.delete_env("SESAME_DVR_ENV_FILE")
    System.delete_env("SESAME_DVR_MANAGEMENT_TOKEN")
    System.delete_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE")
    Application.delete_env(:sesame_dvr, :management_token)
    Application.delete_env(:sesame_dvr, :management_allow_remote)
    :sys.replace_state(Store, fn _old_state -> config end)
    FFmpegLogStore.clear(camera.name)
    FFprobeStore.clear(camera.name)
    :ok = Manager.ensure_started(camera)

    on_exit(fn ->
      Manager.stop(camera.name)
      FFmpegLogStore.clear(camera.name)
      FFprobeStore.clear(camera.name)

      for camera <- Store.cameras() do
        Manager.stop(camera.name)
      end

      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      restore_env("SESAME_DVR_FFMPEG_ARGS_RULES_PATH", old_rules_path)
      restore_env("SESAME_DVR_STATE_DIR", old_state_dir)
      restore_env("SESAME_DVR_ENV_FILE", old_env_file)
      restore_env("SESAME_DVR_MANAGEMENT_TOKEN", old_management_token_env)
      restore_env("SESAME_DVR_MANAGEMENT_ALLOW_REMOTE", old_management_allow_remote_env)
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
    assert stream["ingestStats"] == %{}

    assert stream["warningStatus"] == %{
             "active" => false,
             "count" => 0,
             "sources" => [],
             "windowSeconds" => 300
           }

    refute Map.has_key?(stream, legacy_key("MirrorEnabled"))
    refute Map.has_key?(stream, legacy_key("MirrorActive"))
    refute Map.has_key?(stream, legacy_key("MirrorStats"))
    assert Map.has_key?(stream, "ffprobeSummary")

    assert %{
             "archiveFresh" => false,
             "activeWriting" => false,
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
             "archiveStatus" => %{"archiveFresh" => false, "activeWriting" => false}
           } =
             Jason.decode!(show_conn.resp_body)

    assert name == camera.name
  end

  test "lists streams when sharded segment index has no camera state", %{camera: camera} do
    old_process_model = Application.get_env(:sesame_dvr, :segment_index_process_model)
    old_shards = Application.get_env(:sesame_dvr, :segment_index_shards)

    Application.put_env(:sesame_dvr, :segment_index_process_model, :sharded)
    Application.put_env(:sesame_dvr, :segment_index_shards, 1)

    start_supervised!(SesameDvr.DVR.SegmentIndexStateStore)
    start_supervised!({SesameDvr.DVR.SegmentIndexShard, shard_count: 1})

    on_exit(fn ->
      restore_app_env(:segment_index_process_model, old_process_model)
      restore_app_env(:segment_index_shards, old_shards)
    end)

    conn = conn(:get, "/api/streams") |> Router.call([])

    assert conn.status == 200

    assert %{
             "streams" => [
               %{
                 "name" => name,
                 "archiveStatus" => %{
                   "latestUnix" => nil,
                   "latestVolumeId" => nil,
                   "latestRelative" => nil
                 }
               }
             ]
           } = Jason.decode!(conn.resp_body)

    assert name == camera.name
  end

  test "uploads static JPEG source into DVR root", %{camera: camera} do
    jpeg = <<0xFF, 0xD8, 0xFF, 0xD9>>

    conn =
      conn(:put, "/api/streams/#{camera.name}/static-image", jpeg)
      |> put_req_header("content-type", "image/jpeg")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => name,
             "sourceType" => "image",
             "source" => source,
             "bytes" => 4
           } = Jason.decode!(conn.resp_body)

    assert name == camera.name
    path = Path.join(Store.get().dvr_root, "static-sources/#{camera.name}.jpg")
    assert String.starts_with?(source, "#{path}?v=")
    assert File.read!(path) == jpeg
  end

  test "uploads looped video source into static sources root", %{camera: camera} do
    mp4 = <<0, 0, 0, 24, "ftyp", "isom", 0, 0, 0, 0, "isomiso2">>
    asset_name = "#{camera.name}.fallback-1"

    conn =
      conn(:put, "/api/streams/#{camera.name}/static-video?asset=#{asset_name}", mp4)
      |> put_req_header("content-type", "video/mp4")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => ^asset_name,
             "sourceType" => "video_file",
             "source" => source,
             "bytes" => byte_size
           } = Jason.decode!(conn.resp_body)

    assert byte_size == byte_size(mp4)
    path = Path.join(Store.get().dvr_root, "static-sources/#{asset_name}.loop.mp4")
    assert String.starts_with?(source, "#{path}?v=")
    assert File.read!(path) == mp4
  end

  test "supports Flussonic-compatible stream PUT with raw authorization token" do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    body = %{
      "name" => "sib.lenina18",
      "title" => "Сибай, Ленина 18",
      "named_by" => "config",
      "static" => true,
      "disabled" => true,
      "thumbnails" => %{"enabled" => "ondemand"},
      "inputs" => [
        %{
          "url" => "rtsp://10.2.252.10/user=admin&password=1024&channel=1&stream=0.sdp"
        }
      ],
      "on_play" => %{"url" => "https://ws-dev2.freedom1.ru/api/check-token"},
      "dvr" => %{"expiration" => 259_200, "reference" => "raid"},
      "segment_count" => 10,
      "segment_duration" => 4_000
    }

    conn =
      conn(:put, "/streamer/api/v3/streams/sib.lenina18", Jason.encode!(body))
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => "sib.lenina18",
             "title" => "Сибай, Ленина 18",
             "disabled" => true,
             "inputs" => [%{"url" => input_url}],
             "dvr" => %{"expiration" => 259_200, "reference" => "raid"},
             "stats" => %{"alive" => false, "bytes_in" => 0}
           } = Jason.decode!(conn.resp_body)

    assert input_url == "rtsp://10.2.252.10/user=admin&password=1024&channel=1&stream=0.sdp"

    assert {:ok, camera} = Store.fetch_camera("sib.lenina18")
    assert camera.enabled == false
    assert camera.display_name == "Сибай, Ленина 18"
    assert camera.source == input_url
    assert camera.retention_days == 3
    assert camera.auth_mode == "authBackend"
    assert Store.get().auth_backend_url == "https://ws-dev2.freedom1.ru/api/check-token"
  end

  test "supports Flussonic-compatible Basic auth on streamer API", %{camera: camera} do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    good_basic = "Basic " <> Base.encode64("flussonic:secret-token")

    conn =
      conn(:get, "/streamer/api/v3/streams/#{camera.name}")
      |> Plug.Conn.put_req_header("authorization", good_basic)
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert conn.status == 200
    assert %{"name" => name} = Jason.decode!(conn.resp_body)
    assert name == camera.name

    bad_basic = "Basic " <> Base.encode64("flussonic:wrong-token")

    rejected_conn =
      conn(:get, "/streamer/api/v3/streams/#{camera.name}")
      |> Plug.Conn.put_req_header("authorization", bad_basic)
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert rejected_conn.status == 401

    internal_api_conn =
      conn(:get, "/api/streams")
      |> Plug.Conn.put_req_header("authorization", good_basic)
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert internal_api_conn.status == 401
  end

  test "supports Flussonic-compatible base64 Bearer auth on streamer API", %{camera: camera} do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    bearer_basic = "Bearer " <> Base.encode64("admin:secret-token")
    bearer_token = "Bearer " <> Base.encode64("secret-token")

    for authorization <- [bearer_basic, bearer_token] do
      conn =
        conn(:get, "/streamer/api/v3/streams/#{camera.name}")
        |> Plug.Conn.put_req_header("authorization", authorization)
        |> Map.put(:remote_ip, {203, 0, 113, 10})
        |> Router.call([])

      assert conn.status == 200
      assert %{"name" => name} = Jason.decode!(conn.resp_body)
      assert name == camera.name
    end

    rejected_conn =
      conn(:get, "/streamer/api/v3/streams/#{camera.name}")
      |> Plug.Conn.put_req_header(
        "authorization",
        "Bearer " <> Base.encode64("admin:wrong-token")
      )
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert rejected_conn.status == 401

    for authorization <- [bearer_basic, bearer_token] do
      internal_api_conn =
        conn(:get, "/api/streams")
        |> Plug.Conn.put_req_header("authorization", authorization)
        |> Map.put(:remote_ip, {203, 0, 113, 10})
        |> Router.call([])

      assert internal_api_conn.status == 401
    end
  end

  test "logs sanitized Flussonic-compatible auth failures", %{camera: camera} do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    bad_basic = "Basic " <> Base.encode64("secret-token:wrong-token")

    log =
      capture_log(fn ->
        conn =
          conn(:get, "/streamer/api/v3/streams/#{camera.name}")
          |> Plug.Conn.put_req_header("authorization", bad_basic)
          |> Plug.Conn.put_req_header("user-agent", "go-resty/2.7.0")
          |> Map.put(:remote_ip, {203, 0, 113, 10})
          |> Router.call([])

        assert conn.status == 401
      end)

    assert log =~ "flussonic_api_auth_failed"
    assert log =~ "scheme: :basic"
    assert log =~ "username_matches_management_token: true"
    assert log =~ "password_matches_management_token: false"
    refute log =~ "secret-token"
    refute log =~ "wrong-token"
  end

  test "supports Flussonic-compatible problematic stream list filters", %{camera: camera} do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: [],
      ingest_stats: %{bytesIn: 8192, lastPacketUnixMs: System.system_time(:millisecond)},
      runner_pid: self()
    })

    conn =
      conn(
        :get,
        "/streamer/api/v3/streams?select=name&stats.alive=false&stats.running=true&limit=1000&stats.bytes_in=0"
      )
      |> Plug.Conn.put_req_header("authorization", "secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert conn.status == 200
    assert %{"streams" => streams} = Jason.decode!(conn.resp_body)
    refute Enum.any?(streams, &(&1 == %{"name" => camera.name}))

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: [],
      ingest_stats: %{bytesIn: 8192, lastPacketUnixMs: System.system_time(:millisecond) - 31_000},
      runner_pid: self()
    })

    conn =
      conn(
        :get,
        "/streamer/api/v3/streams?select=name&stats.alive=false&stats.running=true&limit=1000&stats.bytes_in=0"
      )
      |> Plug.Conn.put_req_header("authorization", "secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert conn.status == 200
    assert %{"streams" => streams} = Jason.decode!(conn.resp_body)
    assert Enum.any?(streams, &(&1 == %{"name" => camera.name}))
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

  test "marks streams with recent warning status", %{camera: camera} do
    FFmpegLogStore.append(camera.name, :warning, "sample decoder warning", %{source: "ffmpeg"})

    conn = conn(:get, "/api/streams") |> Router.call([])

    assert conn.status == 200
    assert %{"streams" => [%{"warningStatus" => warning_status}]} = Jason.decode!(conn.resp_body)

    assert warning_status["active"] == true
    assert warning_status["count"] == 1
    assert warning_status["windowSeconds"] == 300
    assert warning_status["sources"] == ["ffmpeg"]
    assert warning_status["lastLevel"] == "warning"
    assert warning_status["lastMessage"] == "sample decoder warning"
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
               "archiveFresh" => false,
               "reason" => "source_no_media_packets",
               "message" => message
             }
           } = Jason.decode!(conn.resp_body)

    assert message =~ "source has no media packets"
    assert message =~ "ffprobe timed out"
  end

  test "treats fresh live ingest activity as archive fresh while index flush lags", %{
    camera: camera
  } do
    now_ms = System.system_time(:millisecond)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: [],
      ingest_stats: %{bytesIn: 8192, lastPacketUnixMs: now_ms, writePacketNs: 1000},
      runner_pid: self()
    })

    conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveStatus" => %{
               "archiveFresh" => true,
               "activeWriting" => false,
               "reason" => nil,
               "message" => nil,
               "latestUnix" => nil
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "does not treat old live ingest activity as archive fresh", %{camera: camera} do
    now_ms = System.system_time(:millisecond)

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: [],
      ingest_stats: %{bytesIn: 8192, lastPacketUnixMs: now_ms - 31_000, writePacketNs: 1000},
      runner_pid: self()
    })

    conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveStatus" => %{
               "archiveFresh" => false,
               "reason" => "no_valid_archive_segments"
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "reports current archive write volume from runtime args", %{camera: camera} do
    config = Store.get()
    segment_pattern = Path.join(config.dvr_root, "segments/#{camera.name}/%Y/%m/%d/%H/%s.fmp4")

    RuntimeState.put_status(camera.name, %{
      enabled: true,
      running: true,
      restarting: false,
      os_pid: nil,
      ffmpeg_started_at_unix: System.system_time(:second),
      last_args: ["ffmpeg_nif", "--hls-segment-filename", segment_pattern],
      ingest_producer: "ffmpeg_nif",
      runner_pid: self()
    })

    conn = conn(:get, "/api/streams/#{camera.name}") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveStatus" => %{
               "currentWriteVolumeId" => "default",
               "currentWritePath" => ^segment_pattern
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "returns Sesame DVR global logs", %{camera: camera} do
    message = "sample Sesame DVR event #{System.unique_integer([:positive])}"
    EventLogStore.append(:info, message, %{source: "test", camera: camera.name})

    conn = conn(:get, "/api/logs?limit=50") |> Router.call([])

    assert conn.status == 200
    assert %{"logs" => logs} = Jason.decode!(conn.resp_body)

    assert Enum.any?(logs, fn entry ->
             entry["message"] == message and entry["source"] == "test" and
               entry["camera"] == camera.name
           end)
  end

  test "returns ONVIF runtime logs in Sesame DVR global logs", %{camera: camera} do
    local_message = "local DVR event #{System.unique_integer([:positive])}"
    remote_message = "remote ONVIF event #{System.unique_integer([:positive])}"
    local_timestamp = DateTime.utc_now() |> DateTime.to_iso8601()
    remote_timestamp = DateTime.utc_now() |> DateTime.add(1, :second) |> DateTime.to_iso8601()

    EventLogStore.append(:info, local_message, %{
      source: "test",
      camera: camera.name,
      timestamp: local_timestamp
    })

    remote_body =
      Jason.encode!(%{
        logs: [
          %{
            timestamp: remote_timestamp,
            level: "info",
            source: "onvif",
            message: remote_message,
            event: "onvif_test"
          }
        ]
      })

    {port, server_task} = start_http_json_server(remote_body)

    with_runtime_proxy("http://127.0.0.1:#{port}", fn ->
      conn = conn(:get, "/api/logs?limit=50") |> Router.call([])

      assert conn.status == 200
      assert %{"logs" => logs} = Jason.decode!(conn.resp_body)

      assert Enum.any?(logs, &(&1["message"] == local_message and &1["source"] == "test"))
      assert Enum.any?(logs, &(&1["message"] == remote_message and &1["source"] == "onvif"))
    end)

    Task.await(server_task, 1_000)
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

    assert FFprobeStore.reserve(busy_name, "rtsp://example.invalid/busy", 60_000, 1) == :ok

    conn = conn(:post, "/api/streams/#{camera.name}/ffprobe") |> Router.call([])

    assert conn.status == 202
    assert %{"name" => name, "refresh" => "busy"} = Jason.decode!(conn.resp_body)
    assert name == camera.name
  end

  test "does not expose ffprobe-based ffmpeg args recommendation", %{camera: camera} do
    recommendation_conn =
      conn(:get, "/api/streams/#{camera.name}/ffmpeg-args/recommendation")
      |> Router.call([])

    rules_conn = conn(:get, "/api/ffmpeg-args-rules") |> Router.call([])

    assert recommendation_conn.status == 404
    assert rules_conn.status == 404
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

  test "adds UDP multicast stream source through API" do
    name = "multicast.cam_#{System.unique_integer([:positive])}"

    source =
      "udp://@239.10.10.10:5000?localaddr=192.168.0.1&overrun_nonfatal=1&fifo_size=5000000"

    create_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "sourceType" => "udp_multicast",
          "source" => source,
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    assert %{
             "name" => ^name,
             "sourceType" => "udp_multicast",
             "source" => ^source,
             "enabled" => false
           } = Jason.decode!(create_conn.resp_body)

    assert {:ok, added} = Store.fetch_camera(name)
    assert added.source_type == "udp_multicast"
    assert added.source == source

    invalid_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "#{name}_bad",
          "sourceType" => "udp_multicast",
          "source" => "udp://192.168.8.10:5000",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert invalid_conn.status == 422

    assert %{"error" => "invalid_stream", "reason" => reason} =
             Jason.decode!(invalid_conn.resp_body)

    assert reason =~ "invalid_udp_multicast_source"
  end

  test "adds UDP multicast passthrough stream source through API" do
    name = "udp_ts.cam_#{System.unique_integer([:positive])}"
    source = "udp://@239.10.10.10:5000?localaddr=192.168.0.1"

    create_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "sourceType" => "udp_multicast_passthrough",
          "source" => source,
          "enabled" => false,
          "timelapseEnabled" => true,
          "eventArchiveRetentionEnabled" => true
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    assert %{
             "name" => ^name,
             "sourceType" => "udp_multicast_passthrough",
             "source" => ^source,
             "enabled" => false,
             "timelapseEnabled" => false,
             "eventArchiveRetentionEnabled" => false
           } = Jason.decode!(create_conn.resp_body)

    assert {:ok, added} = Store.fetch_camera(name)
    assert added.source_type == "udp_multicast_passthrough"
    assert added.source == source

    invalid_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "#{name}_bad",
          "sourceType" => "udp_multicast_passthrough",
          "source" => "udp://192.168.8.10:5000",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert invalid_conn.status == 422

    assert %{"error" => "invalid_stream", "reason" => reason} =
             Jason.decode!(invalid_conn.resp_body)

    assert reason =~ "invalid_udp_multicast_passthrough_source"
  end

  test "adds, modifies, starts, stops, enables, disables, and deletes a stream", %{
    config_path: config_path
  } do
    name = "hot.cam_#{System.unique_integer([:positive])}"

    create_conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "displayName" => "Горячий поток",
          "source" => Path.join(System.tmp_dir!(), "missing-new-input.mp4"),
          "enabled" => false,
          "archiveEnabled" => false,
          "retentionDays" => "6h",
          "eventArchiveRetentionEnabled" => true,
          "eventArchiveMaxBytes" => 10_485_760,
          "eventArchiveMaxDuration" => "12h",
          "eventArchiveMaxAge" => "7d",
          "eventArchivePaddingBeforeMs" => 3_000,
          "eventArchivePaddingAfterMs" => 9_000,
          "webrtcFastStart" => true,
          "ingestProducer" => "ffmpeg_nif",
          "directArchiveVideoTimelineRepairMode" => "always",
          "authMode" => "static",
          "authToken" => "stream-secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201

    assert %{
             "name" => ^name,
             "displayName" => "Горячий поток",
             "enabled" => false,
             "archiveEnabled" => false,
             "retentionDays" => "6h",
             "eventArchiveRetentionEnabled" => true,
             "eventArchiveMaxBytes" => 10_485_760,
             "eventArchiveMaxDuration" => "12h",
             "eventArchiveMaxAge" => "7d",
             "eventArchivePaddingBeforeMs" => 3_000,
             "eventArchivePaddingAfterMs" => 9_000,
             "webrtcFastStart" => true,
             "supervisorRunning" => false,
             "ingestProducer" => "ffmpeg_nif",
             "effectiveIngestProducer" => "ffmpeg_nif",
             "directArchiveVideoTimelineRepairMode" => "always",
             "authMode" => "static",
             "authToken" => "stream-secret"
           } =
             Jason.decode!(create_conn.resp_body)

    assert {:ok, added} = Store.fetch_camera(name)
    assert added.display_name == "Горячий поток"
    assert added.archive_enabled == false
    assert added.retention_days == "6h"
    assert added.event_archive_retention_enabled == true
    assert added.event_archive_max_bytes == 10_485_760
    assert added.event_archive_max_duration == "12h"
    assert added.event_archive_max_age == "7d"
    assert added.event_archive_padding_before_ms == 3_000
    assert added.event_archive_padding_after_ms == 9_000
    assert added.webrtc_fast_start == true
    assert added.ingest_producer == "ffmpeg_nif"
    assert added.direct_archive_video_timeline_repair_mode == "always"
    assert added.auth_mode == "static"
    assert added.auth_token == "stream-secret"

    update_conn =
      conn(
        :put,
        "/api/streams/#{name}",
        Jason.encode!(%{
          "displayName" => "Обновлённый поток",
          "source" => Path.join(System.tmp_dir!(), "missing-updated-input.mp4"),
          "archiveEnabled" => true,
          "retentionDays" => "180m",
          "eventArchiveRetentionEnabled" => false,
          "eventArchiveMaxBytes" => nil,
          "eventArchiveMaxDuration" => nil,
          "eventArchiveMaxAge" => nil,
          "eventArchivePaddingBeforeMs" => nil,
          "eventArchivePaddingAfterMs" => nil,
          "webrtcFastStart" => false,
          "rtmpPushUrl" => "rtmp://127.0.0.1/live/#{name}",
          "ingestProducer" => nil,
          "directArchiveVideoTimelineRepairMode" => nil,
          "authMode" => "authBackend",
          "authToken" => nil
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    updated_body = Jason.decode!(update_conn.resp_body)

    assert %{
             "displayName" => "Обновлённый поток",
             "source" => updated_source,
             "archiveEnabled" => true,
             "retentionDays" => "180m",
             "eventArchiveRetentionEnabled" => false,
             "eventArchiveMaxBytes" => nil,
             "eventArchiveMaxDuration" => nil,
             "eventArchiveMaxAge" => nil,
             "eventArchivePaddingBeforeMs" => nil,
             "eventArchivePaddingAfterMs" => nil,
             "webrtcFastStart" => false,
             "ingestProducer" => nil,
             "effectiveIngestProducer" => "ffmpeg_nif",
             "directArchiveVideoTimelineRepairMode" => nil,
             "authMode" => "authBackend",
             "authToken" => nil
           } = updated_body

    assert String.ends_with?(updated_source, "missing-updated-input.mp4")
    refute Map.has_key?(updated_body, "audioArgs")
    refute Map.has_key?(updated_body, "rtmpPushUrl")
    refute Map.has_key?(updated_body, "srsStreamName")

    assert {:ok, updated} = Store.fetch_camera(name)
    assert updated.display_name == "Обновлённый поток"
    assert String.ends_with?(updated.source, "missing-updated-input.mp4")
    assert updated.archive_enabled == true
    assert updated.retention_days == "180m"
    assert updated.ingest_producer == nil
    assert updated.direct_archive_video_timeline_repair_mode == nil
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

    assert Enum.any?(
             persisted["cameras"],
             &(&1["name"] == name and &1["displayName"] == "Обновлённый поток" and
                 &1["enabled"] == false)
           )

    delete_conn = conn(:delete, "/api/streams/#{name}") |> Router.call([])

    assert delete_conn.status == 200
    assert %{"name" => ^name, "deleted" => true} = Jason.decode!(delete_conn.resp_body)
    assert :error = Store.fetch_camera(name)
  end

  test "fallback source requires source_fallback_url feature" do
    with_license_features([])
    name = "fallback_locked_#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "source" => "rtsp://primary.example.invalid/stream",
          "fallbackSource" => "rtsp://backup.example.invalid/stream",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "source_fallback_url"} =
             Jason.decode!(conn.resp_body)
  end

  test "fallback source list requires source_fallback_url feature" do
    with_license_features([])
    name = "fallback_list_locked_#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "source" => "rtsp://primary.example.invalid/stream",
          "fallbackSources" => [
            %{"sourceType" => "direct", "source" => "rtsp://backup.example.invalid/stream"}
          ],
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 403

    assert %{"error" => "license_feature_disabled", "feature" => "source_fallback_url"} =
             Jason.decode!(conn.resp_body)
  end

  test "creates stream with licensed fallback source" do
    with_license_features(["source_fallback_url"])
    name = "fallback_cam_#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "source" => "rtsp://primary.example.invalid/stream",
          "fallbackSource" => "https://backup.example.invalid/live.m3u8",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 201

    assert %{
             "name" => ^name,
             "source" => "rtsp://primary.example.invalid/stream",
             "fallbackSource" => "https://backup.example.invalid/live.m3u8"
           } = Jason.decode!(conn.resp_body)

    assert {:ok, camera} = Store.fetch_camera(name)
    assert camera.fallback_source == "https://backup.example.invalid/live.m3u8"
  end

  test "creates HLS passthrough stream with licensed fallback source" do
    with_license_features(["source_fallback_url"])
    name = "fallback_hls_cam_#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "sourceType" => "hls_passthrough",
          "source" => "https://primary.example.invalid/live.m3u8",
          "fallbackSource" => "hls://backup.example.invalid/live.m3u8",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 201

    assert %{
             "name" => ^name,
             "sourceType" => "hls_passthrough",
             "source" => "https://primary.example.invalid/live.m3u8",
             "fallbackSource" => "https://backup.example.invalid/live.m3u8"
           } = Jason.decode!(conn.resp_body)

    assert {:ok, camera} = Store.fetch_camera(name)
    assert camera.source_type == "hls_passthrough"
    assert camera.fallback_source == "https://backup.example.invalid/live.m3u8"
  end

  test "creates stream with ordered typed fallback sources" do
    with_license_features(["source_fallback_url"])
    name = "fallback_list_cam_#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "sourceType" => "udp_multicast",
          "source" => "udp://@239.10.10.10:5000",
          "fallbackSources" => [
            %{
              "id" => "backup-rtsp",
              "label" => "Backup RTSP",
              "sourceType" => "direct",
              "source" => "rtsp://backup.example.invalid/stream",
              "switchAfterInputAbsentSec" => 12,
              "switchAfterVideoAbsentSec" => 18
            },
            %{
              "sourceType" => "hls_passthrough",
              "source" => "hls://backup.example.invalid/live/index.m3u8"
            },
            %{
              "sourceType" => "udp_multicast_passthrough",
              "source" => "udp://@239.10.10.11:5000"
            },
            %{
              "sourceType" => "push",
              "source" => "push://fallback-push"
            }
          ],
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 201

    assert %{
             "name" => ^name,
             "sourceType" => "udp_multicast",
             "fallbackSources" => [
               %{
                 "id" => "backup-rtsp",
                 "label" => "Backup RTSP",
                 "sourceType" => "direct",
                 "source" => "rtsp://backup.example.invalid/stream",
                 "switchAfterInputAbsentSec" => 12,
                 "switchAfterVideoAbsentSec" => 18
               },
               %{
                 "sourceType" => "hls_passthrough",
                 "source" => "https://backup.example.invalid/live/index.m3u8"
               },
               %{
                 "sourceType" => "udp_multicast_passthrough",
                 "source" => "udp://@239.10.10.11:5000"
               },
               %{
                 "sourceType" => "push",
                 "source" => "push://fallback-push",
                 "push" => %{"publisherKind" => "external", "streamName" => "fallback-push"}
               }
             ]
           } = Jason.decode!(conn.resp_body)

    assert {:ok, camera} = Store.fetch_camera(name)
    assert camera.source_type == "udp_multicast"

    assert [
             %{
               id: "backup-rtsp",
               source_type: "direct",
               switch_after_input_absent_sec: 12,
               switch_after_video_absent_sec: 18
             },
             %{
               source_type: "hls_passthrough",
               source: "https://backup.example.invalid/live/index.m3u8"
             },
             %{
               source_type: "udp_multicast_passthrough",
               source: "udp://@239.10.10.11:5000"
             },
             %{
               source_type: "push",
               push: %{publisher_kind: "external", stream_name: "fallback-push"}
             }
           ] = camera.fallback_sources
  end

  test "delete stream with purge removes archive files", %{camera: camera} do
    config = Store.get()
    camera_segments_dir = Config.segment_camera_path(config, camera.name)
    camera_ingest_dir = Path.join([Config.segments_root(config), "_ingest", camera.name])

    segment_file = Path.join([camera_segments_dir, "2026", "05", "15", "10", "segment.fmp4"])
    ingest_file = Path.join(camera_ingest_dir, "partial.tmp")

    File.mkdir_p!(Path.dirname(segment_file))
    File.mkdir_p!(Path.dirname(ingest_file))
    File.write!(segment_file, "segment")
    File.write!(ingest_file, "partial")

    delete_conn = conn(:delete, "/api/streams/#{camera.name}?purge=true") |> Router.call([])

    assert delete_conn.status == 200

    assert %{
             "name" => camera_name,
             "deleted" => true,
             "archivePurged" => true,
             "purge" => %{"status" => "queued", "queuedPaths" => queued_paths}
           } = Jason.decode!(delete_conn.resp_body)

    assert camera_name == camera.name
    assert queued_paths >= 2
    assert :ok = DeleteQueue.flush()
    refute File.exists?(camera_segments_dir)
    refute File.exists?(camera_ingest_dir)
    assert :error = Store.fetch_camera(camera.name)
  end

  test "rebuild stream catalog endpoint refreshes only selected stream catalog", %{camera: camera} do
    config = Store.get()
    volume = hd(Config.storage_volumes(config))
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    schedulers = min(3, System.schedulers_online())

    write_segment(volume.root, camera.name, "2026/05/09/12", first_ms)

    conn =
      conn(
        :post,
        "/api/streams/#{camera.name}/rebuild-catalog",
        Jason.encode!(%{schedulers: schedulers})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert conn.status == 202

    assert %{
             "name" => camera_name,
             "storageCatalogJob" => %{
               "id" => job_id,
               "type" => "stream_catalog",
               "cameraName" => camera_name,
               "progress" => %{
                 "catalogConcurrencyTarget" => ^schedulers
               }
             }
           } = Jason.decode!(conn.resp_body)

    assert camera_name == camera.name
    job = wait_storage_catalog_job(job_id)
    assert job["status"] == "completed"
    assert get_in(job, ["progress", "catalogConcurrencyActive"]) == 0
    assert get_in(job, ["progress", "catalogSchedulerProgress"]) == []

    assert {:ok, camera_index} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert [%{summary: %{count: 1}}] = camera_index.hours["2026/05/09/12"]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras[camera.name]
  end

  test "rebuild stream catalog endpoint can rebuild CameraIndex only from HourIndex", %{
    camera: camera
  } do
    config = Store.get()
    volume = hd(Config.storage_volumes(config))
    hour_key = "2026/05/09/12"
    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    hour_path = write_segment(volume.root, camera.name, hour_key, first_ms)
    segment_path = Path.join(hour_path, "#{first_ms}.fmp4")
    schedulers = 1

    assert {:ok, %{summary: %{count: 1}}} =
             HourIndex.rebuild(camera.name, hour_key, hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )

    File.rm!(segment_path)

    conn =
      conn(
        :post,
        "/api/streams/#{camera.name}/rebuild-catalog",
        Jason.encode!(%{catalogRebuildMode: "hour-indexes", schedulers: schedulers})
      )
      |> put_req_header("content-type", "application/json")
      |> Router.call([])

    assert conn.status == 202

    assert %{
             "storageCatalogJob" => %{
               "id" => job_id,
               "progress" => %{
                 "catalogConcurrencyTarget" => ^schedulers,
                 "catalogRebuildMode" => "hour-indexes"
               }
             }
           } = Jason.decode!(conn.resp_body)

    assert %{
             "status" => "completed",
             "result" => %{
               "catalogRebuildMode" => "hour-indexes",
               "summary" => %{"segments" => 1}
             }
           } = wait_storage_catalog_job(job_id)

    assert {:ok, camera_index} =
             CameraIndex.load(volume, camera.name, validate_loaded_placements: false)

    assert [%{summary: %{count: 1}}] = camera_index.hours[hour_key]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras[camera.name]
  end

  test "rebuild timelapse manifest endpoint materializes existing chunks", %{camera: camera} do
    :sys.replace_state(Store, fn config ->
      cameras =
        Enum.map(config.cameras, fn
          %{name: name} = existing when name == camera.name ->
            %{
              existing
              | timelapse_enabled: true,
                timelapse_retention_days: "3650d",
                timelapse_playback_fps: 25
            }

          existing ->
            existing
        end)

      %{config | cameras: cameras}
    end)

    config = Store.get()
    camera = Enum.find(config.cameras, &(&1.name == camera.name))
    volume = hd(Config.storage_volumes(config))
    hour_key = "2026/05/09/12"
    start_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    last_slot_ms = start_ms + 3 * 60_000
    end_ms = last_slot_ms + 60_000

    relative =
      Path.join([
        "_chunks",
        "v1",
        hour_key,
        "#{start_ms}_#{last_slot_ms}_4_timelapse_chunk.mp4"
      ])

    chunk_path = ArchiveStorage.timelapse_path(volume, camera.name, relative)
    File.mkdir_p!(Path.dirname(chunk_path))
    File.write!(chunk_path, "timelapse-chunk")

    File.write!(
      Path.join(Path.dirname(chunk_path), "chunks.index"),
      Jason.encode!(%{
        "relative" => relative,
        "filename" => Path.basename(relative),
        "volumeId" => volume.id,
        "startUnixMs" => start_ms,
        "lastSlotUnixMs" => last_slot_ms,
        "endUnixMs" => end_ms,
        "frameCount" => 4,
        "duration" => 4.0,
        "initByterange" => %{"offset" => 0, "length" => 16},
        "segmentByterange" => %{"offset" => 16, "length" => 128},
        "encodingMode" => "h264_transcode",
        "encodingVersion" => 1
      }) <> "\n"
    )

    conn =
      conn(:post, "/api/streams/#{camera.name}/rebuild-timelapse-manifest")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "name" => name,
             "timelapseManifest" => %{
               "status" => "rebuilt",
               "playlistPath" => playlist_path,
               "recordsPath" => records_path
             }
           } = Jason.decode!(conn.resp_body)

    assert name == camera.name
    assert File.exists?(playlist_path)
    assert File.exists?(records_path)

    playlist_conn = conn(:get, "/#{camera.name}/timelapse.m3u8") |> Router.call([])

    assert playlist_conn.status == 200
    assert playlist_conn.resp_body =~ "#EXTM3U"
    assert playlist_conn.resp_body =~ Path.basename(relative)
  end

  test "bulk delete with purge removes archive files", %{camera: camera} do
    config = Store.get()
    camera_segments_dir = Config.segment_camera_path(config, camera.name)
    camera_ingest_dir = Path.join([Config.segments_root(config), "_ingest", camera.name])

    segment_file = Path.join([camera_segments_dir, "2026", "05", "15", "10", "segment.fmp4"])
    ingest_file = Path.join(camera_ingest_dir, "partial.tmp")

    File.mkdir_p!(Path.dirname(segment_file))
    File.mkdir_p!(Path.dirname(ingest_file))
    File.write!(segment_file, "segment")
    File.write!(ingest_file, "partial")

    bulk_conn =
      conn(
        :post,
        "/api/streams/bulk",
        Jason.encode!(%{
          "action" => "delete",
          "names" => [camera.name],
          "purgeArchive" => true
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert bulk_conn.status == 202
    assert %{"id" => job_id, "action" => "delete"} = Jason.decode!(bulk_conn.resp_body)

    assert %{
             "status" => "completed",
             "results" => [
               %{
                 "status" => "ok",
                 "result" => %{
                   "name" => camera_name,
                   "deleted" => true,
                   "archivePurged" => true
                 }
               }
             ]
           } = wait_bulk_job(job_id)

    assert camera_name == camera.name
    assert :ok = DeleteQueue.flush()
    refute File.exists?(camera_segments_dir)
    refute File.exists?(camera_ingest_dir)
    assert :error = Store.fetch_camera(camera.name)
  end

  test "metadata-only stream updates do not restart ingest", %{camera: camera} do
    EventLogStore.clear()
    assert [] = EventLogStore.list(10)

    update_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "retentionDays" => "180m",
          "authMode" => "static",
          "authToken" => "stream-secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "retentionDays" => "180m",
             "authMode" => "static",
             "authToken" => "stream-secret",
             "supervisorRunning" => false
           } = Jason.decode!(update_conn.resp_body)

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.retention_days == "180m"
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

  test "archive mode changes restart ingest", %{camera: camera} do
    EventLogStore.clear()
    assert camera.archive_enabled == true

    update_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{"archiveEnabled" => false})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "archiveEnabled" => false,
             "supervisorRunning" => false
           } = Jason.decode!(update_conn.resp_body)

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.archive_enabled == false

    events = EventLogStore.list(20)

    assert Enum.any?(events, fn entry ->
             entry.event == "stream_modified" and entry.camera == camera.name and
               entry.restartIngest == true
           end)
  end

  test "requires confirmation before changing failover peer identity", %{camera: camera} do
    old_peer = "https://master-a.example.invalid/api/failover/streams/cam-a?token=old"
    new_peer = "https://master-b.example.invalid/api/failover/streams/cam-b?token=new"

    :sys.replace_state(Store, fn config ->
      failover = %Camera.Failover{mode: "backup", peer_url: old_peer}
      %{config | cameras: [%{camera | enabled: false, failover: failover}]}
    end)

    blocked_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "failover" => %{
            "mode" => "backup",
            "peerUrl" => new_peer
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert blocked_conn.status == 409

    assert %{
             "error" => "failover_identity_change_requires_confirmation",
             "confirmationField" => "confirmFailoverIdentityChange",
             "purgeField" => "purgeOldFailoverArchive",
             "change" => %{
               "previous" => %{"peer" => %{"streamName" => "cam-a"}},
               "next" => %{"peer" => %{"streamName" => "cam-b"}}
             }
           } = Jason.decode!(blocked_conn.resp_body)

    assert {:ok, unchanged} = Store.fetch_camera(camera.name)
    assert unchanged.failover.peer_url == old_peer

    confirmed_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "confirmFailoverIdentityChange" => true,
          "failover" => %{
            "mode" => "backup",
            "peerUrl" => new_peer
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert confirmed_conn.status == 200

    assert %{
             "failoverIdentityChange" => %{
               "confirmed" => true,
               "archivePurge" => %{"status" => "skipped"}
             }
           } = Jason.decode!(confirmed_conn.resp_body)

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.failover.peer_url == new_peer
  end

  test "partial failover repair patch preserves master identity without confirmation", %{
    camera: camera
  } do
    peer = "https://backup.example.invalid/api/failover/streams/cam-b?token=old"

    :sys.replace_state(Store, fn config ->
      failover = %Camera.Failover{
        mode: "master",
        peer_url: peer,
        repair_enabled: false,
        repair_poll_interval_sec: 17,
        repair_lookback_hours: 2,
        max_repair_concurrency: 3
      }

      %{config | cameras: [%{camera | failover: failover}]}
    end)

    conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "failover" => %{
            "repair" => %{"enabled" => true}
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200
    response = Jason.decode!(conn.resp_body)
    refute Map.has_key?(response, "failoverIdentityChange")

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.failover.mode == "master"
    assert updated.failover.peer_url == peer
    assert updated.failover.repair_enabled == true
    assert updated.failover.repair_poll_interval_sec == 17
    assert updated.failover.repair_lookback_hours == 2
    assert updated.failover.max_repair_concurrency == 3
  end

  test "partial failover hot buffer patch preserves backup identity without confirmation", %{
    camera: camera
  } do
    peer = "https://master.example.invalid/api/failover/streams/cam-a?token=old"

    :sys.replace_state(Store, fn config ->
      failover = %Camera.Failover{
        mode: "backup",
        peer_url: peer,
        hot_buffer_enabled: false,
        hot_buffer_duration_sec: 123,
        hot_buffer_max_bytes: 456_000
      }

      %{config | cameras: [%{camera | enabled: false, failover: failover}]}
    end)

    conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "failover" => %{
            "hotBuffer" => %{"enabled" => true}
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200
    response = Jason.decode!(conn.resp_body)
    refute Map.has_key?(response, "failoverIdentityChange")

    assert {:ok, updated} = Store.fetch_camera(camera.name)
    assert updated.failover.mode == "backup"
    assert updated.failover.peer_url == peer
    assert updated.failover.hot_buffer_enabled == true
    assert updated.failover.hot_buffer_duration_sec == 123
    assert updated.failover.hot_buffer_max_bytes == 456_000
  end

  test "partial failover peer patch still requires confirmation", %{camera: camera} do
    old_peer = "https://master-a.example.invalid/api/failover/streams/cam-a?token=old"
    new_peer = "https://master-b.example.invalid/api/failover/streams/cam-b?token=new"

    :sys.replace_state(Store, fn config ->
      failover = %Camera.Failover{mode: "backup", peer_url: old_peer}
      %{config | cameras: [%{camera | enabled: false, failover: failover}]}
    end)

    conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "failover" => %{
            "peerUrl" => new_peer
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 409

    assert %{"error" => "failover_identity_change_requires_confirmation"} =
             Jason.decode!(conn.resp_body)

    assert {:ok, unchanged} = Store.fetch_camera(camera.name)
    assert unchanged.failover.mode == "backup"
    assert unchanged.failover.peer_url == old_peer
  end

  test "can purge old local archive while confirming failover identity change", %{camera: camera} do
    old_peer = "https://master-a.example.invalid/api/failover/streams/cam-a?token=old"
    new_peer = "https://master-b.example.invalid/api/failover/streams/cam-b?token=new"

    :sys.replace_state(Store, fn config ->
      failover = %Camera.Failover{mode: "backup", peer_url: old_peer}
      %{config | cameras: [%{camera | enabled: false, failover: failover}]}
    end)

    config = Store.get()
    archive_dir = Config.segment_camera_path(config, camera.name)
    archive_file = Path.join([archive_dir, "2024/02/28/10/1709114400000.fmp4"])
    File.mkdir_p!(Path.dirname(archive_file))
    File.write!(archive_file, "old-backup-segment")

    conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{
          "confirmFailoverIdentityChange" => true,
          "purgeOldFailoverArchive" => true,
          "failover" => %{
            "mode" => "backup",
            "peerUrl" => new_peer
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "failoverIdentityChange" => %{
               "archivePurge" => %{"status" => "queued"}
             }
           } = Jason.decode!(conn.resp_body)

    assert :ok = DeleteQueue.flush()
    refute File.exists?(archive_file)
  end

  test "rejects invalid stream payloads" do
    conn =
      conn(:post, "/api/streams", "[]")
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 400
    assert %{"error" => "json_object_required"} = Jason.decode!(conn.resp_body)
  end

  test "rejects stream names unsafe for nginx path segments" do
    for name <- ["cam 1", "cam%31", "_hidden"] do
      conn =
        conn(
          :post,
          "/api/streams",
          Jason.encode!(%{
            "name" => name,
            "source" => "rtsp://example.invalid/stream",
            "enabled" => false
          })
        )
        |> put_json_content_type()
        |> Router.call([])

      assert conn.status == 422

      assert %{"error" => "invalid_stream", "reason" => ":invalid_name"} =
               Jason.decode!(conn.resp_body)
    end
  end

  test "rejects new unicode stream names through API" do
    name = "Тест#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => name,
          "source" => "rtsp://example.invalid/stream",
          "enabled" => false
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422
    assert %{"error" => "invalid_stream_name"} = Jason.decode!(conn.resp_body)
    assert :error = Store.fetch_camera(name)
  end

  test "allows updating existing legacy unicode stream names", %{config_path: config_path} do
    legacy_name = "Тест#{System.unique_integer([:positive])}"

    legacy_camera = %Camera{
      name: legacy_name,
      source: "rtsp://example.invalid/legacy",
      enabled: false
    }

    :sys.replace_state(Store, fn config ->
      next = %{config | cameras: [legacy_camera]}
      File.write!(config_path, Jason.encode!(Writer.to_map(next)))
      next
    end)

    conn =
      conn(
        :put,
        "/api/streams/#{legacy_name}",
        Jason.encode!(%{"displayName" => "Legacy unicode"})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{"name" => ^legacy_name, "displayName" => "Legacy unicode"} =
             Jason.decode!(conn.resp_body)

    assert {:ok, %{name: ^legacy_name, display_name: "Legacy unicode"}} =
             Store.fetch_camera(legacy_name)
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

  test "rejects invalid per-stream MP4 timeline repair mode" do
    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "bad_mp4_timeline_repair",
          "source" => "rtsp://example.invalid/stream",
          "directArchiveVideoTimelineRepairMode" => "sometimes"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422
    assert %{"error" => "invalid_stream", "reason" => reason} = Jason.decode!(conn.resp_body)
    assert reason =~ "invalid_direct_archive_video_timeline_repair_mode"
  end

  test "rejects stream retention above license limit", %{camera: camera} do
    with_license_retention_limit(7)

    conn =
      conn(
        :post,
        "/api/streams",
        Jason.encode!(%{
          "name" => "too_deep_archive",
          "source" => "rtsp://example.invalid/stream",
          "enabled" => false,
          "retentionDays" => 10
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{
             "error" => "retention_days_exceeds_license_limit",
             "retentionDays" => 10,
             "limit" => 7
           } = Jason.decode!(conn.resp_body)

    update_conn =
      conn(
        :patch,
        "/api/streams/#{camera.name}",
        Jason.encode!(%{"retentionDays" => 10})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 422

    assert %{"error" => "retention_days_exceeds_license_limit"} =
             Jason.decode!(update_conn.resp_body)
  end

  test "reads and updates global admin config", %{config_path: config_path} do
    show_conn = conn(:get, "/api/config") |> Router.call([])

    assert show_conn.status == 200

    assert %{
             "authBackendUrl" => nil,
             "dvrRoot" => dvr_root,
             "ingestProducer" => "ffmpeg_nif",
             "metricsAuthMode" => "none",
             "metricsBearerTokenConfigured" => false,
             "metricsBasicPasswordConfigured" => false,
             "metricsBasicUsername" => nil,
             "onvifEventPullIntervalMs" => 10_000,
             "previewMp4CacheEnabled" => true,
             "previewJpegEnabled" => false,
             "previewJpegScale" => "320p",
             "previewMaxConcurrency" => 1,
             "segmentDuration" => 4,
             "whepExternalBaseUrl" => nil,
             "webrtcUdpPortRange" => nil
           } = Jason.decode!(show_conn.resp_body)

    assert dvr_root == Store.get().dvr_root

    update_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "authBackendUrl" => "https://auth.example.test/play",
          "ingestProducer" => "ffmpeg_nif",
          "metricsAuthMode" => "basic",
          "metricsBasicUsername" => "prometheus",
          "metricsBearerToken" => "bearer-secret",
          "metricsBasicPassword" => "basic-secret",
          "onvifEventPullIntervalMs" => 7_000,
          "previewMp4CacheEnabled" => false,
          "previewJpegEnabled" => true,
          "previewJpegScale" => "480p",
          "previewMaxConcurrency" => 4,
          "segmentDuration" => 6.5,
          "previewEnabled" => false,
          "whepExternalBaseUrl" => "https://whep.example.test/dvr",
          "webrtcUdpPortRange" => "40000-40100"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "authBackendUrl" => "https://auth.example.test/play",
             "ingestProducer" => "ffmpeg_nif",
             "metricsAuthMode" => "basic",
             "metricsBasicUsername" => "prometheus",
             "metricsBearerTokenConfigured" => true,
             "metricsBasicPasswordConfigured" => true,
             "onvifEventPullIntervalMs" => 7_000,
             "previewMp4CacheEnabled" => false,
             "previewJpegEnabled" => true,
             "previewJpegScale" => "480p",
             "previewMaxConcurrency" => 4,
             "segmentDuration" => 6.5,
             "previewEnabled" => false,
             "whepExternalBaseUrl" => "https://whep.example.test/dvr",
             "webrtcUdpPortRange" => "40000-40100"
           } = Jason.decode!(update_conn.resp_body)

    assert Store.get().auth_backend_url == "https://auth.example.test/play"
    assert Store.get().ingest_producer == "ffmpeg_nif"
    assert Store.get().onvif_event_pull_interval_ms == 7_000
    assert Store.get().preview_mp4_cache_enabled == false
    assert Store.get().preview_jpeg_enabled == true
    assert Store.get().preview_jpeg_scale == "480p"
    assert Store.get().preview_max_concurrency == 4
    assert Store.get().segment_duration == 6.5
    assert Store.get().preview_enabled == false
    assert Store.get().whep_external_base_url == "https://whep.example.test/dvr"
    assert Store.get().webrtc_udp_port_range == {40_000, 40_100}

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert persisted["authBackendUrl"] == "https://auth.example.test/play"
    assert persisted["ingestProducer"] == "ffmpeg_nif"
    assert persisted["metricsAuthMode"] == "basic"
    assert persisted["metricsBasicUsername"] == "prometheus"
    assert is_binary(persisted["metricsBearerTokenHash"])
    assert is_binary(persisted["metricsBasicPasswordHash"])
    refute Map.has_key?(persisted, "metricsBearerToken")
    refute Map.has_key?(persisted, "metricsBasicPassword")
    assert ManagementToken.verify_token("bearer-secret", persisted["metricsBearerTokenHash"])
    assert AdminPassword.verify_password("basic-secret", persisted["metricsBasicPasswordHash"])
    assert persisted["onvifEventPullIntervalMs"] == 7_000
    assert persisted["previewMp4CacheEnabled"] == false
    assert persisted["previewJpegEnabled"] == true
    assert persisted["previewJpegScale"] == "480p"
    assert persisted["previewMaxConcurrency"] == 4
    assert persisted["segmentDuration"] == 6.5
    assert persisted["previewEnabled"] == false
    assert persisted["whepExternalBaseUrl"] == "https://whep.example.test/dvr"
    assert persisted["webrtcUdpPortRange"] == "40000-40100"
    refute Map.has_key?(persisted, legacy_key("MirrorEnabled"))
    refute Map.has_key?(persisted, legacy_key("PruneMirroredLegacyEnabled"))
    refute Map.has_key?(persisted, legacy_key("PruneMirroredLegacyMinAgeSeconds"))
    assert is_list(persisted["cameras"])

    disable_metrics_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"metricsAuthMode" => "disabled"}))
      |> put_json_content_type()
      |> Router.call([])

    assert disable_metrics_conn.status == 200
    assert %{"metricsAuthMode" => "disabled"} = Jason.decode!(disable_metrics_conn.resp_body)

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert persisted["metricsAuthMode"] == "disabled"
  end

  test "updates storage config through global admin config", %{config_path: config_path} do
    unique = System.unique_integer([:positive])

    volume_root =
      Path.expand(Path.join([System.tmp_dir!(), "..", "sms-storage-config-#{unique}"]))

    volume_a = Path.join(volume_root, "volume-a")
    volume_b = Path.join(volume_root, "volume-b")
    File.mkdir_p!(volume_a)
    File.mkdir_p!(volume_b)

    on_exit(fn -> File.rm_rf!(volume_root) end)

    update_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "storage" => %{
            "mode" => "multi_volume",
            "requireMountpoints" => false,
            "volumes" => [
              %{"id" => "volume-a", "root" => volume_a, "role" => "primary", "weight" => 1},
              %{"id" => "volume-b", "root" => volume_b, "role" => "archive", "weight" => 2}
            ],
            "writePolicy" => %{
              "type" => "round_robin",
              "scope" => "global",
              "volumeId" => "volume-a",
              "fallback" => "volume-b"
            }
          }
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200

    assert %{
             "storage" => %{
               "mode" => "multi_volume",
               "volumes" => [
                 %{"id" => "volume-a", "root" => ^volume_a},
                 %{"id" => "volume-b", "root" => ^volume_b}
               ],
               "writePolicy" => %{
                 "type" => "round_robin",
                 "scope" => "global",
                 "volumeId" => "volume-a",
                 "fallback" => "volume-b"
               }
             }
           } = Jason.decode!(update_conn.resp_body)

    assert Store.get().storage.mode == "multi_volume"
    assert Store.get().storage.write_policy.type == "round_robin"

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert persisted["storage"]["mode"] == "multi_volume"
    assert Enum.map(persisted["storage"]["volumes"], & &1["id"]) == ["volume-a", "volume-b"]
  end

  test "updates multibitrate streams through global admin config", %{
    camera: camera,
    config_path: config_path
  } do
    update_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "multiBitrateStreams" => [
            %{
              "name" => "api_auto",
              "displayName" => "API Auto",
              "authMode" => "none",
              "variants" => [
                %{
                  "name" => "main",
                  "streamName" => camera.name,
                  "bandwidth" => 1_400_000,
                  "averageBandwidth" => 1_100_000,
                  "resolution" => "1920x1080",
                  "frameRate" => 15.17,
                  "codecs" => "avc1.640028"
                }
              ]
            }
          ]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200
    refute Map.has_key?(Jason.decode!(update_conn.resp_body), "multiBitrateStreams")

    assert [
             %{
               name: "api_auto",
               display_name: "API Auto",
               variants: [%{stream_name: stream_name}]
             }
           ] =
             Store.get().multi_bitrate_streams

    assert stream_name == camera.name

    persisted = config_path |> File.read!() |> Jason.decode!()

    assert [
             %{
               "name" => "api_auto",
               "displayName" => "API Auto",
               "variants" => [%{"name" => "main", "streamName" => ^stream_name}]
             }
           ] = persisted["multiBitrateStreams"]

    list_conn = conn(:get, "/api/config/multi-bitrate-streams") |> Router.call([])

    assert list_conn.status == 200

    assert %{
             "multiBitrateStreams" => [
               %{
                 "name" => "api_auto",
                 "displayName" => "API Auto",
                 "authMode" => "none",
                 "variants" => [
                   %{
                     "name" => "main",
                     "streamName" => ^stream_name,
                     "bandwidth" => 1_400_000,
                     "averageBandwidth" => 1_100_000,
                     "resolution" => "1920x1080",
                     "frameRate" => 15.17,
                     "codecs" => "avc1.640028"
                   }
                 ]
               }
             ]
           } = Jason.decode!(list_conn.resp_body)
  end

  test "rejects unsafe multibitrate names through global admin config", %{camera: camera} do
    conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "multiBitrateStreams" => [
            %{
              "name" => "api auto",
              "variants" => [%{"name" => "main stream", "streamName" => camera.name}]
            }
          ]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{"error" => "invalid_global_config", "reason" => reason} =
             Jason.decode!(conn.resp_body)

    assert reason =~ "invalid_multi_bitrate_stream"
    assert reason =~ "invalid_name"
  end

  test "rejects new unicode multibitrate names through global admin config", %{camera: camera} do
    conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "multiBitrateStreams" => [
            %{
              "name" => "Адаптив",
              "variants" => [%{"name" => "main", "streamName" => camera.name}]
            }
          ]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{"error" => "invalid_global_config", "reason" => reason} =
             Jason.decode!(conn.resp_body)

    assert reason =~ "invalid_multi_bitrate_stream"
    assert reason =~ "invalid_name"
  end

  test "allows updating existing legacy unicode multibitrate names", %{
    camera: camera,
    config_path: config_path
  } do
    legacy_name = "Адаптив#{System.unique_integer([:positive])}"
    legacy_variant = "Главный#{System.unique_integer([:positive])}"

    legacy_stream = %Config.MultiBitrateStream{
      name: legacy_name,
      variants: [
        %Config.MultiBitrateStream.Variant{
          name: legacy_variant,
          stream_name: camera.name
        }
      ]
    }

    :sys.replace_state(Store, fn config ->
      next = %{config | multi_bitrate_streams: [legacy_stream]}
      File.write!(config_path, Jason.encode!(Writer.to_map(next)))
      next
    end)

    conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "multiBitrateStreams" => [
            %{
              "name" => legacy_name,
              "displayName" => "Legacy adaptive",
              "variants" => [%{"name" => legacy_variant, "streamName" => camera.name}]
            }
          ]
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert [
             %{
               name: ^legacy_name,
               display_name: "Legacy adaptive",
               variants: [%{name: ^legacy_variant}]
             }
           ] = Store.get().multi_bitrate_streams
  end

  test "rejects removed CLI ingest producer" do
    update_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"ingestProducer" => "ffmpeg"}))
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 422

    assert %{"error" => "invalid_global_config_value"} = Jason.decode!(update_conn.resp_body)
    assert Store.get().ingest_producer == "ffmpeg_nif"
  end

  test "rejects invalid WebRTC UDP port range through global admin config" do
    update_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"webrtcUdpPortRange" => "40100-40000"}))
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 422

    assert %{"error" => "invalid_global_config", "reason" => reason} =
             Jason.decode!(update_conn.resp_body)

    assert reason =~ "invalid_webrtc_udp_port_range"
    assert Store.get().webrtc_udp_port_range == nil
  end

  test "stores admin ui password hash and allows cookie login", %{config_path: config_path} do
    Application.put_env(:sesame_dvr, :management_token, "secret")
    Application.put_env(:sesame_dvr, :management_allow_remote, true)

    first_run_password_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"adminUiPassword" => "test-pass-123"}))
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer secret")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert first_run_password_conn.status == 200

    assert %{"adminUiPasswordConfigured" => true, "adminUiPasswordChangeRequired" => false} =
             Jason.decode!(first_run_password_conn.resp_body)

    missing_current_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"adminUiPassword" => "test-pass-456"}))
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer secret")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert missing_current_conn.status == 403

    assert %{"error" => "current_admin_password_required"} =
             Jason.decode!(missing_current_conn.resp_body)

    invalid_current_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "currentAdminUiPassword" => "wrong-password",
          "adminUiPassword" => "test-pass-456"
        })
      )
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer secret")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert invalid_current_conn.status == 403

    assert %{"error" => "current_admin_password_invalid"} =
             Jason.decode!(invalid_current_conn.resp_body)

    password_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "currentAdminUiPassword" => "test-pass-123",
          "adminUiPassword" => "test-pass-456"
        })
      )
      |> put_json_content_type()
      |> put_req_header("authorization", "Bearer secret")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert password_conn.status == 200

    assert %{"adminUiPasswordConfigured" => true} = Jason.decode!(password_conn.resp_body)

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert is_binary(persisted["adminUiPasswordHash"])
    refute persisted["adminUiPasswordHash"] == "test-pass-456"

    denied_conn =
      conn(:get, "/api/config")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert denied_conn.status == 401

    login_conn =
      conn(:post, "/api/admin/login", Jason.encode!(%{"password" => "test-pass-456"}))
      |> put_json_content_type()
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert login_conn.status == 200
    assert get_resp_header(login_conn, "set-cookie") != []

    config_conn =
      conn(:get, "/api/config")
      |> recycle_cookies(login_conn)
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert config_conn.status == 200
    assert %{"adminUiPasswordConfigured" => true} = Jason.decode!(config_conn.resp_body)
  end

  test "fresh admin ui requires changing default admin password", %{config_path: config_path} do
    session_conn = conn(:get, "/api/admin/session") |> Router.call([])

    assert session_conn.status == 200

    assert %{
             "authenticated" => false,
             "passwordConfigured" => true,
             "passwordChangeRequired" => true,
             "passwordChangeCurrentPasswordRequired" => true
           } = Jason.decode!(session_conn.resp_body)

    login_conn =
      conn(:post, "/api/admin/login", Jason.encode!(%{"password" => "admin"}))
      |> put_json_content_type()
      |> Router.call([])

    assert login_conn.status == 200
    assert get_resp_header(login_conn, "set-cookie") != []

    logged_in_session_conn =
      conn(:get, "/api/admin/session")
      |> recycle_cookies(login_conn)
      |> Router.call([])

    assert %{
             "authenticated" => true,
             "passwordConfigured" => true,
             "passwordChangeRequired" => true,
             "passwordChangeCurrentPasswordRequired" => true
           } = Jason.decode!(logged_in_session_conn.resp_body)

    rejected_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{"currentAdminUiPassword" => "admin", "adminUiPassword" => "admin"})
      )
      |> put_json_content_type()
      |> recycle_cookies(login_conn)
      |> Router.call([])

    assert rejected_conn.status == 422

    assert %{"error" => "default_admin_password_forbidden"} =
             Jason.decode!(rejected_conn.resp_body)

    changed_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "currentAdminUiPassword" => "admin",
          "adminUiPassword" => "new-admin-pass"
        })
      )
      |> put_json_content_type()
      |> recycle_cookies(login_conn)
      |> Router.call([])

    assert changed_conn.status == 200

    assert %{
             "adminUiPasswordConfigured" => true,
             "adminUiPasswordChangeRequired" => false
           } = Jason.decode!(changed_conn.resp_body)

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert is_binary(persisted["adminUiPasswordHash"])
    refute persisted["adminUiPasswordHash"] == "new-admin-pass"
  end

  test "management token first-run admin password reset does not require current password",
       %{config_path: config_path} do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    session_conn =
      conn(:get, "/api/admin/session")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert session_conn.status == 200

    assert %{
             "authenticated" => true,
             "passwordConfigured" => true,
             "passwordChangeRequired" => true,
             "passwordChangeCurrentPasswordRequired" => false
           } = Jason.decode!(session_conn.resp_body)

    assert get_resp_header(session_conn, "set-cookie") != []

    changed_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"adminUiPassword" => "new-admin-pass"}))
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert changed_conn.status == 200

    assert %{
             "adminUiPasswordConfigured" => true,
             "adminUiPasswordChangeRequired" => false
           } = Jason.decode!(changed_conn.resp_body)

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert is_binary(persisted["adminUiPasswordHash"])
    refute persisted["adminUiPasswordHash"] == "new-admin-pass"
  end

  test "remote fresh admin login with default password requires management token" do
    Application.put_env(:sesame_dvr, :management_allow_remote, true)
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

    denied_conn =
      conn(:post, "/api/admin/login", Jason.encode!(%{"password" => "admin"}))
      |> put_json_content_type()
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert denied_conn.status == 401

    assert %{"error" => "management_token_required_for_default_admin_password"} =
             Jason.decode!(denied_conn.resp_body)

    allowed_conn =
      conn(:post, "/api/admin/login", Jason.encode!(%{"password" => "admin"}))
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert allowed_conn.status == 200
    assert get_resp_header(allowed_conn, "set-cookie") != []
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

  test "rejects legacy SRS and RTMP global config fields" do
    conn =
      conn(:patch, "/api/config", Jason.encode!(%{"rtmpPushEnabled" => false}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 422

    assert %{"error" => "unknown_global_config_fields", "fields" => ["rtmpPushEnabled"]} =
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

  test "rejects unsupported interface language values" do
    conn =
      conn(:patch, "/api/config", Jason.encode!(%{"interfaceLanguage" => "klingon"}))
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
    Application.put_env(:sesame_dvr, :management_token, "secret-token")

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

  test "admin session endpoint issues cookie for management token playback bypass", %{
    camera: camera
  } do
    Application.put_env(:sesame_dvr, :management_token, "secret-token")
    Application.put_env(:sesame_dvr, :management_allow_remote, true)

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: name} = existing when name == camera.name ->
            %{existing | auth_mode: "authBackend"}

          existing ->
            existing
        end)

      %{config | auth_backend_url: nil, cameras: updated_cameras}
    end)

    denied_conn =
      conn(:get, "/#{camera.name}/embed.html?dvr=true&autoplay=false")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert denied_conn.status == 403

    session_conn =
      conn(:get, "/api/admin/session")
      |> Plug.Conn.put_req_header("authorization", "Bearer secret-token")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert session_conn.status == 200
    assert %{"authenticated" => true} = Jason.decode!(session_conn.resp_body)

    assert Enum.any?(
             get_resp_header(session_conn, "set-cookie"),
             &String.starts_with?(&1, "sesame_svr_admin_session=")
           )

    allowed_conn =
      conn(:get, "/#{camera.name}/embed.html?dvr=true&autoplay=false")
      |> recycle_cookies(session_conn)
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert allowed_conn.status == 200
  end

  test "changing management token via config requires current token", %{config_path: config_path} do
    Application.put_env(:sesame_dvr, :management_token, "old-token")

    missing_current_conn =
      conn(:patch, "/api/config", Jason.encode!(%{"managementToken" => "new-token"}))
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Router.call([])

    assert missing_current_conn.status == 403

    assert %{"error" => "current_management_token_required"} =
             Jason.decode!(missing_current_conn.resp_body)

    update_conn =
      conn(
        :patch,
        "/api/config",
        Jason.encode!(%{
          "currentManagementToken" => "old-token",
          "managementToken" => "new-token"
        })
      )
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Router.call([])

    assert update_conn.status == 200

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert ManagementToken.verify_token("new-token", persisted["managementTokenHash"])
  end

  test "rotates management token and stores only hash", %{config_path: config_path} do
    Application.put_env(:sesame_dvr, :management_token, "old-token")
    Application.put_env(:sesame_dvr, :management_allow_remote, true)

    env_file =
      Path.join(System.tmp_dir!(), "sms_stream_api_env_#{System.unique_integer([:positive])}.env")

    System.put_env("SESAME_DVR_ENV_FILE", env_file)

    missing_current_conn =
      conn(:post, "/api/admin/management-token/rotate", Jason.encode!(%{}))
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert missing_current_conn.status == 403

    assert %{"error" => "current_management_token_required"} =
             Jason.decode!(missing_current_conn.resp_body)

    invalid_current_conn =
      conn(
        :post,
        "/api/admin/management-token/rotate",
        Jason.encode!(%{"currentManagementToken" => "wrong-token"})
      )
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert invalid_current_conn.status == 403

    assert %{"error" => "current_management_token_invalid"} =
             Jason.decode!(invalid_current_conn.resp_body)

    rotate_conn =
      conn(
        :post,
        "/api/admin/management-token/rotate",
        Jason.encode!(%{"currentManagementToken" => "old-token"})
      )
      |> put_json_content_type()
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert rotate_conn.status == 200

    assert %{
             "managementToken" => new_token,
             "config" => %{
               "managementTokenConfigured" => true,
               "managementTokenSource" => "config"
             }
           } = Jason.decode!(rotate_conn.resp_body)

    assert is_binary(new_token)
    assert byte_size(new_token) >= 48

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert is_binary(persisted["managementTokenHash"])
    refute persisted["managementTokenHash"] == new_token
    refute Map.has_key?(persisted, "managementToken")
    assert ManagementToken.verify_token(new_token, persisted["managementTokenHash"])
    assert File.read!(env_file) =~ "SESAME_DVR_MANAGEMENT_TOKEN='#{new_token}'"

    old_token_conn =
      conn(:get, "/api/config")
      |> Plug.Conn.put_req_header("authorization", "Bearer old-token")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert old_token_conn.status == 401

    new_token_conn =
      conn(:get, "/api/config")
      |> Plug.Conn.put_req_header("authorization", "Bearer #{new_token}")
      |> Map.put(:remote_ip, {10, 0, 0, 10})
      |> Router.call([])

    assert new_token_conn.status == 200

    File.rm(env_file)
  end

  test "remote management requires explicit allow flag and token" do
    denied =
      conn(:get, "/api/streams")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert denied.status == 403

    Application.put_env(:sesame_dvr, :management_allow_remote, true)

    no_token =
      conn(:get, "/api/streams")
      |> Map.put(:remote_ip, {203, 0, 113, 10})
      |> Router.call([])

    assert no_token.status == 401

    Application.put_env(:sesame_dvr, :management_token, "secret-token")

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

  defp wait_storage_catalog_job(job_id, attempts \\ 40)

  defp wait_storage_catalog_job(job_id, attempts) when attempts > 0 do
    conn = conn(:get, "/api/storage/catalog-jobs/#{job_id}") |> Router.call([])
    assert conn.status == 200

    job = Jason.decode!(conn.resp_body)["storageCatalogJob"]

    if job["status"] == "running" do
      Process.sleep(25)
      wait_storage_catalog_job(job_id, attempts - 1)
    else
      job
    end
  end

  defp wait_storage_catalog_job(job_id, 0) do
    flunk("storage catalog job #{job_id} did not finish")
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
    hour_path
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp with_runtime_proxy(url, fun) do
    old_role_env_new = System.get_env("SESAME_DVR_ROLE")
    old_role_env = System.get_env("SESAME_DVR_ROLE")
    old_role_env_alt = System.get_env("SESAME_DVR_ROLE")
    old_runtime_url_env_new = System.get_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    old_runtime_url_env = System.get_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    old_runtime_url_env_alt = System.get_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    old_role = Application.get_env(:sesame_dvr, :runtime_role)
    old_url = Application.get_env(:sesame_dvr, :onvif_runtime_url)

    System.delete_env("SESAME_DVR_ROLE")
    System.delete_env("SESAME_DVR_ROLE")
    System.delete_env("SESAME_DVR_ROLE")
    System.delete_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    System.delete_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    System.delete_env("SESAME_DVR_ONVIF_RUNTIME_URL")
    Application.put_env(:sesame_dvr, :runtime_role, "dvr")
    Application.put_env(:sesame_dvr, :onvif_runtime_url, url)

    try do
      fun.()
    after
      restore_env("SESAME_DVR_ROLE", old_role_env_new)
      restore_env("SESAME_DVR_ROLE", old_role_env)
      restore_env("SESAME_DVR_ROLE", old_role_env_alt)
      restore_env("SESAME_DVR_ONVIF_RUNTIME_URL", old_runtime_url_env_new)
      restore_env("SESAME_DVR_ONVIF_RUNTIME_URL", old_runtime_url_env)
      restore_env("SESAME_DVR_ONVIF_RUNTIME_URL", old_runtime_url_env_alt)
      restore_app_env(:runtime_role, old_role)
      restore_app_env(:onvif_runtime_url, old_url)
    end
  end

  defp start_http_json_server(body) do
    {:ok, listen_socket} =
      :gen_tcp.listen(0, [
        :binary,
        packet: :raw,
        active: false,
        reuseaddr: true,
        ip: {127, 0, 0, 1}
      ])

    {:ok, port} = :inet.port(listen_socket)

    task =
      Task.async(fn ->
        {:ok, socket} = :gen_tcp.accept(listen_socket, 5_000)
        {:ok, _request} = :gen_tcp.recv(socket, 0, 5_000)

        response = [
          "HTTP/1.1 200 OK\r\n",
          "content-type: application/json\r\n",
          "content-length: #{byte_size(body)}\r\n",
          "connection: close\r\n",
          "\r\n",
          body
        ]

        :ok = :gen_tcp.send(socket, response)
        :ok = :gen_tcp.close(socket)
        :ok = :gen_tcp.close(listen_socket)
      end)

    {port, task}
  end

  defp with_license_retention_limit(limit) do
    old_state = :sys.get_state(LicenseGuard)
    cancel_guard_timer(old_state.timer)

    fake_status = %{
      status: "valid",
      valid: true,
      license: %{limits: %{"retentionDays" => limit}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn _state -> %{old_state | timer: nil} end)
      LicenseGuard.refresh()
    end)
  end

  defp with_license_features(features) do
    old_state = :sys.get_state(LicenseGuard)
    cancel_guard_timer(old_state.timer)

    fake_status = %{
      status: "valid",
      valid: true,
      license: %{features: features, limits: %{}},
      lease: %{valid: false, status: "not_configured"},
      effective: %{valid: true, reason: nil}
    }

    :sys.replace_state(LicenseGuard, fn state ->
      %{state | status: fake_status, refresh_interval_ms: 0, timer: nil}
    end)

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn _state -> %{old_state | timer: nil} end)
      LicenseGuard.refresh()
    end)
  end

  defp cancel_guard_timer(timer) when is_reference(timer), do: Process.cancel_timer(timer)
  defp cancel_guard_timer(_timer), do: :ok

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
