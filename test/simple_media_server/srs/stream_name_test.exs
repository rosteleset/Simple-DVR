defmodule SimpleMediaServer.SRS.StreamNameTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.SRS.StreamName

  test "builds safe stream names from camera names" do
    assert StreamName.safe("vi.pribrejny-cam4") == "vi-pribrejny-cam4"
    assert StreamName.safe("zn.veteran3") == "zn-veteran3"
    assert StreamName.safe("vas/stavskogo 63") == "vas-stavskogo-63"
  end

  test "normalizes unsafe RTMP stream path segment" do
    assert StreamName.normalize_rtmp_push_url(
             "rtmp://127.0.0.1/live/vi.pribrejny-cam4",
             "vi.pribrejny-cam4"
           ) == "rtmp://127.0.0.1/live/vi-pribrejny-cam4"
  end

  test "keeps explicit safe RTMP stream path segment" do
    assert StreamName.normalize_rtmp_push_url(
             "rtmp://127.0.0.1/live/custom-safe-stream",
             "vi.pribrejny-cam4"
           ) == "rtmp://127.0.0.1/live/custom-safe-stream"
  end
end
