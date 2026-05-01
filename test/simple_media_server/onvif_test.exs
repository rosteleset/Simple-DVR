defmodule SimpleMediaServer.OnvifTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Config.Writer
  alias SimpleMediaServer.EventLogStore
  alias SimpleMediaServer.Onvif

  setup do
    unique = System.unique_integer([:positive])
    config_path = Path.join(System.tmp_dir!(), "sms_onvif_config_#{unique}.json")
    old_config_path = System.get_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH")

    System.put_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", config_path)

    on_exit(fn ->
      restore_env("SIMPLE_MEDIA_SERVER_CONFIG_PATH", old_config_path)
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
    assert result.failed == 1
    assert [%{"host" => "ok.local", "manufacturer" => "Acme", "model" => "Cam"}] = result.added

    assert [^existing, added] = Store.onvif_devices()
    assert added.host == "ok.local"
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

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
