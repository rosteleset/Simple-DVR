defmodule SesameDvr.Web.PlayerControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Camera.RuntimeState
  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Store
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Web.Router

  setup do
    unique = System.unique_integer([:positive])

    config = %Config{
      dvr_root: Path.join(System.tmp_dir!(), "sms_player_#{unique}"),
      cameras: [
        %Camera{name: "cam1", source: "rtsp://example.invalid/stream", retention_days: 1}
      ]
    }

    motion_ranges_dir = Path.join(System.tmp_dir!(), "sms_player_motion_ranges_#{unique}")
    old_motion_ranges_dir = Application.get_env(:sesame_dvr, :motion_event_ranges_dir)

    Application.put_env(:sesame_dvr, :motion_event_ranges_dir, motion_ranges_dir)
    MotionEventRangeStore.reset_metrics!()

    :sys.replace_state(Store, fn _old_state -> config end)
    FFmpegLogStore.clear("cam1")

    on_exit(fn ->
      if is_nil(old_motion_ranges_dir) do
        Application.delete_env(:sesame_dvr, :motion_event_ranges_dir)
      else
        Application.put_env(:sesame_dvr, :motion_event_ranges_dir, old_motion_ranges_dir)
      end

      File.rm_rf(motion_ranges_dir)
      FFmpegLogStore.clear("cam1")
      FFprobeStore.clear("cam1")
      RuntimeState.clear("cam1")
      RuntimeState.clear_status("cam1")
    end)

    :ok
  end

  test "serves user embed player shell" do
    conn = conn(:get, "/cam1/embed.html?dvr=true") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["text/html; charset=utf-8"]
    assert conn.resp_body =~ "Sesame DVR Player"
    refute conn.resp_body =~ "Copyright Sesameware FZ-LLC 2026"
    assert conn.resp_body =~ ~s(id="player-video")
    assert conn.resp_body =~ ~s(id="status-pill")
    assert conn.resp_body =~ ~s(id="embed-back-button")
    assert conn.resp_body =~ ~s(target="_top")
    assert conn.resp_body =~ ~s(id="playback-mode-menu")
    assert conn.resp_body =~ ~s(id="preview-canvas")
    assert conn.resp_body =~ ~s(id="timeline-selection")
    assert conn.resp_body =~ ~s(id="selection-start")
    assert conn.resp_body =~ ~s(id="selection-end")
    assert conn.resp_body =~ ~s(id="selection-toggle")
    assert conn.resp_body =~ ~s(id="motion-playback-toggle")
    assert conn.resp_body =~ "/i18n/i18n.js"
    assert conn.resp_body =~ "/player/app.js"
    assert conn.resp_body =~ "/player/styles.css"
  end

  test "serves user player assets" do
    js_conn = conn(:get, "/player/app.js") |> Router.call([])
    css_conn = conn(:get, "/player/styles.css") |> Router.call([])

    assert js_conn.status == 200
    assert get_resp_header(js_conn, "content-type") == ["application/javascript; charset=utf-8"]
    assert js_conn.resp_body =~ "playArchiveAt"
    assert js_conn.resp_body =~ "timeline_ranges.json"
    assert js_conn.resp_body =~ "motion_events.json"
    assert js_conn.resp_body =~ "playback_info.json"
    assert js_conn.resp_body =~ "playWebRtcLive"
    assert js_conn.resp_body =~ "Live WebRTC"
    assert js_conn.resp_body =~ "Live HLS"
    assert js_conn.resp_body =~ "withPlaybackToken"
    assert js_conn.resp_body =~ "updateExportSelection"
    assert js_conn.resp_body =~ "exportSelectionEnabled"
    assert js_conn.resp_body =~ "toggleExportSelectionMode"
    assert js_conn.resp_body =~ "MOTION_PLAYBACK_PADDING_SECONDS = 5"
    assert js_conn.resp_body =~ "toggleArchivePlaybackMode"
    assert js_conn.resp_body =~ "enforceMotionPlayback"
    assert js_conn.resp_body =~ "clipMotionPlaybackWindowToRanges"
    assert js_conn.resp_body =~ "motionTimelineNow"
    assert js_conn.resp_body =~ "Math.min(interval.to, state.viewEnd, motionTimelineNow)"
    assert js_conn.resp_body =~ "restorePlaybackStatus"
    assert js_conn.resp_body =~ "handleVideoError"
    assert js_conn.resp_body =~ "recoverLiveMediaError"
    assert js_conn.resp_body =~ "reportArchivePlaybackWarning"
    assert js_conn.resp_body =~ "/playback_warning.json"
    assert js_conn.resp_body =~ "applySelectedPlaybackRate"
    assert js_conn.resp_body =~ "M13 3 6 13h5l-1 8 8-11h-5l1-7z"
    refute js_conn.resp_body =~ "нет событий движения"
    refute js_conn.resp_body =~ "M4 7h16v2H4V7"
    assert js_conn.resp_body =~ "KEYBOARD_SEEK_SECONDS = 15"
    assert js_conn.resp_body =~ "formatDuration"
    assert js_conn.resp_body =~ "loadInitialPreview"
    assert js_conn.resp_body =~ "/preview.jpg"
    assert js_conn.resp_body =~ ~s|setStatus("ready", "")|
    assert js_conn.resp_body =~ "webkitRequestFullscreen"
    assert js_conn.resp_body =~ "webkitEnterFullscreen"
    assert js_conn.resp_body =~ "is-fullscreen-fallback"
    assert js_conn.resp_body =~ "navigationUI"
    assert js_conn.resp_body =~ "syncFullscreenState"
    assert js_conn.resp_body =~ "back_url"
    assert js_conn.resp_body =~ "settings_url"
    assert js_conn.resp_body =~ "data-external-url"
    assert js_conn.resp_body =~ "configureBackButton"
    assert js_conn.resp_body =~ "applyCameraTitle"
    assert js_conn.resp_body =~ "VIDEO_ZOOM_MAX = 8"
    assert js_conn.resp_body =~ "handleStageWheelZoom"
    assert js_conn.resp_body =~ "applyVideoZoomTransform"
    assert js_conn.resp_body =~ "handleVideoZoomTouchMove"
    assert js_conn.resp_body =~ ~s|"touchmove"|

    assert css_conn.status == 200
    assert get_resp_header(css_conn, "content-type") == ["text/css; charset=utf-8"]
    assert css_conn.resp_body =~ ".timeline"
    assert css_conn.resp_body =~ ".playback-mode-menu"
    assert css_conn.resp_body =~ ".playback-mode-option"
    assert css_conn.resp_body =~ ".timeline-selection"
    assert css_conn.resp_body =~ ".selection-toggle.is-active"
    assert css_conn.resp_body =~ ".video-overlay-actions:hover .overlay-button"
    assert css_conn.resp_body =~ ".motion-event-bar"
    assert css_conn.resp_body =~ ".motion-playback-toggle.is-active"
    assert css_conn.resp_body =~ ".timeline-handle"
    assert css_conn.resp_body =~ ".center-play"
    assert css_conn.resp_body =~ ".preview-canvas.is-visible"
    assert css_conn.resp_body =~ ".player-app:fullscreen"
    assert css_conn.resp_body =~ ".player-app.is-fullscreen-fallback"
    assert css_conn.resp_body =~ ".embed-back-button"
    assert css_conn.resp_body =~ "--video-zoom-scale"
    assert css_conn.resp_body =~ ".stage.is-video-zoomed"
    assert css_conn.resp_body =~ "touch-action: none"
    assert css_conn.resp_body =~ "[hidden]"
    assert css_conn.resp_body =~ "display: none !important"
    refute css_conn.resp_body =~ ".player-copyright"
  end

  test "player controller hot patch smoke checks player assets" do
    assert :ok = SesameDvr.Web.PlayerController.hot_patch_smoke()
  end

  test "serves HLS mp4 alias for archived fmp4 segment files" do
    config = Store.get()
    relative = "2026/05/19/16/1779209139905.fmp4"
    path = Path.join([Config.segments_root(config), "cam1", relative])
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, "segment")

    conn = conn(:get, "/dvr/cam1/2026/05/19/16/1779209139905.mp4") |> Router.call([])

    assert conn.status == 200
    assert get_resp_header(conn, "content-type") == ["video/mp4"]
    assert conn.resp_body == "segment"
  end

  test "serves public playback info for embed live mode selection" do
    :sys.replace_state(Store, fn config ->
      %{config | whep_external_base_url: "https://whep.example.test/dvr"}
    end)

    RuntimeState.put_status("cam1", %{running: true, ffmpeg_started_at_unix: 1_777_658_400})

    FFprobeStore.complete("cam1", "rtsp://example.invalid/stream", %{
      status: "ok",
      timestamp: "2026-05-01T18:00:00Z",
      streams: [
        %{
          "codec_type" => "video",
          "codec_name" => "h264",
          "width" => 1920,
          "height" => 1080
        },
        %{
          "codec_type" => "audio",
          "codec_name" => "pcm_alaw"
        }
      ],
      format: %{}
    })

    conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    assert conn.status == 200

    assert %{
             "stream" => "cam1",
             "live" => %{"hls" => true, "running" => true},
             "archive" => %{"enabled" => true},
             "preview" => %{"enabled" => true},
             "webrtc" => %{
               "available" => true,
               "running" => true,
               "videoCodec" => "h264",
               "audioCodec" => "pcma",
               "externalBaseUrl" => "https://whep.example.test/dvr",
               "reason" => nil
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "playback info exposes static image WebRTC without ffprobe metadata" do
    :sys.replace_state(Store, fn config ->
      camera = %{
        hd(config.cameras)
        | source: "/var/dvr/static-sources/cam1.jpg",
          source_type: "image",
          archive_enabled: false
      }

      %{config | cameras: [camera]}
    end)

    RuntimeState.put_status("cam1", %{running: true, ffmpeg_started_at_unix: 1_777_658_400})

    conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archive" => %{"enabled" => false},
             "webrtc" => %{
               "available" => true,
               "videoCodec" => "h264",
               "audioCodec" => "none",
               "reason" => nil
             }
           } = Jason.decode!(conn.resp_body)
  end

  test "playback info exposes display name for player title" do
    :sys.replace_state(Store, fn config ->
      %{config | cameras: [%{hd(config.cameras) | display_name: "Камера у входа"}]}
    end)

    conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    assert conn.status == 200

    assert %{"stream" => "cam1", "displayName" => "Камера у входа"} =
             Jason.decode!(conn.resp_body)
  end

  test "accepts playback warning reports for archive recovery diagnostics" do
    reason = "stall-#{System.unique_integer([:positive])}"

    conn =
      conn(
        :post,
        "/cam1/playback_warning.json?reason=#{reason}&archiveUnix=1779951600&targetUnix=1779951605"
      )
      |> Router.call([])

    assert conn.status == 204

    assert Enum.any?(FFmpegLogStore.list("cam1", 10), fn entry ->
             entry.level == "warning" and entry.source == "playback" and
               String.contains?(entry.message, "Archive playback recovery")
           end)
  end

  test "playback info exposes disabled archive for live-only streams" do
    :sys.replace_state(Store, fn config ->
      %{config | cameras: [%{hd(config.cameras) | archive_enabled: false}]}
    end)

    conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    assert conn.status == 200
    assert %{"archive" => %{"enabled" => false}} = Jason.decode!(conn.resp_body)
  end

  test "playback info hides preview for HLS passthrough streams" do
    :sys.replace_state(Store, fn config ->
      camera = %{
        hd(config.cameras)
        | source_type: "hls_passthrough",
          source: "hls://example.test/live.m3u8"
      }

      %{config | cameras: [camera]}
    end)

    conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    assert conn.status == 200
    assert %{"preview" => %{"enabled" => false}} = Jason.decode!(conn.resp_body)
  end

  test "serves ONVIF motion intervals for embed player timeline" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | onvif_devices: [
            %OnvifDevice{
              id: "dev1",
              name: "front yard",
              host: "camera.local",
              source_streams: ["cam1"]
            }
          ]
      }
    end)

    assert :ok =
             MotionEventRangeStore.append(
               "cam1",
               %{
                 from_unix_ms: 1_777_658_410_000,
                 to_unix_ms: 1_777_658_420_000
               }
             )

    conn =
      conn(:get, "/cam1/motion_events.json?from=1777658400&to=1777658450")
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "stream" => "cam1",
             "devices" => [%{"deviceId" => "dev1", "deviceName" => "front yard"}],
             "intervals" => intervals
           } = Jason.decode!(conn.resp_body)

    assert Enum.all?(intervals, &Map.has_key?(&1, "deviceId"))
    refute Enum.any?(intervals, &Map.has_key?(&1, "deviceName"))
    refute Enum.any?(intervals, &Map.has_key?(&1, "sourceStreams"))

    assert [
             %{
               "deviceId" => "dev1",
               "state" => "motion",
               "from" => 1_777_658_410,
               "to" => 1_777_658_420,
               "duration" => 10
             }
           ] = intervals
  end

  test "aggregates dense ONVIF motion intervals for embed player timeline" do
    :sys.replace_state(Store, fn config ->
      %{
        config
        | onvif_devices: [
            %OnvifDevice{
              id: "dev1",
              name: "front yard",
              host: "camera.local",
              source_streams: ["cam1"]
            }
          ]
      }
    end)

    for {from_ms, to_ms} <- [
          {1_777_658_410_000, 1_777_658_412_000},
          {1_777_658_420_000, 1_777_658_422_000}
        ] do
      assert :ok =
               MotionEventRangeStore.append(
                 "cam1",
                 %{
                   from_unix_ms: from_ms,
                   to_unix_ms: to_ms
                 }
               )
    end

    conn =
      conn(:get, "/cam1/motion_events.json?from=1777658400&to=1777658450&bucket=10")
      |> Router.call([])

    assert conn.status == 200

    assert %{"bucketSeconds" => 10, "intervals" => intervals} = Jason.decode!(conn.resp_body)

    assert Enum.any?(
             intervals,
             &match?(%{"state" => "motion", "from" => 1_777_658_410, "to" => 1_777_658_422}, &1)
           )

    refute Enum.any?(
             intervals,
             &match?(%{"state" => "idle", "from" => 1_777_658_412, "to" => 1_777_658_420}, &1)
           )
  end

  test "ignores agent ONVIF initialized snapshots without motion transition" do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sms_player_agent_events_#{System.unique_integer([:positive])}"
      )

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    :sys.replace_state(Store, fn config ->
      %{
        config
        | onvif_devices: [
            %OnvifDevice{
              id: "agent.test-agent.uae-1",
              name: "uae-1",
              host: "test-agent",
              source_streams: ["cam1"]
            }
          ]
      }
    end)

    assert :ok =
             EventStore.append(
               "agent.test-agent.uae-1",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 operation: "Initialized",
                 eventTime: "2026-05-01T18:00:10Z",
                 motion: true
               },
               7
             )

    conn =
      conn(:get, "/cam1/motion_events.json?from=1777658400&to=1777658450")
      |> Router.call([])

    assert conn.status == 200
    assert %{"intervals" => intervals} = Jason.decode!(conn.resp_body)
    refute Enum.any?(intervals, &(&1["state"] == "motion"))
  end

  test "auth backend archive capability hides archive in playback info" do
    url = start_auth_backend_response(~s({"allowed_dvr_ranges":[]}))

    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: "cam1"} = camera -> %{camera | auth_mode: "authBackend"}
          camera -> camera
        end)

      %{config | auth_backend_url: url, cameras: updated_cameras}
    end)

    conn = conn(:get, "/cam1/playback_info.json?token=user-token") |> Router.call([])

    assert conn.status == 200

    assert %{
             "archiveEnabled" => false,
             "archive" => %{"enabled" => false}
           } = Jason.decode!(conn.resp_body)
  end

  test "requires playback auth for static-token embed player" do
    :sys.replace_state(Store, fn config ->
      updated_cameras =
        Enum.map(config.cameras, fn
          %{name: "cam1"} = camera -> %{camera | auth_mode: "static", auth_token: "secret-token"}
          camera -> camera
        end)

      %{config | cameras: updated_cameras}
    end)

    denied_conn = conn(:get, "/cam1/embed.html?dvr=true") |> Router.call([])
    allowed_conn = conn(:get, "/cam1/embed.html?dvr=true&token=secret-token") |> Router.call([])
    denied_playback_info_conn = conn(:get, "/cam1/playback_info.json") |> Router.call([])

    allowed_playback_info_conn =
      conn(:get, "/cam1/playback_info.json?token=secret-token") |> Router.call([])

    denied_ranges_conn = conn(:get, "/cam1/timeline_ranges.json") |> Router.call([])

    allowed_ranges_conn =
      conn(:get, "/cam1/timeline_ranges.json?token=secret-token") |> Router.call([])

    denied_events_conn = conn(:get, "/cam1/motion_events.json") |> Router.call([])

    allowed_events_conn =
      conn(:get, "/cam1/motion_events.json?token=secret-token") |> Router.call([])

    denied_warning_conn = conn(:post, "/cam1/playback_warning.json") |> Router.call([])

    allowed_warning_conn =
      conn(:post, "/cam1/playback_warning.json?token=secret-token") |> Router.call([])

    assert denied_conn.status == 403
    assert allowed_conn.status == 200
    assert denied_playback_info_conn.status == 403
    assert allowed_playback_info_conn.status == 200
    assert denied_ranges_conn.status == 403
    assert allowed_ranges_conn.status == 200
    assert denied_events_conn.status == 403
    assert allowed_events_conn.status == 200
    assert denied_warning_conn.status == 403
    assert allowed_warning_conn.status == 204
  end

  test "returns 404 for missing camera embed player" do
    conn = conn(:get, "/missing/embed.html") |> Router.call([])

    assert conn.status == 404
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
end
