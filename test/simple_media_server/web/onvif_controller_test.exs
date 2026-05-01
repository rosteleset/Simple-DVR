defmodule SimpleMediaServer.Web.OnvifControllerTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Config.Writer
  alias SimpleMediaServer.Onvif.EventStore
  alias SimpleMediaServer.Web.Router

  setup do
    unique = System.unique_integer([:positive])
    config_path = Path.join(System.tmp_dir!(), "sms_onvif_api_config_#{unique}.json")
    old_config_path = System.get_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH")
    old_probe_fun = Application.get_env(:simple_media_server, :onvif_probe_fun)

    old_capabilities_probe_fun =
      Application.get_env(:simple_media_server, :onvif_capabilities_probe_fun)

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
    System.put_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", config_path)
    :sys.replace_state(Store, fn _old_state -> config end)

    Application.put_env(:simple_media_server, :onvif_probe_fun, fn
      %OnvifDevice{host: "scan-ok.local", port: 80} ->
        {:ok, %{manufacturer: "Scan", model: "OK"}}

      %OnvifDevice{host: "scan-ok.local"} ->
        {:error, :closed}

      %OnvifDevice{host: "scan-bad.local"} ->
        {:error, :unauthorized}

      %OnvifDevice{} ->
        {:ok, %{manufacturer: "Manual", model: "Device"}}
    end)

    Application.put_env(:simple_media_server, :onvif_capabilities_probe_fun, fn
      %OnvifDevice{host: "10.0.0.1"} ->
        {:ok, %{"media" => %{"available" => true, "xaddr" => "http://10.0.0.1/media"}}}

      %OnvifDevice{} ->
        {:error, :capabilities_timeout}
    end)

    on_exit(fn ->
      restore_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", old_config_path)
      restore_app_env(:onvif_probe_fun, old_probe_fun)
      restore_app_env(:onvif_capabilities_probe_fun, old_capabilities_probe_fun)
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
                 eventTime: "2026-05-01T18:00:00Z",
                 motion: true,
                 data: %{IsMotion: true}
               },
               7
             )

    conn = conn(:get, "/api/onvif/devices/dev1/events?limit=10") |> Router.call([])

    assert conn.status == 200

    assert %{
             "deviceId" => "dev1",
             "total" => 1,
             "events" => [%{"topic" => "tns1:RuleEngine/CellMotionDetector/Motion"}],
             "status" => %{"state" => "stopped", "running" => false}
           } = Jason.decode!(conn.resp_body)

    status_conn = conn(:get, "/api/onvif/devices/dev1/events/status") |> Router.call([])
    assert status_conn.status == 200

    assert %{
             "supported" => true,
             "eventsXaddr" => "http://10.0.0.1:8899/onvif/Events",
             "pullIntervalMs" => 2_000
           } =
             Jason.decode!(status_conn.resp_body)

    clear_conn = conn(:delete, "/api/onvif/devices/dev1/events") |> Router.call([])
    assert clear_conn.status == 200

    assert %{
             "deviceId" => "dev1",
             "deleted" => true,
             "total" => 0,
             "events" => [],
             "status" => %{"state" => "stopped", "running" => false}
           } = Jason.decode!(clear_conn.resp_body)

    empty_conn = conn(:get, "/api/onvif/devices/dev1/events?limit=10") |> Router.call([])
    assert %{"total" => 0, "events" => []} = Jason.decode!(empty_conn.resp_body)
  end

  defp put_json_content_type(conn) do
    put_req_header(conn, "content-type", "application/json")
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, nil), do: Application.delete_env(:simple_media_server, key)
  defp restore_app_env(key, value), do: Application.put_env(:simple_media_server, key, value)
end
