defmodule SesameDvr.Web.LiveControllerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Web.LiveController

  test "caps live window for live-only static image streams" do
    config = %Config{live_window: 10}

    camera = %Camera{
      name: "stub",
      source: "/var/dvr/static-sources/stub.jpg",
      archive_enabled: false
    }

    assert LiveController.effective_live_window(config, camera) == 6
  end

  test "keeps configured live window for archived static image streams" do
    config = %Config{live_window: 6}
    camera = %Camera{name: "stub", source: "/var/dvr/static-sources/stub.jpg"}

    assert LiveController.effective_live_window(config, camera) == 6
  end

  test "keeps configured live window for live-only non-image streams" do
    config = %Config{live_window: 6}

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    assert LiveController.effective_live_window(config, camera) == 6
  end
end
