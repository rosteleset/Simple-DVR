defmodule SesameDvr.OnvifTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Writer
  alias SesameDvr.EventLogStore
  alias SesameDvr.Onvif
  alias SesameDvr.Onvif.EventSubscriber
  alias SesameDvr.Onvif.EventStore
  alias SesameDvr.Onvif.Events
  alias SesameDvr.Onvif.MotionEventRangeStore

  setup do
    MotionEventRangeStore.reset_metrics!()

    unique = System.unique_integer([:positive])
    config_path = Path.join(System.tmp_dir!(), "sms_onvif_config_#{unique}.json")
    old_config_path = System.get_env("SESAME_DVR_CONFIG_PATH")

    System.put_env("SESAME_DVR_CONFIG_PATH", config_path)

    on_exit(fn ->
      restore_env("SESAME_DVR_CONFIG_PATH", old_config_path)
      File.rm(config_path)
    end)

    {:ok, config_path: config_path}
  end

  test "builds unique ONVIF candidates from RTSP URLs" do
    cameras = [
      %Camera{
        name: "cam1",
        source: "rtsp://admin:p%40ss@Camera-1.local:554/Streaming/Channels/101"
      },
      %Camera{
        name: "cam2",
        source: "rtsp://admin:p%40ss@camera-1.local/Streaming/Channels/102"
      },
      %Camera{name: "cam3", source: "https://example.invalid/video.ts"}
    ]

    assert [
             %OnvifDevice{
               name: "cam1",
               host: "camera-1.local",
               port: 80,
               path: "/onvif/device_service",
               username: "admin",
               password: "p@ss",
               source_streams: ["cam1", "cam2"]
             }
           ] = Onvif.candidates_from_cameras(cameras, ports: [80])
  end

  test "scan probes parsed candidates and persists only successful new devices", %{
    config_path: config_path
  } do
    existing = %OnvifDevice{
      id: "existing",
      host: "existing.local",
      port: 80,
      path: "/onvif/device_service",
      username: "admin",
      password: "secret"
    }

    config = %Config{
      cameras: [
        %Camera{name: "existing", source: "rtsp://admin:secret@existing.local/live"},
        %Camera{name: "ok", source: "rtsp://root:pass@ok.local/live"},
        %Camera{name: "bad", source: "rtsp://root:pass@bad.local/live"}
      ],
      onvif_devices: [existing]
    }

    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    :sys.replace_state(Store, fn _old_state -> config end)
    EventLogStore.clear()

    probe = fn
      %OnvifDevice{host: "ok.local"} ->
        {:ok, %{manufacturer: "Acme", model: "Cam"}}

      %OnvifDevice{host: "bad.local"} ->
        {:error, :timeout}
    end

    assert {:ok, result} = Onvif.scan_from_config(ports: [80], probe_fun: probe)
    assert result.skippedExisting == 1
    assert result.updatedExisting == 1
    assert result.failed == 1
    assert [%{"host" => "ok.local", "manufacturer" => "Acme", "model" => "Cam"}] = result.added

    assert [updated_existing, added] = Store.onvif_devices()
    assert updated_existing.id == existing.id
    assert updated_existing.name == "existing"
    assert updated_existing.source_streams == ["existing"]
    assert added.host == "ok.local"
    assert added.name == "ok"
    assert added.source_streams == ["ok"]
    assert added.last_status == "ok"

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert persisted["onvifDevices"] |> Enum.map(& &1["host"]) == ["existing.local", "ok.local"]

    events = EventLogStore.list(20)

    assert Enum.any?(
             events,
             &match?(%{event: "onvif_scan_started", candidates: 3, tested: 2}, &1)
           )

    assert Enum.any?(
             events,
             &match?(
               %{event: "onvif_scan_completed", candidates: 3, tested: 2, added: 1, failed: 1},
               &1
             )
           )
  end

  test "checks ONVIF capabilities and keeps previous cache on failure", %{
    config_path: config_path
  } do
    cached = %{"media" => %{"available" => true, "xaddr" => "http://old/media"}}

    ok = %OnvifDevice{
      id: "ok",
      host: "ok.local",
      port: 80,
      path: "/onvif/device_service"
    }

    bad = %OnvifDevice{
      id: "bad",
      host: "bad.local",
      port: 80,
      path: "/onvif/device_service",
      capabilities: cached,
      capabilities_status: "ok"
    }

    config = %Config{onvif_devices: [ok, bad]}
    File.write!(config_path, Jason.encode!(Writer.to_map(config)))
    :sys.replace_state(Store, fn _old_state -> config end)
    EventLogStore.clear()

    probe = fn
      %OnvifDevice{host: "ok.local"} ->
        {:ok,
         %{
           media: %{available: true, xaddr: "http://ok/media"},
           ptz: %{available: true}
         }}

      %OnvifDevice{host: "bad.local"} ->
        {:error, :timeout}
    end

    assert {:ok, result} =
             Onvif.check_capabilities(["ok", "bad", "missing"], capabilities_probe_fun: probe)

    assert result.selected == 3
    assert result.tested == 2
    assert result.ok == 1
    assert result.failed == 1
    assert result.missingIds == ["missing"]

    assert [saved_ok, saved_bad] = Store.onvif_devices()
    assert saved_ok.capabilities_status == "ok"
    assert saved_ok.capabilities["media"]["xaddr"] == "http://ok/media"
    assert saved_ok.capabilities["ptz"]["available"] == true
    assert saved_bad.capabilities == cached
    assert saved_bad.capabilities_status == "error"
    assert saved_bad.capabilities_error =~ ":timeout"

    persisted = config_path |> File.read!() |> Jason.decode!()
    assert [persisted_ok, persisted_bad] = persisted["onvifDevices"]
    assert persisted_ok["capabilities"]["media"]["xaddr"] == "http://ok/media"
    assert persisted_bad["capabilities"] == cached

    events = EventLogStore.list(20)

    assert Enum.any?(
             events,
             &match?(%{event: "onvif_capabilities_check_started", selected: 3, tested: 2}, &1)
           )

    assert Enum.any?(
             events,
             &match?(%{event: "onvif_capabilities_check_completed", ok: 1, failed: 1}, &1)
           )
  end

  test "parses ONVIF PullPoint motion messages and stores them by device" do
    body = """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body>
        <tev:PullMessagesResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
          <wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
            <wsnt:Topic>tns1:RuleEngine/CellMotionDetector/Motion</wsnt:Topic>
            <wsnt:Message>
              <tt:Message UtcTime="2026-05-01T18:00:00Z" PropertyOperation="Changed">
                <tt:Source><tt:SimpleItem Name="VideoSourceConfigurationToken" Value="profile_1"/></tt:Source>
                <tt:Data><tt:SimpleItem Name="IsMotion" Value="true"/></tt:Data>
              </tt:Message>
            </wsnt:Message>
          </wsnt:NotificationMessage>
          <wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
            <wsnt:Topic>tns1:Device/Trigger/DigitalInput</wsnt:Topic>
            <wsnt:Message><tt:Message UtcTime="2026-05-01T18:00:01Z"/></wsnt:Message>
          </wsnt:NotificationMessage>
        </tev:PullMessagesResponse>
      </s:Body>
    </s:Envelope>
    """

    assert {:ok, [event]} = Events.parse_pull_messages(body)
    assert event.topic == "tns1:RuleEngine/CellMotionDetector/Motion"
    assert event.motion == true
    assert event.eventTime == "2026-05-01T18:00:00Z"
    assert event.operation == "Changed"
    assert event.data == %{"IsMotion" => true}

    dir = Path.join(System.tmp_dir!(), "sms_onvif_events_#{System.unique_integer([:positive])}")
    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok = EventStore.append("dev1", event, 7)
    assert %{total: 1, events: [stored]} = EventStore.list("dev1", %{"limit" => "10"})
    assert stored["topic"] == "tns1:RuleEngine/CellMotionDetector/Motion"
    assert stored["data"]["IsMotion"] == true
  end

  test "stores motion event ranges in camera-level append log" do
    root =
      Path.join(System.tmp_dir!(), "sms_onvif_event_ranges_#{System.unique_integer([:positive])}")

    event_dir = Path.join(root, "events")
    motion_dir = Path.join(root, "motion-ranges")
    volume = %Config.Storage.Volume{id: "default", root: Path.join(root, "volume")}
    camera_name = "cam_event_ranges"
    hour_key = "2026/05/01/18"
    hour_path = Path.join([volume.root, "segments", camera_name | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-01 18:00:10Z], :millisecond)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment")

    config = %Config{
      cameras: [%Camera{name: camera_name, source: "rtsp://example.invalid/stream"}],
      onvif_devices: [
        %OnvifDevice{id: "dev-ranges", host: "camera.local", source_streams: [camera_name]}
      ],
      storage: %Config.Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %Config.Storage.WritePolicy{type: "single", volume_id: volume.id}
      }
    }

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
             EventStore.append(
               "dev-ranges",
               %{eventTime: "2026-05-01T18:00:10Z", motion: true},
               7
             )

    assert :ok =
             EventStore.append(
               "dev-ranges",
               %{eventTime: "2026-05-01T18:00:20Z", motion: false},
               7
             )

    assert [range] =
             MotionEventRangeStore.ranges(camera_name, first_ms - 1, first_ms + 60_000,
               dir: motion_dir
             )

    assert range.from_ms == first_ms
    assert range.to_ms == DateTime.to_unix(~U[2026-05-01 18:00:20Z], :millisecond)

    stats = MotionEventRangeStore.stats(dir: motion_dir)
    assert stats.append.calls == 1
    assert stats.append.items == 1
    assert stats.append.errors == 0
    assert stats.read.calls == 1
    assert stats.read.items == 1
    assert stats.read.ranges == 1

    assert :error = SesameDvr.Storage.HourIndex.load_summary(hour_path)

    assert {:ok, %{deleted: false}} = EventStore.clear("dev-ranges")

    assert [] =
             MotionEventRangeStore.ranges(camera_name, first_ms - 1, first_ms + 60_000,
               dir: motion_dir
             )
  end

  test "maintains and rebuilds motion event day index" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_motion_index_#{System.unique_integer([:positive])}"
      )

    motion_dir = Path.join(root, "motion-ranges")
    camera_name = "cam.motion-index"
    first_ms = DateTime.to_unix(~U[2026-05-01 18:00:10Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-02 00:00:10Z], :millisecond)

    on_exit(fn -> File.rm_rf(root) end)

    assert :ok =
             MotionEventRangeStore.append(
               camera_name,
               %{from_unix_ms: first_ms, to_unix_ms: first_ms + 1_000},
               dir: motion_dir
             )

    assert :ok =
             MotionEventRangeStore.append(
               camera_name,
               %{from_unix_ms: first_ms + 5_000, to_unix_ms: first_ms + 6_000},
               dir: motion_dir
             )

    assert {:ok, %{entries: entries}} =
             MotionEventRangeStore.load_index(camera_name, dir: motion_dir)

    assert Enum.sort(Map.keys(entries)) == ["2026-05-01"]

    assert :ok =
             MotionEventRangeStore.append(
               camera_name,
               %{from_unix_ms: second_ms, to_unix_ms: second_ms + 1_000},
               dir: motion_dir
             )

    assert {:ok, %{entries: entries}} =
             MotionEventRangeStore.load_index(camera_name, dir: motion_dir)

    assert Enum.sort(Map.keys(entries)) == ["2026-05-01", "2026-05-02"]

    File.rm!(MotionEventRangeStore.index_path(camera_name, dir: motion_dir))

    assert {:ok, rebuilt, true} =
             MotionEventRangeStore.rebuild_index(camera_name, dir: motion_dir)

    assert Enum.sort(Map.keys(rebuilt.entries)) == ["2026-05-01", "2026-05-02"]

    cutoff_ms = DateTime.to_unix(~U[2026-05-02 00:00:00Z], :millisecond)

    assert {:ok, [expired], false} =
             MotionEventRangeStore.expired_index_entries(camera_name, cutoff_ms, dir: motion_dir)

    assert expired.day == "2026-05-01"
    assert :ok = MotionEventRangeStore.delete_index_days(camera_name, [expired], dir: motion_dir)

    assert {:ok, %{entries: entries}} =
             MotionEventRangeStore.load_index(camera_name, dir: motion_dir)

    assert Enum.sort(Map.keys(entries)) == ["2026-05-02"]
  end

  test "rebuilds camera-level motion ranges from legacy event jsonl" do
    root =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_event_rebuild_#{System.unique_integer([:positive])}"
      )

    event_dir = Path.join(root, "events")
    motion_dir = Path.join(root, "motion-ranges")
    camera_name = "cam_event_rebuild"
    first_ms = DateTime.to_unix(~U[2026-05-01 18:00:10Z], :millisecond)
    second_ms = DateTime.to_unix(~U[2026-05-01 18:00:20Z], :millisecond)

    config = %Config{
      cameras: [%Camera{name: camera_name, source: "rtsp://example.invalid/stream"}],
      onvif_devices: [
        %OnvifDevice{id: "dev-rebuild", host: "camera.local", source_streams: [camera_name]}
      ]
    }

    File.mkdir_p!(event_dir)

    File.write!(
      Path.join(event_dir, "dev-rebuild.jsonl"),
      [
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:10Z", "motion" => true}),
        Jason.encode!(%{"eventTime" => "2026-05-01T18:00:20Z", "motion" => false})
      ]
      |> Enum.join("\n")
      |> Kernel.<>("\n")
    )

    old_event_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_event_state end)
      File.rm_rf(root)
    end)

    :sys.replace_state(EventStore, fn _state -> %{dir: event_dir, motion_dir: motion_dir} end)

    assert {:ok, summary} =
             EventStore.rebuild_motion_ranges(
               config: config,
               replace?: true,
               max_events: 10,
               max_ranges: 10
             )

    assert summary.devices == 1
    assert summary.missingDevices == 0
    assert summary.cameras == 1
    assert summary.events == 2
    assert summary.ranges == 1
    assert summary.errors == 0
    refute summary.truncated

    assert [range] =
             MotionEventRangeStore.ranges(camera_name, first_ms - 1, first_ms + 60_000,
               dir: motion_dir
             )

    assert range.from_ms == first_ms
    assert range.to_ms == second_ms
  end

  test "parses ONVIF PullPoint motion false messages as boolean state" do
    body = """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body>
        <tev:PullMessagesResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
          <wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
            <wsnt:Topic Dialect="http://www.onvif.org/ver10/tev/topicExpression/ConcreteSet">tns1:RuleEngine/CellMotionDetector/Motion</wsnt:Topic>
            <wsnt:Message>
              <tt:Message UtcTime="2026-05-02T07:38:58Z" PropertyOperation="Changed">
                <tt:Source>
                  <tt:SimpleItem Name="VideoSourceConfigurationToken" Value="000" />
                  <tt:SimpleItem Name="VideoAnalyticsConfigurationToken" Value="000" />
                  <tt:SimpleItem Name="Rule" Value="MyMotionDetectorRule" />
                </tt:Source>
                <tt:Data>
                  <tt:SimpleItem Name="IsMotion" Value="false" />
                </tt:Data>
              </tt:Message>
            </wsnt:Message>
          </wsnt:NotificationMessage>
        </tev:PullMessagesResponse>
      </s:Body>
    </s:Envelope>
    """

    assert {:ok, [event]} = Events.parse_pull_messages(body)
    assert event.topic == "tns1:RuleEngine/CellMotionDetector/Motion"
    assert event.motion == false
    assert event.eventTime == "2026-05-02T07:38:58Z"
    assert event.operation == "Changed"
    assert event.data == %{"IsMotion" => false}
  end

  test "parses ONVIF motion State simple item as motion state" do
    body = """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body>
        <tev:PullMessagesResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
          <wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
            <wsnt:Topic>tns1:RuleEngine/MotionDetector/Event</wsnt:Topic>
            <wsnt:Message>
              <tt:Message UtcTime="2026-05-02T07:39:10Z" PropertyOperation="Changed">
                <tt:Source>
                  <tt:SimpleItem Name="Rule" Value="MyMotionDetectorRule" />
                </tt:Source>
                <tt:Data>
                  <tt:SimpleItem Name="State" Value="true" />
                </tt:Data>
              </tt:Message>
            </wsnt:Message>
          </wsnt:NotificationMessage>
        </tev:PullMessagesResponse>
      </s:Body>
    </s:Envelope>
    """

    assert {:ok, [event]} = Events.parse_pull_messages(body)
    assert event.topic == "tns1:RuleEngine/MotionDetector/Event"
    assert event.motion == true
    assert event.eventTime == "2026-05-02T07:39:10Z"
    assert event.operation == "Changed"
    assert event.data == %{"State" => true}
  end

  test "does not treat generic ONVIF State simple item as motion" do
    body = """
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
      <s:Body>
        <tev:PullMessagesResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
          <wsnt:NotificationMessage xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2" xmlns:tt="http://www.onvif.org/ver10/schema">
            <wsnt:Topic>tns1:Device/Trigger/DigitalInput</wsnt:Topic>
            <wsnt:Message>
              <tt:Message UtcTime="2026-05-02T07:39:10Z" PropertyOperation="Changed">
                <tt:Source>
                  <tt:SimpleItem Name="InputToken" Value="1" />
                </tt:Source>
                <tt:Data>
                  <tt:SimpleItem Name="State" Value="true" />
                </tt:Data>
              </tt:Message>
            </wsnt:Message>
          </wsnt:NotificationMessage>
        </tev:PullMessagesResponse>
      </s:Body>
    </s:Envelope>
    """

    assert {:ok, []} = Events.parse_pull_messages(body)
  end

  test "extracts SOAP fault text with dash-prefixed namespaces" do
    body = """
    <SOAP-ENV:Envelope xmlns:SOAP-ENV="http://www.w3.org/2003/05/soap-envelope" xmlns:ter="http://www.onvif.org/ver10/error">
      <SOAP-ENV:Body>
        <SOAP-ENV:Fault>
          <SOAP-ENV:Code>
            <SOAP-ENV:Value>SOAP-ENV:Receiver</SOAP-ENV:Value>
            <SOAP-ENV:Subcode>
              <SOAP-ENV:Value>ter:SubscribeCreationFailedFault</SOAP-ENV:Value>
            </SOAP-ENV:Subcode>
          </SOAP-ENV:Code>
          <SOAP-ENV:Reason>
            <SOAP-ENV:Text xml:lang="en">No idle pullpoint.</SOAP-ENV:Text>
          </SOAP-ENV:Reason>
        </SOAP-ENV:Fault>
      </SOAP-ENV:Body>
    </SOAP-ENV:Envelope>
    """

    assert {:error, {:soap_fault, "No idle pullpoint."}} = Events.parse_pull_messages(body)
  end

  test "stores receivedAt as effective event time when camera eventTime is stale" do
    dir =
      Path.join(System.tmp_dir!(), "sms_onvif_events_skew_#{System.unique_integer([:positive])}")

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
                 eventTime: "2026-05-02T12:40:17Z",
                 receivedAt: "2026-05-02T13:39:10Z",
                 motion: true
               },
               7
             )

    assert %{total: 1, events: [stored], timelineEvents: [timeline_event]} =
             EventStore.list("dev1", %{
               "from" => "1777729000000",
               "to" => "1777729200000",
               "timeline" => "true"
             })

    assert stored["unixMs"] == 1_777_729_150_000
    assert timeline_event["unixMs"] == 1_777_729_150_000
  end

  test "stores live ONVIF events without writing legacy jsonl" do
    dir =
      Path.join(System.tmp_dir!(), "sms_onvif_events_live_#{System.unique_integer([:positive])}")

    old_state = :sys.get_state(EventStore)
    device_id = "dev_trim"
    path = Path.join(dir, "#{device_id}.jsonl")

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok =
             EventStore.append(
               device_id,
               %{topic: "motion", eventTime: "2026-05-02T12:00:00Z", motion: false},
               7
             )

    refute File.exists?(path)

    assert %{total: 1, events: [%{"motion" => false}]} =
             EventStore.list(device_id, %{"limit" => "10"})
  end

  test "stores ONVIF events without preparing the legacy event directory" do
    dir =
      Path.join(System.tmp_dir!(), "sms_onvif_events_dir_#{System.unique_integer([:positive])}")

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok =
             EventStore.append(
               "dev1",
               %{topic: "motion", eventTime: "2026-05-02T12:00:00Z", motion: true},
               0
             )

    refute File.exists?(dir)

    assert {:ok, _removed} = File.rm_rf(dir)

    assert :ok =
             EventStore.append(
               "dev2",
               %{topic: "motion", eventTime: "2026-05-02T12:00:01Z", motion: false},
               0
             )

    assert %{total: 1, events: [%{"motion" => false}]} =
             EventStore.list("dev2", %{"limit" => "10"})
  end

  test "streams ONVIF event timeline chunks without returning the list page" do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_events_chunk_#{System.unique_integer([:positive])}"
      )

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    for {time, motion} <- [
          {"2026-05-01T17:59:50Z", false},
          {"2026-05-01T18:00:10Z", true},
          {"2026-05-01T18:00:20Z", false},
          {"2026-05-01T18:01:00Z", true}
        ] do
      assert :ok =
               EventStore.append(
                 "dev_chunk",
                 %{topic: "motion", eventTime: time, motion: motion},
                 7
               )
    end

    assert %{
             total: 0,
             events: [],
             timelineEvents: [
               %{"eventTime" => "2026-05-01T17:59:50Z"},
               %{"eventTime" => "2026-05-01T18:00:10Z"},
               %{"eventTime" => "2026-05-01T18:00:20Z"}
             ]
           } =
             EventStore.list("dev_chunk", %{
               "events" => "false",
               "timeline" => "true",
               "timelineCarry" => "true",
               "timelineFrom" => "2026-05-01T18:00:00Z",
               "timelineTo" => "2026-05-01T18:00:30Z"
             })
  end

  test "normalizes unzoned ONVIF eventTime through camera time offset instead of receivedAt" do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_events_offset_#{System.unique_integer([:positive])}"
      )

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    assert :ok =
             EventStore.append(
               "dev_offset",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-04T03:33:20",
                 receivedAt: "2026-05-04T00:40:00Z",
                 cameraTimeOffsetMs: 10_800_000,
                 motion: false
               },
               7
             )

    assert %{total: 1, events: [stored], timelineEvents: [timeline_event]} =
             EventStore.list("dev_offset", %{
               "from" => "1777854700000",
               "to" => "1777854900000",
               "timeline" => "true"
             })

    assert stored["unixMs"] == 1_777_854_800_000
    assert timeline_event["unixMs"] == 1_777_854_800_000
  end

  test "does not apply camera time offset to explicitly UTC ONVIF eventTime" do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_events_zoned_offset_#{System.unique_integer([:positive])}"
      )

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    expected_unix_ms = DateTime.to_unix(~U[2026-05-04 10:12:47Z], :millisecond)

    assert :ok =
             EventStore.append(
               "dev_zoned_offset",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-04T10:12:47Z",
                 receivedAt: "2026-05-04T10:12:48Z",
                 cameraTimeOffsetMs: 10_800_000,
                 motion: false
               },
               7
             )

    assert %{total: 1, events: [stored], timelineEvents: [timeline_event]} =
             EventStore.list("dev_zoned_offset", %{
               "from" => DateTime.to_unix(~U[2026-05-04 10:12:40Z], :millisecond),
               "to" => DateTime.to_unix(~U[2026-05-04 10:13:00Z], :millisecond),
               "timeline" => "true"
             })

    assert stored["unixMs"] == expected_unix_ms
    assert timeline_event["unixMs"] == expected_unix_ms
  end

  test "does not apply camera time offset when unzoned ONVIF eventTime matches receivedAt" do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sms_onvif_events_unzoned_utc_offset_#{System.unique_integer([:positive])}"
      )

    old_state = :sys.get_state(EventStore)

    on_exit(fn ->
      :sys.replace_state(EventStore, fn _state -> old_state end)
      File.rm_rf(dir)
    end)

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    expected_unix_ms = DateTime.to_unix(~U[2026-05-04 12:07:08Z], :millisecond)

    assert :ok =
             EventStore.append(
               "dev_unzoned_utc_offset",
               %{
                 topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                 eventTime: "2026-05-04T12:07:08",
                 receivedAt: "2026-05-04T12:07:10Z",
                 cameraTimeOffsetMs: 10_800_000,
                 motion: false
               },
               7
             )

    assert %{total: 1, events: [stored], timelineEvents: [timeline_event]} =
             EventStore.list("dev_unzoned_utc_offset", %{
               "from" => DateTime.to_unix(~U[2026-05-04 12:07:00Z], :millisecond),
               "to" => DateTime.to_unix(~U[2026-05-04 12:07:20Z], :millisecond),
               "timeline" => "true"
             })

    assert stored["unixMs"] == expected_unix_ms
    assert timeline_event["unixMs"] == expected_unix_ms
  end

  test "keeps only ONVIF motion state transitions" do
    events = [
      %{topic: "tns1:RuleEngine/CellMotionDetector/Motion", source: %{token: "1"}, motion: true},
      %{topic: "tns1:RuleEngine/CellMotionDetector/Motion", source: %{token: "1"}, motion: true},
      %{topic: "tns1:RuleEngine/CellMotionDetector/Motion", source: %{token: "1"}, motion: false},
      %{topic: "tns1:RuleEngine/CellMotionDetector/Motion", source: %{token: "1"}, motion: false},
      %{topic: "tns1:RuleEngine/CellMotionDetector/Motion", source: %{token: "1"}, motion: nil}
    ]

    assert {stored, motion_state, 3} = EventSubscriber.filter_motion_transitions(events)
    assert Enum.map(stored, & &1.motion) == [true, false]
    assert Enum.at(stored, 0).motionTransition == %{from: nil, to: true}
    assert Enum.at(stored, 1).motionTransition == %{from: true, to: false}

    assert {[], _motion_state, 1} =
             EventSubscriber.filter_motion_transitions(
               [
                 %{
                   topic: "tns1:RuleEngine/CellMotionDetector/Motion",
                   source: %{token: "1"},
                   motion: false
                 }
               ],
               motion_state
             )
  end

  test "creates ONVIF PullPoint motion subscription through events XAddr" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://camera.local/onvif/Events"
      assert request.body =~ "CreatePullPointSubscription"
      assert request.body =~ "CellMotionDetector/Motion"

      {:ok,
       """
       <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
         <s:Body>
           <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
             <tev:SubscriptionReference>
               <wsa:Address>http://camera.local/onvif/subscription/1</wsa:Address>
               <wsa:ReferenceParameters><tev:SubscriptionId>1</tev:SubscriptionId></wsa:ReferenceParameters>
             </tev:SubscriptionReference>
             <wsnt:CurrentTime xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2">2026-05-01T18:00:00Z</wsnt:CurrentTime>
             <wsnt:TerminationTime xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2">2026-05-01T19:00:00Z</wsnt:TerminationTime>
           </tev:CreatePullPointSubscriptionResponse>
         </s:Body>
       </s:Envelope>
       """}
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev1",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok,
            %{
              url: "http://camera.local/onvif/subscription/1",
              filtered: true,
              termination_time: "2026-05-01T19:00:00Z"
            }} = Events.create_subscription(device)
  end

  test "rewrites ONVIF events XAddr host to configured device endpoint" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://10.63.253.115:8080/onvif/events"
      assert request.body =~ "CreatePullPointSubscription"

      {:ok,
       """
       <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
         <s:Body>
           <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
             <tev:SubscriptionReference>
               <wsa:Address>http://192.168.2.50/onvif/subscription/1</wsa:Address>
             </tev:SubscriptionReference>
           </tev:CreatePullPointSubscriptionResponse>
         </s:Body>
       </s:Envelope>
       """}
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev_rewrite_events",
      host: "10.63.253.115",
      port: 8080,
      path: "/onvif/device_service",
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://192.168.2.50:80/onvif/events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert Events.event_xaddr(device) == "http://10.63.253.115:8080/onvif/events"

    assert {:ok, %{url: "http://10.63.253.115:8080/onvif/subscription/1"}} =
             Events.create_subscription(device)
  end

  test "reads ONVIF camera time offset from GetSystemDateAndTime" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://camera.local/onvif/device_service"
      assert request.body =~ "GetSystemDateAndTime"

      {:ok,
       """
       <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
         <s:Body>
           <tds:GetSystemDateAndTimeResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
             <tds:SystemDateAndTime>
               <tt:UTCDateTime xmlns:tt="http://www.onvif.org/ver10/schema">
                 <tt:Time><tt:Hour>0</tt:Hour><tt:Minute>33</tt:Minute><tt:Second>20</tt:Second></tt:Time>
                 <tt:Date><tt:Year>2026</tt:Year><tt:Month>5</tt:Month><tt:Day>4</tt:Day></tt:Date>
               </tt:UTCDateTime>
               <tt:LocalDateTime xmlns:tt="http://www.onvif.org/ver10/schema">
                 <tt:Time><tt:Hour>3</tt:Hour><tt:Minute>33</tt:Minute><tt:Second>20</tt:Second></tt:Time>
                 <tt:Date><tt:Year>2026</tt:Year><tt:Month>5</tt:Month><tt:Day>4</tt:Day></tt:Date>
               </tt:LocalDateTime>
             </tds:SystemDateAndTime>
           </tds:GetSystemDateAndTimeResponse>
         </s:Body>
       </s:Envelope>
       """}
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev_time",
      host: "camera.local",
      port: 80,
      path: "/onvif/device_service",
      username: "admin",
      password: "secret",
      capabilities: %{
        "device" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/device_service"
        }
      }
    }

    server_now_ms =
      DateTime.from_iso8601("2026-05-04T00:33:20Z") |> elem(1) |> DateTime.to_unix(:millisecond)

    assert {:ok, %{event_time_offset_ms: 10_800_000}} =
             Events.device_time_offset_ms(device, server_now_ms: server_now_ms)
  end

  test "rewrites ONVIF device XAddr host when reading camera time" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://10.63.253.115:8080/onvif/device"
      assert request.body =~ "GetSystemDateAndTime"

      {:ok,
       """
       <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope">
         <s:Body>
           <tds:GetSystemDateAndTimeResponse xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
             <tds:SystemDateAndTime>
               <tt:UTCDateTime xmlns:tt="http://www.onvif.org/ver10/schema">
                 <tt:Time><tt:Hour>0</tt:Hour><tt:Minute>33</tt:Minute><tt:Second>20</tt:Second></tt:Time>
                 <tt:Date><tt:Year>2026</tt:Year><tt:Month>5</tt:Month><tt:Day>4</tt:Day></tt:Date>
               </tt:UTCDateTime>
             </tds:SystemDateAndTime>
           </tds:GetSystemDateAndTimeResponse>
         </s:Body>
       </s:Envelope>
       """}
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev_rewrite_time",
      host: "10.63.253.115",
      port: 8080,
      path: "/onvif/device_service",
      capabilities: %{
        "device" => %{
          "available" => true,
          "xaddr" => "http://192.168.2.50:80/onvif/device"
        }
      }
    }

    server_now_ms =
      DateTime.from_iso8601("2026-05-04T00:33:20Z") |> elem(1) |> DateTime.to_unix(:millisecond)

    assert {:ok, %{event_time_offset_ms: 0}} =
             Events.device_time_offset_ms(device, server_now_ms: server_now_ms)
  end

  test "falls back to unfiltered ONVIF subscription when filtered request returns HTTP 500" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://camera.local/onvif/Events"
      assert request.body =~ "CreatePullPointSubscription"

      if request.body =~ "CellMotionDetector/Motion" do
        send(parent, :filtered_subscription_attempt)
        {:error, {:http_status, 500, nil}}
      else
        send(parent, :unfiltered_subscription_attempt)

        {:ok,
         """
         <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
           <s:Body>
             <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
               <tev:SubscriptionReference>
                 <wsa:Address>http://camera.local/onvif/subscription/2</wsa:Address>
               </tev:SubscriptionReference>
             </tev:CreatePullPointSubscriptionResponse>
           </s:Body>
         </s:Envelope>
         """}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev1",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, %{url: "http://camera.local/onvif/subscription/2", filtered: false}} =
             Events.create_subscription(device)

    assert_received :filtered_subscription_attempt
    assert_received :unfiltered_subscription_attempt
  end

  test "falls back to unfiltered ONVIF subscription when camera rejects topic filter" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.url == "http://camera.local/onvif/Events"
      assert request.body =~ "CreatePullPointSubscription"

      if request.body =~ "CellMotionDetector/Motion" do
        send(parent, :filtered_subscription_attempt)
        {:error, {:http_status, 400, "wsnt:InvalidFilterFault"}}
      else
        send(parent, :unfiltered_subscription_attempt)

        {:ok,
         """
         <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
           <s:Body>
             <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
               <tev:SubscriptionReference>
                 <wsa:Address>http://camera.local/onvif/subscription/400</wsa:Address>
               </tev:SubscriptionReference>
             </tev:CreatePullPointSubscriptionResponse>
           </s:Body>
         </s:Envelope>
         """}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "dev_invalid_filter",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, %{url: "http://camera.local/onvif/subscription/400", filtered: false}} =
             Events.create_subscription(device)

    assert_received :filtered_subscription_attempt
    assert_received :unfiltered_subscription_attempt
  end

  test "PullMessages HTTP timeout is longer than the ONVIF long-poll window" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      assert request.body =~ "PullMessages"
      assert request.body =~ "<tev:Timeout>PT5S</tev:Timeout>"
      assert request.body =~ "<tev:MessageLimit>50</tev:MessageLimit>"
      assert request.timeout_ms > 5_000
      {:ok, "<s:Body><tev:PullMessagesResponse/></s:Body>"}
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{id: "dev1", host: "camera.local", port: 8899}
    subscription = %{url: "http://camera.local/onvif/subscription/1"}

    assert {:ok, []} = Events.pull_messages(device, subscription)
  end

  test "event subscriber schedules the next pull only after the current pull completes" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()
    pull_counter = :atomics.new(1, [])

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      cond do
        request.body =~ "CreatePullPointSubscription" ->
          {:ok,
           """
           <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
             <s:Body>
               <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
                 <tev:SubscriptionReference>
                   <wsa:Address>http://camera.local/onvif/subscription/1</wsa:Address>
                 </tev:SubscriptionReference>
               </tev:CreatePullPointSubscriptionResponse>
             </s:Body>
           </s:Envelope>
           """}

        request.body =~ "PullMessages" ->
          count = :atomics.add_get(pull_counter, 1, 1)
          send(parent, {:pull_started, count})

          receive do
            {:release_pull, ^count} -> {:ok, "<s:Body><tev:PullMessagesResponse/></s:Body>"}
          after
            1_000 -> {:error, :test_pull_timeout}
          end

        request.body =~ "Unsubscribe" ->
          {:ok, "<s:Body><wsnt:UnsubscribeResponse/></s:Body>"}

        true ->
          {:error, {:unexpected_request, request.body}}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "poll_guard_#{System.unique_integer([:positive])}",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      events_pull_interval_ms: 500,
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, pid} = EventSubscriber.start_link(device)
    assert_receive {:pull_started, 1}, 500
    refute_receive {:pull_started, 2}, 650

    send(pid, {:release_pull, 1})
    assert_receive {:pull_started, 2}, 800

    send(pid, {:release_pull, 2})
    GenServer.stop(pid)
  end

  test "event subscriber drains full PullMessages batches without waiting the poll interval" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()
    pull_counter = :atomics.new(1, [])

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      cond do
        request.body =~ "CreatePullPointSubscription" ->
          {:ok,
           """
           <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
             <s:Body>
               <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
                 <tev:SubscriptionReference>
                   <wsa:Address>http://camera.local/onvif/subscription/1</wsa:Address>
                 </tev:SubscriptionReference>
               </tev:CreatePullPointSubscriptionResponse>
             </s:Body>
           </s:Envelope>
           """}

        request.body =~ "PullMessages" ->
          count = :atomics.add_get(pull_counter, 1, 1)
          assert request.body =~ "<tev:MessageLimit>50</tev:MessageLimit>"
          send(parent, {:pull_started, count})

          response =
            if count == 1,
              do: pull_response_with_notifications(50),
              else: pull_response_with_notifications(0)

          {:ok, response}

        request.body =~ "Unsubscribe" ->
          {:ok, "<s:Body><wsnt:UnsubscribeResponse/></s:Body>"}

        true ->
          {:error, {:unexpected_request, request.body}}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "pull_drain_#{System.unique_integer([:positive])}",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      events_pull_interval_ms: 30_000,
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, pid} = EventSubscriber.start_link(device)
    assert_receive {:pull_started, 1}, 500
    assert_receive {:pull_started, 2}, 500
    refute_receive {:pull_started, 3}, 300

    GenServer.stop(pid)
  end

  test "event subscriber logs subscription failures with ONVIF device context" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()
    EventLogStore.clear()

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      if request.body =~ "CreatePullPointSubscription" do
        send(parent, :subscription_attempted)
        {:error, {:http_status, 400, "bad topic"}}
      else
        {:error, {:unexpected_request, request.body}}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "log_context_#{System.unique_integer([:positive])}",
      name: "front gate",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      source_streams: ["front-stream"],
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, pid} = EventSubscriber.start_link(device)
    assert_receive :subscription_attempted, 500
    Process.sleep(25)

    assert log =
             EventLogStore.list(20)
             |> Enum.find(&(&1.event == "onvif_events_subscription_failed"))

    assert log.message =~ "front gate"
    assert log.message =~ "http://camera.local/onvif/Events"
    assert log.onvifDeviceId == device.id
    assert log.deviceName == "front gate"
    assert log.sourceStreams == ["front-stream"]

    GenServer.stop(pid)
  end

  test "event subscriber stores collector connection loss and restoration events" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    old_store_state = :sys.get_state(EventStore)
    dir = Path.join(System.tmp_dir!(), "sms_onvif_events_#{System.unique_integer([:positive])}")
    parent = self()
    subscription_counter = :atomics.new(1, [])
    pull_counter = :atomics.new(1, [])

    :sys.replace_state(EventStore, fn _old_state -> %{dir: dir} end)

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      cond do
        request.body =~ "CreatePullPointSubscription" ->
          count = :atomics.add_get(subscription_counter, 1, 1)
          send(parent, {:subscription_created, count})

          {:ok,
           """
           <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
             <s:Body>
               <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
                 <tev:SubscriptionReference>
                   <wsa:Address>http://camera.local/onvif/subscription/#{count}</wsa:Address>
                 </tev:SubscriptionReference>
               </tev:CreatePullPointSubscriptionResponse>
             </s:Body>
           </s:Envelope>
           """}

        request.body =~ "PullMessages" ->
          count = :atomics.add_get(pull_counter, 1, 1)

          if count == 1 do
            send(parent, {:pull_failed, count})
            {:error, :econnrefused}
          else
            send(parent, {:pull_ok, count})
            {:ok, "<s:Body><tev:PullMessagesResponse/></s:Body>"}
          end

        request.body =~ "Unsubscribe" ->
          {:ok, "<s:Body><wsnt:UnsubscribeResponse/></s:Body>"}

        true ->
          {:error, {:unexpected_request, request.body}}
      end
    end)

    on_exit(fn ->
      restore_app_env(:onvif_events_client, old_client)
      :sys.replace_state(EventStore, fn _state -> old_store_state end)
      File.rm_rf(dir)
    end)

    device = %OnvifDevice{
      id: "connection_events_#{System.unique_integer([:positive])}",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      events_pull_interval_ms: 500,
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, pid} = EventSubscriber.start_link(device)
    assert_receive {:subscription_created, 1}, 500
    assert_receive {:pull_failed, 1}, 500

    assert %{state: "error", connectionState: "offline"} = GenServer.call(pid, :status)
    assert %{total: 1, events: [lost]} = EventStore.list(device.id, %{"limit" => "10"})
    assert lost["operation"] == "collector_connection_lost"
    assert lost["data"]["status"] == "offline"
    assert lost["data"]["request"] == "pull"
    assert lost["data"]["reason"] =~ ":econnrefused"

    send(pid, :connect)
    assert_receive {:subscription_created, 2}, 500

    assert %{state: "running", connectionState: "online"} = GenServer.call(pid, :status)
    assert %{total: 2, events: events} = EventStore.list(device.id, %{"limit" => "10"})

    operations = Enum.map(events, & &1["operation"])
    assert "collector_connection_lost" in operations
    assert "collector_connection_restored" in operations

    restored = Enum.find(events, &(&1["operation"] == "collector_connection_restored"))
    assert restored["data"]["status"] == "online"
    assert restored["data"]["request"] == "subscribe"

    GenServer.stop(pid)
  end

  test "event subscriber keeps running when PullMessages times out" do
    old_client = Application.get_env(:sesame_dvr, :onvif_events_client)
    parent = self()
    pull_counter = :atomics.new(1, [])

    Application.put_env(:sesame_dvr, :onvif_events_client, fn :soap_post, request ->
      cond do
        request.body =~ "CreatePullPointSubscription" ->
          {:ok,
           """
           <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:wsa="http://www.w3.org/2005/08/addressing">
             <s:Body>
               <tev:CreatePullPointSubscriptionResponse xmlns:tev="http://www.onvif.org/ver10/events/wsdl">
                 <tev:SubscriptionReference>
                   <wsa:Address>http://camera.local/onvif/subscription/1</wsa:Address>
                 </tev:SubscriptionReference>
               </tev:CreatePullPointSubscriptionResponse>
             </s:Body>
           </s:Envelope>
           """}

        request.body =~ "PullMessages" ->
          count = :atomics.add_get(pull_counter, 1, 1)
          send(parent, {:pull_timed_out, count})
          {:error, :timeout}

        request.body =~ "Unsubscribe" ->
          {:ok, "<s:Body><wsnt:UnsubscribeResponse/></s:Body>"}

        true ->
          {:error, {:unexpected_request, request.body}}
      end
    end)

    on_exit(fn -> restore_app_env(:onvif_events_client, old_client) end)

    device = %OnvifDevice{
      id: "pull_timeout_#{System.unique_integer([:positive])}",
      host: "camera.local",
      port: 8899,
      path: "/onvif/device_service",
      events_pull_interval_ms: 500,
      capabilities: %{
        "events" => %{
          "available" => true,
          "xaddr" => "http://camera.local/onvif/Events",
          "features" => %{"WSPullPointSupport" => "true"}
        }
      }
    }

    assert {:ok, pid} = EventSubscriber.start_link(device)
    assert_receive {:pull_timed_out, 1}, 500

    assert %{state: "running", running: true, lastError: nil, lastPullAt: last_pull_at} =
             GenServer.call(pid, :status)

    assert is_binary(last_pull_at)
    assert_receive {:pull_timed_out, 2}, 800

    GenServer.stop(pid)
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp pull_response_with_notifications(count) do
    notifications =
      if count > 0 do
        for index <- 1..count, into: "" do
          """
          <wsnt:NotificationMessage>
            <wsnt:Topic>tns1:RuleEngine/OtherEvent/#{index}</wsnt:Topic>
            <wsnt:Message>
              <tt:Message UtcTime="2026-05-01T18:00:00Z" PropertyOperation="Changed"/>
            </wsnt:Message>
          </wsnt:NotificationMessage>
          """
        end
      else
        ""
      end

    "<s:Body><tev:PullMessagesResponse>#{notifications}</tev:PullMessagesResponse></s:Body>"
  end
end
