defmodule SesameDvr.Failover.PeerUrlTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Failover.PeerUrl

  test "parses failover peer urls and builds endpoint urls" do
    assert {:ok, peer} =
             PeerUrl.parse(
               "https://backup.example.invalid:8443/api/failover/streams/cam1-backup?token=secret"
             )

    assert peer.base_url == "https://backup.example.invalid:8443"
    assert peer.stream_name == "cam1-backup"
    assert peer.token == "secret"

    assert PeerUrl.health_url(peer) ==
             "https://backup.example.invalid:8443/api/failover/streams/cam1-backup/health?token=secret"

    assert PeerUrl.recording_status_url(peer) ==
             "https://backup.example.invalid:8443/cam1-backup/recording_status.json?token=secret"
  end

  test "masks sensitive query parameters" do
    masked =
      PeerUrl.mask(
        "https://backup.example.invalid/api/failover/streams/cam1?token=secret&foo=bar"
      )

    assert %{"token" => "***", "foo" => "bar"} = URI.parse(masked).query |> URI.decode_query()
  end

  test "rejects non failover api urls" do
    assert {:error, :invalid_failover_peer_url} =
             PeerUrl.parse("https://backup.example.invalid/cam1/index.m3u8")
  end
end
