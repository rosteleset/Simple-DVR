defmodule SesameDvr.Ingest.HLSFragmentCommitterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Ingest.HLSFragmentCommitter
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex

  test "commits HLS fMP4 fragment as self-initializing archive segment" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    segment_relative = "2026-05-09/12/20260509_120000.m4s"
    segment_path = Path.join(producer_dir, segment_relative)

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(Path.join(producer_dir, "init.mp4"), "init")
    File.write!(segment_path, "fragment")

    File.write!(Path.join(producer_dir, "index.m3u8"), """
    #EXTM3U
    #EXT-X-VERSION:7
    #EXT-X-MAP:URI="init.mp4"
    #EXTINF:3.750,
    #{segment_relative}
    """)

    assert {committed, [%{status: :committed, target: target_path, volume_id: "archive-a"}]} =
             HLSFragmentCommitter.commit_once(
               config,
               camera,
               producer_dir,
               "init.mp4",
               MapSet.new(),
               codecs: %{video: "h264", audio: "aac"},
               volume: volume
             )

    assert MapSet.member?(committed, segment_path)
    assert File.read!(target_path) == "initfragment"
    refute File.exists?(segment_path)

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(segment_path))

    expected_hour_key =
      target_path |> Path.dirname() |> Path.relative_to(Path.join(volume.root, "segments/cam1"))

    assert String.ends_with?(target_path, "/#{unix * 1_000}.fmp4")
    assert expected_hour_key =~ ~r/^\d{4}\/\d{2}\/\d{2}\/\d{2}$/

    assert {:ok, hour_index} = HourIndex.load(Path.dirname(target_path))

    assert [
             %{
               filename: filename,
               duration: 3.75,
               duration_exact: true,
               codecs: %{video: "h264", audio: "aac"},
               layout: :archive_fmp4,
               size: 12
             }
           ] = hour_index.segments

    assert filename == "#{unix * 1_000}.fmp4"

    assert {:ok, catalog} = GlobalCatalog.load(volume)
    assert [%{summary: %{count: 1}}] = catalog.cameras["cam1"][expected_hour_key]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "keeps source uncommitted when no writable volume is available" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    segment_relative = "2026-05-09/12/20260509_120000.m4s"
    segment_path = Path.join(producer_dir, segment_relative)

    File.mkdir_p!(Path.dirname(segment_path))
    File.write!(Path.join(producer_dir, "init.mp4"), "init")
    File.write!(segment_path, "fragment")

    File.write!(Path.join(producer_dir, "index.m3u8"), """
    #EXTM3U
    #EXTINF:4.000,
    #{segment_relative}
    """)

    assert {committed, [%{status: :error, source: ^segment_path}]} =
             HLSFragmentCommitter.commit_once(
               config,
               camera,
               producer_dir,
               "init.mp4",
               MapSet.new(),
               volume_selector: fn _config, _camera -> {:error, :no_writable_volume} end
             )

    assert MapSet.size(committed) == 0
    assert File.exists?(segment_path)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can distribute committed fragments across selected volumes" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume_a = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    volume_b = %Volume{id: "archive-b", root: Path.join(root, "archive-b")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    first_relative = "2026-05-09/12/20260509_120000.m4s"
    second_relative = "2026-05-09/12/20260509_120004.m4s"

    write_fragment(producer_dir, first_relative, "one")
    write_fragment(producer_dir, second_relative, "two")
    File.write!(Path.join(producer_dir, "init.mp4"), "init")

    File.write!(Path.join(producer_dir, "index.m3u8"), """
    #EXTM3U
    #EXTINF:4.000,
    #{first_relative}
    #EXTINF:4.000,
    #{second_relative}
    """)

    {:ok, selector} = Agent.start_link(fn -> [volume_a, volume_b] end)

    selector_fun = fn _config, _camera ->
      Agent.get_and_update(selector, fn
        [volume | rest] -> {volume, rest}
        [] -> {nil, []}
      end)
    end

    assert {_committed, events} =
             HLSFragmentCommitter.commit_once(
               config,
               camera,
               producer_dir,
               "init.mp4",
               MapSet.new(),
               volume_selector: selector_fun
             )

    assert Enum.map(events, & &1.volume_id) == ["archive-a", "archive-b"]
    assert Enum.all?(events, &(&1.status == :committed))
    assert File.exists?(List.first(events).target)
    assert File.exists?(List.last(events).target)
    refute File.exists?(Path.join(producer_dir, first_relative))
    refute File.exists?(Path.join(producer_dir, second_relative))

    assert {:ok, catalog_a} = GlobalCatalog.load(volume_a)
    assert {:ok, catalog_b} = GlobalCatalog.load(volume_b)
    assert catalog_a.cameras["cam1"] != %{}
    assert catalog_b.cameras["cam1"] != %{}

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "removes completed producer staging files on stop" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    segment_relative = "2026-05-09/12/20260509_120000.m4s"

    write_fragment(producer_dir, segment_relative, "fragment")
    File.write!(Path.join(producer_dir, "init.mp4"), "init")

    File.write!(Path.join(producer_dir, "index.m3u8"), """
    #EXTM3U
    #EXTINF:4.000,
    #{segment_relative}
    """)

    {:ok, pid} =
      HLSFragmentCommitter.start_link(config, camera, producer_dir, "init.mp4",
        volume: volume,
        scan_interval_ms: 10_000
      )

    assert :ok = HLSFragmentCommitter.stop(pid)

    refute File.exists?(Path.join(producer_dir, "index.m3u8"))
    refute File.exists?(Path.join(producer_dir, "init.mp4"))
    refute File.exists?(producer_dir)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_hls_committer_#{System.unique_integer([:positive])}")
  end

  defp write_fragment(producer_dir, relative, body) do
    path = Path.join(producer_dir, relative)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, body)
  end
end
