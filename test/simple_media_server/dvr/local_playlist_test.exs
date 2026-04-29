defmodule SimpleMediaServer.DVR.LocalPlaylistTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.DVR.LocalPlaylist

  setup do
    root =
      Path.join(System.tmp_dir!(), "sms_local_playlist_#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)

    on_exit(fn -> File.rm_rf!(root) end)

    {:ok, root: root}
  end

  test "finds duration for absolute segment URI", %{root: root} do
    segment_path = Path.join([root, "2026-04-29", "10", "20260429_100004.m4s"])
    playlist_path = Path.join(root, "index.m3u8")

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, "segment")

    File.write!(playlist_path, """
    #EXTM3U
    #EXTINF:3.967,
    #{segment_path}
    """)

    assert LocalPlaylist.segment_duration(playlist_path, segment_path) == {:ok, 3.967}
  end

  test "finds duration for relative segment URI with query string", %{root: root} do
    segment_path = Path.join([root, "2026-04-29", "10", "20260429_100008.m4s"])
    playlist_path = Path.join(root, "index.m3u8")

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(segment_path, "segment")

    File.write!(playlist_path, """
    #EXTM3U
    #EXTINF:4.125,
    2026-04-29/10/20260429_100008.m4s?token=ignored
    """)

    assert LocalPlaylist.segment_duration(playlist_path, segment_path) == {:ok, 4.125}
  end

  test "returns error when segment is absent", %{root: root} do
    playlist_path = Path.join(root, "index.m3u8")
    segment_path = Path.join(root, "missing.m4s")

    File.write!(playlist_path, """
    #EXTM3U
    #EXTINF:4.000,
    other.m4s
    """)

    assert LocalPlaylist.segment_duration(playlist_path, segment_path) == :error
  end
end
