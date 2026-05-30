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

    playlist_url = PeerUrl.dvr_playlist_url(peer, 1_709_100_000, 1_709_100_300)
    playlist_uri = URI.parse(playlist_url)
    playlist_query = URI.decode_query(playlist_uri.query)
    expected_start = DateTime.from_unix!(1_709_100_000) |> DateTime.to_iso8601()
    expected_end = DateTime.from_unix!(1_709_100_300) |> DateTime.to_iso8601()

    assert playlist_uri.path == "/cam1-backup/dvr.m3u8"
    assert playlist_query["token"] == "secret"
    assert playlist_query["start"] == expected_start
    assert playlist_query["end"] == expected_end

    assert PeerUrl.segments_url(peer, 1_709_100_000, 1_709_100_300) ==
             "https://backup.example.invalid:8443/api/failover/streams/cam1-backup/segments?from=1709100000&to=1709100300&token=secret"

    assert PeerUrl.repair_ack_url(peer) ==
             "https://backup.example.invalid:8443/api/failover/streams/cam1-backup/repair-ack?token=secret"

    assert PeerUrl.media_url(peer, "/dvr/cam1-backup/2024/02/28/10/1709100000000.mp4") ==
             "https://backup.example.invalid:8443/dvr/cam1-backup/2024/02/28/10/1709100000000.mp4?token=secret"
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
