defmodule SesameDvr.Web.OnvifControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.Onvif.EventSubscriber
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Onvif.MotionEventRangeStore
  alias SesameDvr.Web.OnvifRuntimeRouter
  alias SesameDvr.Web.Router

  setup do
    unique = System.unique_integer([:positive])
    config_path = Path.join(System.tmp_dir!(), "sms_onvif_api_config_#{unique}.json")
    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")
    old_probe_fun = Application.get_env(:sesame_dvr, :onvif_probe_fun)
    old_events_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    old_capabilities_probe_fun =
      Application.get_env(:sesame_dvr, :onvif_capabilities_probe_fun)

    devices =
      for index <- 1..30 do
        %OnvifDevice{
          id: "dev#{index}",
          host: "10.0.0.#{index}",
          port: 80,
          path: "/onvif/device_service",
          username: "admin",
          capabilities:
            if(index == 1,
              do: %{
                "events" => %{
                  "available" => true,
                  "xaddr" => "http://10.0.0.1:8899/onvif/Events",
                  "features" => %{"WSPullPointSupport" => "true"}
                }
              },
              else: nil
            )
        }
      end

    config = %Config{
      cameras: [
        %Camera{name: "scan_ok", source: "rtsp://root:pass@scan-ok.local/live"},
        %Camera{name: "scan_bad", source: "rtsp://root:pass@scan-bad.local/live"}
      ],
      onvif_devices: devices
    }

    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)
    :sys.replace_state(Store, fn _old_state -> config end)

    Application.put_env(:sesame_dvr, :onvif_probe_fun, fn
      %OnvifDevice{host: "scan-ok.local", port: 80} ->
        {:ok, %{manufacturer: "Scan", model: "OK"}}

      %OnvifDevice{host: "scan-ok.local"} ->
        {:error, :closed}

      %OnvifDevice{host: "scan-bad.local"} ->
        {:error, :unauthorized}

      %OnvifDevice{} ->
        {:ok, %{manufacturer: "Manual", model: "Device"}}
    end)

    Application.put_env(:sesame_dvr, :onvif_capabilities_probe_fun, fn
      %OnvifDevice{host: "10.0.0.1"} ->
        {:ok, %{"media" => %{"available" => true, "xaddr" => "http://10.0.0.1/media"}}}

      %OnvifDevice{} ->
        {:error, :capabilities_timeout}
    end)

    on_exit(fn ->
      EventSubscriber.stop("dev1")
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      restore_app_env(:onvif_probe_fun, old_probe_fun)
      restore_app_env(:onvif_capabilities_probe_fun, old_capabilities_probe_fun)
      restore_app_env(:onvif_events_client, old_events_client)
      File.rm(config_path)
    end)

    {:ok, config_path: config_path}
  end

  test "lists ONVIF devices with pagination" do
    conn = conn(:get, "/api/onvif/devices?page=2&pageSize=25") |> Router.call([])

    assert conn.status == 200

    assert %{
             "page" => 2,
             "pageSize" => 25,
             "total" => 30,
             "totalPages" => 2,
             "devices" => devices
           } = Jason.decode!(conn.resp_body)

    assert length(devices) == 5
    assert hd(devices)["id"] == "dev26"
  end

  test "filters ONVIF devices by URL text" do
    conn = conn(:get, "/api/onvif/devices?q=10.0.0.29&pageSize=25") |> Router.call([])

    assert conn.status == 200

    assert %{"total" => 1, "devices" => [%{"id" => "dev29", "host" => "10.0.0.29"}]} =
             Jason.decode!(conn.resp_body)
  end

  test "filters ONVIF devices by badge tokens" do
    devices = [
      %OnvifDevice{
        id: "ok-events",
        host: "10.1.0.1",
        last_status: "ok",
        events_enabled: true,
        capabilities_status: "ok",
        capabilities: %{
          "events" => %{
            "available" => true,
            "xaddr" => "http://10.1.0.1:8899/onvif/Events",
            "features" => %{"WSPullPointSupport" => "true"}
          }
        }
      },
      %OnvifDevice{
        id: "unsupported-events",
        host: "10.1.0.4",
        events_enabled: true,
        capabilities: %{"events" => %{"available" => true}}
      },
      %OnvifDevice{
        id: "error-off",
        host: "10.1.0.2",
        last_status: "error",
        events_enabled: false,
        capabilities_status: "error"
      },
      %OnvifDevice{id: "unchecked-off", host: "10.1.0.3", events_enabled: false}
    ]

    :sys.replace_state(Store, fn config -> %{config | onvif_devices: devices} end)

    status_conn = conn(:get, "/api/onvif/devices?q=status:ok&pageSize=25") |> Router.call([])

    assert %{"total" => 1, "devices" => [%{"id" => "ok-events"}]} =
             Jason.decode!(status_conn.resp_body)

    events_enabled_conn =
      conn(:get, "/api/onvif/devices?q=events:enabled&pageSize=25") |> Router.call([])

    assert %{"total" => 2, "devices" => events_enabled} =
             Jason.decode!(events_enabled_conn.resp_body)

    assert Enum.map(events_enabled, & &1["id"]) == ["ok-events", "unsupported-events"]

    events_stopped_conn =
      conn(:get, "/api/onvif/devices?q=events:stopped&pageSize=25") |> Router.call([])

    assert %{"total" => 1, "devices" => [%{"id" => "ok-events"}]} =
             Jason.decode!(events_stopped_conn.resp_body)

    events_error_conn =
      conn(:get, "/api/onvif/devices?q=events:error&pageSize=25") |> Router.call([])

    assert %{"total" => 1, "devices" => [%{"id" => "unsupported-events"}]} =
             Jason.decode!(events_error_conn.resp_body)

    events_off_conn = conn(:get, "/api/onvif/devices?q=events:off&pageSize=25") |> Router.call([])
    assert %{"total" => 2, "devices" => events_off} = Jason.decode!(events_off_conn.resp_body)
    assert Enum.map(events_off, & &1["id"]) == ["error-off", "unchecked-off"]

    capabilities_conn =
      conn(:get, "/api/onvif/devices?q=capabilities:error&pageSize=25") |> Router.call([])

    assert %{"total" => 1, "devices" => [%{"id" => "error-off"}]} =
             Jason.decode!(capabilities_conn.resp_body)
  end

  test "creates, updates, checks and deletes ONVIF device", %{config_path: config_path} do
    create_conn =
      conn(
        :post,
        "/api/onvif/devices",
        Jason.encode!(%{
          "name" => "Gate",
          "host" => "gate.local",
          "port" => 8899,
          "path" => "onvif/device_service",
          "username" => "admin",
          "password" => "secret"
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert create_conn.status == 201
    created = Jason.decode!(create_conn.resp_body)
    assert created["host"] == "gate.local"
    assert created["path"] == "/onvif/device_service"
    assert created["password"] == "secret"

    duplicate_conn =
      conn(
        :post,
        "/api/onvif/devices",
        Jason.encode!(%{"host" => "gate.local", "port" => 8899, "username" => "admin"})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert duplicate_conn.status == 409

    update_conn =
      conn(
        :put,
        "/api/onvif/devices/#{created["id"]}",
        Jason.encode!(%{"name" => "Gate updated", "host" => "gate.local", "port" => 8899})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert update_conn.status == 200
    assert %{"name" => "Gate updated"} = Jason.decode!(update_conn.resp_body)

    check_conn = conn(:post, "/api/onvif/devices/#{created["id"]}/check") |> Router.call([])

    assert check_conn.status == 200

    assert %{"lastStatus" => "ok", "manufacturer" => "Manual"} =
             Jason.decode!(check_conn.resp_body)

    delete_conn = conn(:delete, "/api/onvif/devices/#{created["id"]}") |> Router.call([])

    assert delete_conn.status == 200
    assert %{"deleted" => true} = Jason.decode!(delete_conn.resp_body)

    persisted = config_path |> File.read!() |> Jason.decode!()
    refute Enum.any?(persisted["onvifDevices"], &(&1["id"] == created["id"]))
  end

  test "scan endpoint adds verified devices and reports failures" do
    conn = conn(:post, "/api/onvif/devices/scan") |> Router.call([])

    assert conn.status == 200

    assert %{
             "added" => [%{"host" => "scan-ok.local", "manufacturer" => "Scan"}],
             "failed" => 7,
             "skippedExisting" => 0
           } = Jason.decode!(conn.resp_body)
  end

  test "scan stream endpoint adds ONVIF device for selected RTSP camera" do
    conn =
      conn(:post, "/api/onvif/devices/scan-stream", Jason.encode!(%{"name" => "scan_ok"}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "added" => [
               %{
                 "host" => "scan-ok.local",
                 "manufacturer" => "Scan",
                 "sourceStreams" => ["scan_ok"]
               }
             ],
             "candidates" => candidates,
             "dryRun" => false,
             "failed" => 3,
             "skippedExisting" => 0
           } = Jason.decode!(conn.resp_body)

    assert Enum.all?(candidates, &(&1["sourceStreams"] == ["scan_ok"]))

    assert Enum.any?(Store.onvif_devices(), fn device ->
             device.host == "scan-ok.local" and device.port == 80 and
               device.source_streams == ["scan_ok"]
           end)
  end

  test "scan stream endpoint can preview selected RTSP camera without persisting" do
    conn =
      conn(
        :post,
        "/api/onvif/devices/scan-stream",
        Jason.encode!(%{"name" => "scan_ok", "dryRun" => true})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "added" => [],
             "proposedAdded" => [
               %{
                 "host" => "scan-ok.local",
                 "manufacturer" => "Scan",
                 "sourceStreams" => ["scan_ok"]
               }
             ],
             "dryRun" => true
           } = Jason.decode!(conn.resp_body)

    refute Enum.any?(Store.onvif_devices(), fn device ->
             device.host == "scan-ok.local" and device.source_streams == ["scan_ok"]
           end)
  end

  test "scan stream endpoint rejects missing stream name" do
    conn =
      conn(:post, "/api/onvif/devices/scan-stream", Jason.encode!(%{"name" => "missing"}))
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 404
    assert %{"error" => "stream_not_found"} = Jason.decode!(conn.resp_body)
  end

  test "bulk capabilities endpoint updates cached capabilities" do
    conn =
      conn(
        :post,
        "/api/onvif/devices/capabilities/check",
        Jason.encode!(%{"ids" => ["dev1", "dev2", "missing"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "selected" => 3,
             "tested" => 2,
             "ok" => 1,
             "failed" => 1,
             "missingIds" => ["missing"],
             "devices" => devices
           } = Jason.decode!(conn.resp_body)

    assert Enum.find(devices, &(&1["id"] == "dev1"))["capabilities"]["media"]["xaddr"] ==
             "http://10.0.0.1/media"

    assert Enum.find(devices, &(&1["id"] == "dev2"))["capabilitiesStatus"] == "error"
  end

  test "events endpoint lists stored ONVIF events and subscription status" do
    dir =
      Path.join(System.tmp_dir!(), "sms_onvif_api_events_#{System.unique_integer([:positive])}")

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok =
             EventStore.append(
               "dev1",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-01T17:59:00Z",
                 motion: false,
                 motionTransition: %{from: nil, to: false},
                 data: %{IsMotion: false}
               },
               7
             )

    assert :ok =
             EventStore.append(
               "dev1",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-01T18:00:00Z",
                 motion: true,
                 motionTransition: %{from: nil, to: true},
                 data: %{IsMotion: true}
               },
               7
             )

    assert :ok =
             EventStore.append(
               "dev1",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-01T18:00:10Z",
                 motion: false,
                 motionTransition: %{from: true, to: false},
                 data: %{IsMotion: false}
               },
               7
             )

    conn = conn(:get, "/api/onvif/devices/dev1/events?limit=10") |> Router.call([])

    assert conn.status == 200

    assert %{
             "deviceId" => "dev1",
             "total" => 1,
             "events" => [
               %{
                 "motion" => false,
                 "motionTransition" => %{"from" => true, "to" => false},
                 "topic" => "tns1:RuleEngine/CellMotionDetector/Motion"
               }
             ],
             "status" => %{"state" => "stopped", "running" => false}
           } = response = Jason.decode!(conn.resp_body)

    refute Map.has_key?(response, "timelineEvents")

    timeline_conn =
      conn(
        :get,
        "/api/onvif/devices/dev1/events?limit=1&timeline=true&timelineFrom=2026-05-01T17:58:00Z&timelineTo=2026-05-01T18:01:00Z"
      )
      |> Router.call([])

    assert timeline_conn.status == 200

    assert %{
             "total" => 1,
             "events" => [%{"motion" => false}],
             "timelineEvents" => [
               %{"motion" => false, "eventTime" => "2026-05-01T17:59:00Z"},
               %{"motion" => true, "eventTime" => "2026-05-01T18:00:00Z"},
               %{"motion" => false, "eventTime" => "2026-05-01T18:00:10Z"}
             ]
           } = Jason.decode!(timeline_conn.resp_body)

    filtered_timeline_conn =
      conn(
        :get,
        "/api/onvif/devices/dev1/events?pageSize=10&from=2026-05-01T18:00:05Z&to=2026-05-01T18:00:15Z&timeline=true&timelineFrom=2026-05-01T17:58:00Z&timelineTo=2026-05-01T18:01:00Z"
      )
      |> Router.call([])

    assert filtered_timeline_conn.status == 200

    assert %{
             "total" => 1,
             "events" => [%{"motion" => false, "eventTime" => "2026-05-01T18:00:10Z"}],
             "timelineEvents" => [
               %{"motion" => false, "eventTime" => "2026-05-01T17:59:00Z"},
               %{"motion" => true, "eventTime" => "2026-05-01T18:00:00Z"},
               %{"motion" => false, "eventTime" => "2026-05-01T18:00:10Z"}
             ]
           } = Jason.decode!(filtered_timeline_conn.resp_body)

    status_conn = conn(:get, "/api/onvif/devices/dev1/events/status") |> Router.call([])
    assert status_conn.status == 200

    assert %{
             "supported" => true,
             "eventsEnabled" => false,
             "eventsXaddr" => "http://10.0.0.1:8899/onvif/Events",
             "pullIntervalMs" => 10_000
           } =
             Jason.decode!(status_conn.resp_body)

    clear_conn = conn(:delete, "/api/onvif/devices/dev1/events") |> Router.call([])
    assert clear_conn.status == 200

    assert %{
             "deviceId" => "dev1",
             "deleted" => false,
             "total" => 0,
             "events" => [],
             "status" => %{"state" => "stopped", "running" => false}
           } = Jason.decode!(clear_conn.resp_body)

    empty_conn = conn(:get, "/api/onvif/devices/dev1/events?limit=10") |> Router.call([])
    assert %{"total" => 0, "events" => []} = Jason.decode!(empty_conn.resp_body)
  end

  test "motion range rebuild endpoint builds camera-level ranges from legacy jsonl" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_motion_rebuild_api_#{System.unique_integer([:positive])}"
      )

    event_dir = Path.join(root, "events")
    motion_dir = Path.join(root, "motion-ranges")
    camera_name = "api_motion_cam"
    first_ms = DateTime.to_unix(~U[2026-05-01 18:00:10Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-01 18:00:20Z], :millisecond)

    config = %Config{
      cameras: [%Camera{name: camera_name, source: "rtsp://example.invalid/stream"}],
      onvif_devices: [
        %OnvifDevice{id: "dev-rebuild-api", host: "camera.local", source_streams: [camera_name]}
      ]
    }

    File.mkdir_p!(event_dir)

    File.write!(
      Path.join(event_dir, "dev-rebuild-api.jsonl"),
      [
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:10Z", "motion" => true}),
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:20Z", "motion" => false})
      ]
      |> Enum.join("\n")
      |> Kernel.<>("\n")
    )

    old_store_state = :sys.get_state(Store)
    old_event_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      :sys.replace_state(EventStore, fn _state -> old_event_state end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)
    :sys.replace_state(EventStore, fn _state -> %{dir: event_dir, motion_dir: motion_dir} end)

    conn =
      conn(
        :post,
        "/api/onvif/events/motion-ranges/rebuild",
        Jason.encode!(%{
          "cameras" => [camera_name],
          "maxEvents" => 10,
          "maxRanges" => 10
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "devices" => 1,
             "missingDevices" => 0,
             "cameras" => 1,
             "events" => 2,
             "ranges" => 1,
             "errors" => 0,
             "legacyFilesQueued" => 1,
             "truncated" => false
           } = Jason.decode!(conn.resp_body)

    assert [range] =
             MotionEventRangeStore.ranges(camera_name, first_ms - 1, first_ms + 60_000,
               dir: motion_dir
             )

    assert range.from_ms == first_ms
    assert range.to_ms == second_ms
  end

  test "motion range rebuild endpoint exposes async resumable job status" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_motion_rebuild_async_api_#{System.unique_integer([:positive])}"
      )

    event_dir = Path.join(root, "events")
    motion_dir = Path.join(root, "motion-ranges")
    camera_name = "api_motion_async_cam"
    existing_from_ms = DateTime.to_unix(~U[2026-05-01 17:00:00Z], :millisecond)
    existing_to_ms = DateTime.to_unix(~U[2026-05-01 17:00:10Z], :millisecond)
    first_ms = DateTime.to_unix(~U[2026-05-01 18:00:10Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-01 18:00:20Z], :millisecond)

    config = %Config{
      cameras: [%Camera{name: camera_name, source: "rtsp://example.invalid/stream"}],
      onvif_devices: [
        %OnvifDevice{
          id: "dev-rebuild-async-api",
          host: "camera.local",
          source_streams: [camera_name]
        }
      ]
    }

    File.mkdir_p!(event_dir)

    File.write!(
      Path.join(event_dir, "dev-rebuild-async-api.jsonl"),
      [
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:10Z", "motion" => true}),
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:20Z", "motion" => false})
      ]
      |> Enum.join("\n")
      |> Kernel.<>("\n")
    )

    old_store_state = :sys.get_state(Store)
    old_event_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store_state end)
      :sys.replace_state(EventStore, fn _state -> old_event_state end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)
    :sys.replace_state(EventStore, fn _state -> %{dir: event_dir, motion_dir: motion_dir} end)

    assert :ok =
             MotionEventRangeStore.append(
               camera_name,
               %{from_unix_ms: existing_from_ms, to_unix_ms: existing_to_ms},
               dir: motion_dir
             )

    conn =
      conn(
        :post,
        "/api/onvif/events/motion-ranges/rebuild",
        Jason.encode!(%{
          "async" => true,
          "cameras" => [camera_name],
          "batchEvents" => 1
        })
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 202
    assert %{"motionRangeRebuildJob" => %{"status" => "running"}} = Jason.decode!(conn.resp_body)

    job =
      wait_until(fn ->
        status_conn = conn(:get, "/api/onvif/events/motion-ranges/rebuild") |> Router.call([])
        body = Jason.decode!(status_conn.resp_body)
        job = body["motionRangeRebuildJob"]

        if job["status"] == "completed", do: job, else: false
      end)

    assert %{
             "devices" => 1,
             "devicesDone" => 1,
             "devicesTotal" => 1,
             "missingDevices" => 0,
             "cameras" => 1,
             "events" => 2,
             "ranges" => 1,
             "errors" => 0,
             "legacyFilesQueued" => 1,
             "truncated" => false
           } = job

    assert [existing_range, range] =
             MotionEventRangeStore.ranges(camera_name, existing_from_ms - 1, first_ms + 60_000,
               dir: motion_dir
             )

    assert existing_range.from_ms == existing_from_ms
    assert existing_range.to_ms == existing_to_ms
    assert range.from_ms == first_ms
    assert range.to_ms == second_ms
  end

  test "events endpoint uses received time when ONVIF event time is incorrectly in the future" do
    dir =
      Path.join(System.tmp_dir!(), "sms_onvif_api_events_#{System.unique_integer([:positive])}")

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok =
             EventStore.append(
               "dev1",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-02T11:41:00Z",
                 receivedAt: "2026-05-02T08:41:01Z",
                 motion: true,
                 motionTransition: %{from: false, to: true},
                 data: %{IsMotion: true}
               },
               7
             )

    conn =
      conn(
        :get,
        "/api/onvif/devices/dev1/events?from=2026-05-02T08:40:00Z&to=2026-05-02T08:42:00Z&timeline=true"
      )
      |> Router.call([])

    assert conn.status == 200
    corrected_unix_ms = DateTime.to_unix(~U[2026-05-02 08:41:01Z], :millisecond)

    assert %{
             "total" => 1,
             "events" => [
               %{"eventTime" => "2026-05-02T11:41:00Z", "unixMs" => ^corrected_unix_ms}
             ],
             "timelineEvents" => [%{"unixMs" => ^corrected_unix_ms}]
           } = Jason.decode!(conn.resp_body)

    future_conn =
      conn(
        :get,
        "/api/onvif/devices/dev1/events?from=2026-05-02T11:40:00Z&to=2026-05-02T11:42:00Z"
      )
      |> Router.call([])

    assert %{"total" => 0, "events" => []} = Jason.decode!(future_conn.resp_body)
  end

  test "event collectors endpoint lists persisted desired subscriptions" do
    {:ok, device} = Store.fetch_onvif_device("dev1")
    assert {:ok, _device} = Store.update_onvif_device(%{device | events_enabled: true})

    conn = conn(:get, "/api/onvif/events/subscriptions") |> Router.call([])

    assert conn.status == 200

    assert %{
             "total" => 1,
             "desired" => 1,
             "collectors" => [
               %{
                 "deviceId" => "dev1",
                 "eventsEnabled" => true,
                 "supported" => true,
                 "subscription" => %{"state" => "stopped", "running" => false}
               }
             ]
           } = Jason.decode!(conn.resp_body)
  end

  test "bulk event collectors starts and stops persistent subscriptions" do
    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      cond do
        request.body =~ "CreatePullPointSubscription" ->
          {:ok, subscription_response()}

        request.body =~ "PullMessages" ->
          {:ok, pull_messages_response()}

        request.body =~ "Unsubscribe" ->
          {:ok, unsubscribe_response()}

        true ->
          {:error, {:unexpected_request, request.body}}
      end
    end)

    start_conn =
      conn(
        :post,
        "/api/onvif/events/subscriptions/bulk",
        Jason.encode!(%{"action" => "start", "ids" => ["dev1"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert start_conn.status == 200

    assert %{
             "action" => "start",
             "selected" => 1,
             "ok" => 1,
             "failed" => 0
           } = Jason.decode!(start_conn.resp_body)

    assert {:ok, %{events_enabled: true}} = Store.fetch_onvif_device("dev1")

    collectors_conn = conn(:get, "/api/onvif/events/subscriptions") |> Router.call([])

    assert %{"total" => 1, "collectors" => [%{"deviceId" => "dev1", "eventsEnabled" => true}]} =
             Jason.decode!(collectors_conn.resp_body)

    stop_conn =
      conn(
        :post,
        "/api/onvif/events/subscriptions/bulk",
        Jason.encode!(%{"action" => "stop", "ids" => ["dev1"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert stop_conn.status == 200

    assert %{"action" => "stop", "selected" => 1, "ok" => 1, "failed" => 0} =
             Jason.decode!(stop_conn.resp_body)

    assert {:ok, %{events_enabled: false}} = Store.fetch_onvif_device("dev1")
  end

  test "runtime config reload returns JSON summary", %{config_path: config_path} do
    :ok =
      File.write!(
        config_path,
        Jason.encode!(
          Writer.to_map(%Config{
            cameras: [%Camera{name: "cam1", source: "rtsp://example.invalid/live"}],
            onvif_devices: [
              %OnvifDevice{id: "dev1", host: "10.0.0.1", events_enabled: true},
              %OnvifDevice{id: "dev2", host: "10.0.0.2", events_enabled: false}
            ]
          })
        )
      )

    conn =
      conn(:post, "/api/onvif/runtime/config/reload", Jason.encode!(%{}))
      |> put_json_content_type()
      |> OnvifRuntimeRouter.call([])

    assert conn.status == 200

    assert %{
             "ok" => true,
             "cameras" => 1,
             "onvifDevices" => 2,
             "eventCollectors" => 1
           } = Jason.decode!(conn.resp_body)
  end

  test "runtime router serves BEAM reductions profile" do
    old_debug = System.get_env("SESAME_DVR_DEBUG_ENABLED")
    System.put_env("SESAME_DVR_DEBUG_ENABLED", "1")

    on_exit(fn ->
      if is_nil(old_debug),
        do: System.delete_env("SESAME_DVR_DEBUG_ENABLED"),
        else: System.put_env("SESAME_DVR_DEBUG_ENABLED", old_debug)
    end)

    conn =
      conn(:get, "/api/system/beam_profile?duration_ms=100&limit=5")
      |> OnvifRuntimeRouter.call([])

    assert conn.status == 200

    assert %{
             "beamProfile" => %{
               "collectedAt" => collected_at,
               "totalReductionsDelta" => total_reductions,
               "byComponentModule" => component_rows
             }
           } = Jason.decode!(conn.resp_body)

    assert is_binary(collected_at)
    assert is_integer(total_reductions)
    assert is_list(component_rows)
  end

  test "bulk event collectors validates action and selection" do
    invalid_action_conn =
      conn(
        :post,
        "/api/onvif/events/subscriptions/bulk",
        Jason.encode!(%{"action" => "restart", "ids" => ["dev1"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert invalid_action_conn.status == 422
    assert %{"error" => "invalid_bulk_action"} = Jason.decode!(invalid_action_conn.resp_body)

    empty_conn =
      conn(
        :post,
        "/api/onvif/events/subscriptions/bulk",
        Jason.encode!(%{"action" => "stop", "ids" => []})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert empty_conn.status == 422
    assert %{"error" => "empty_selection"} = Jason.decode!(empty_conn.resp_body)
  end

  test "bulk devices endpoint deletes selected ONVIF devices in one request" do
    conn =
      conn(
        :post,
        "/api/onvif/devices/bulk",
        Jason.encode!(%{"action" => "delete", "ids" => ["dev1", "dev2", "missing"]})
      )
      |> put_json_content_type()
      |> Router.call([])

    assert conn.status == 200

    assert %{
             "action" => "delete",
             "selected" => 3,
             "ok" => 2,
             "failed" => 1,
             "results" => results
           } = Jason.decode!(conn.resp_body)

    assert Enum.any?(results, &match?(%{"id" => "dev1", "ok" => true}, &1))
    assert Enum.any?(results, &match?(%{"id" => "dev2", "ok" => true}, &1))
    assert Enum.any?(results, &match?(%{"id" => "missing", "ok" => false}, &1))
    assert Store.fetch_onvif_device("dev1") == :error
    assert Store.fetch_onvif_device("dev2") == :error
    assert {:ok, %OnvifDevice{}} = Store.fetch_onvif_device("dev3")
  end

  defp put_json_content_type(conn) do
    put_req_header(conn, "content-type", "application/json")
  end

  defp wait_until(fun, attempts \\ 50)

  defp wait_until(fun, attempts) when attempts > 0 do
    case fun.() do
      false ->
        Process.sleep(20)
        wait_until(fun, attempts - 1)

      nil ->
        Process.sleep(20)
        wait_until(fun, attempts - 1)

      result ->
        result
    end
  end

  defp wait_until(_fun, 0), do: flunk("condition was not met")

  defp subscription_response do
    """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
      <s:Body>
        <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
          <tev:SubscriptionReference>
            <wsa:Address>http://10.0.0.1:8899/onvif/subscription/1</wsa:Address>
            <wsa:ReferenceParameters><tev:SubscriptionId>1</tev:SubscriptionId></wsa:ReferenceParameters>
          </tev:SubscriptionReference>
          <wsnt:CurrentTime xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2">2026-05-01T18:00:00Z</wsnt:CurrentTime>
          <wsnt:TerminationTime xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2">2026-05-01T19:00:00Z</wsnt:TerminationTime>
        </tev:CreatePullPointSubscriptionResponse>
      </s:Body>
    </s:Envelope>
    """
  end

  defp pull_messages_response do
    """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body><tev:PullMessagesResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl"/></s:Body>
    </s:Envelope>
    """
  end

  defp unsubscribe_response do
    """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body><wsnt:UnsubscribeResponse xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2"/></s:Body>
    </s:Envelope>
    """
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
