defmodule SesameDvr.Ingest.HLSFragmentCommitterTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.OnvifDevice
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

    assert MapSet.size(committed) == 0
    assert File.read!(target_path) == "initfragment"
    refute File.exists?(segment_path)

    {:ok, unix} = Timestamps.parse_segment_filename(Path.basename(segment_path))

    expected_hour_key =
      target_path |> Path.dirname() |> Path.relative_to(Path.join(volume.root, "segments/cam1"))

    assert String.ends_with?(target_path, "/#{unix * 1_000}.fmp4")
    assert expected_hour_key =~ ~r/^\d{4}\/\d{2}\/\d{2}\/\d{2}$/

    assert {:ok, hour_index} = HourIndex.load(Path.dirname(target_path))
    refute compressed_external_term?(File.read!(HourIndex.path(Path.dirname(target_path))))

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
    refute compressed_external_term?(File.read!(GlobalCatalog.path(volume)))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "committed self-initializing fMP4 is playable without external init file" do
    ffmpeg = System.find_executable("ffmpeg")
    ffprobe = System.find_executable("ffprobe")

    if ffmpeg && ffprobe do
      root = tmp_dir()
      producer_dir = Path.join(root, "producer/cam1")
      volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
      config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
      camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
      segment_relative = "2026-05-09/12/20260509_120000.m4s"
      segment_path = Path.join(producer_dir, segment_relative)
      generated_segment_template = Path.join(producer_dir, "segment_%03d.m4s")
      File.mkdir_p!(Path.dirname(segment_path))
      File.mkdir_p!(producer_dir)

      {_output, 0} =
        System.cmd(
          ffmpeg,
          [
            "-hide_banner",
            "-loglevel",
            "error",
            "-y",
            "-f",
            "lavfi",
            "-i",
            "testsrc=size=32x32:rate=5",
            "-t",
            "1",
            "-an",
            "-c:v",
            "libx264",
            "-preset",
            "ultrafast",
            "-pix_fmt",
            "yuv420p",
            "-g",
            "5",
            "-sc_threshold",
            "0",
            "-f",
            "hls",
            "-hls_time",
            "1",
            "-hls_playlist_type",
            "vod",
            "-hls_segment_type",
            "fmp4",
            "-hls_fmp4_init_filename",
            "init.mp4",
            "-hls_segment_filename",
            generated_segment_template,
            Path.join(producer_dir, "index.m3u8")
          ],
          stderr_to_stdout: true
        )

      generated_segment =
        producer_dir
        |> Path.join("segment_*.m4s")
        |> Path.wildcard()
        |> List.first()

      assert is_binary(generated_segment)
      File.rename!(generated_segment, segment_path)

      duration =
        case Regex.run(~r/#EXTINF:([^,]+),/, File.read!(Path.join(producer_dir, "index.m3u8"))) do
          [_match, value] -> value
          _other -> "1.000000"
        end

      File.write!(Path.join(producer_dir, "index.m3u8"), """
      #EXTM3U
      #EXT-X-VERSION:7
      #EXT-X-MAP:URI="init.mp4"
      #EXTINF:#{duration},
      #{segment_relative}
      """)

      assert {_, [%{status: :committed, target: target_path}]} =
               HLSFragmentCommitter.commit_once(
                 config,
                 camera,
                 producer_dir,
                 "init.mp4",
                 MapSet.new(),
                 volume: volume
               )

      assert File.regular?(target_path)

      assert {_probe_output, 0} =
               System.cmd(
                 ffprobe,
                 [
                   "-v",
                   "error",
                   "-show_entries",
                   "format=duration",
                   "-of",
                   "default=noprint_wrappers=1:nokey=1",
                   target_path
                 ],
                 stderr_to_stdout: true
               )

      on_exit(fn -> File.rm_rf(root) end)
    end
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

  test "keeps producer directories during live commits" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    segment_relative = "2026-05-09/12/20260509_120000.m4s"
    segment_path = Path.join(producer_dir, segment_relative)

    write_fragment(producer_dir, segment_relative, "fragment")
    File.write!(Path.join(producer_dir, "init.mp4"), "init")

    File.write!(Path.join(producer_dir, "index.m3u8"), """
    #EXTM3U
    #EXTINF:4.000,
    #{segment_relative}
    """)

    assert {_committed, [%{status: :committed}]} =
             HLSFragmentCommitter.commit_once(
               config,
               camera,
               producer_dir,
               "init.mp4",
               MapSet.new(),
               volume: volume
             )

    refute File.exists?(segment_path)
    assert File.dir?(Path.dirname(segment_path))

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

  test "commits second-level indexed fragments with distinct archive targets" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    volume = %Volume{id: "archive-a", root: Path.join(root, "archive-a")}
    config = %Config{dvr_root: Path.join(root, "legacy"), segment_duration: 4}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    first_relative = "2026-05-09/12/20260509_120000_00001.m4s"
    second_relative = "2026-05-09/12/20260509_120000_00002.m4s"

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

    assert {_committed, events} =
             HLSFragmentCommitter.commit_once(
               config,
               camera,
               producer_dir,
               "init.mp4",
               MapSet.new(),
               volume: volume
             )

    assert Enum.map(events, & &1.status) == [:committed, :committed]
    assert [first_event, second_event] = events
    assert first_event.target != second_event.target
    assert String.ends_with?(first_event.target, "001.fmp4")
    assert String.ends_with?(second_event.target, "002.fmp4")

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

  test "stores compact config in process state" do
    root = tmp_dir()
    producer_dir = Path.join(root, "producer/cam1")
    File.mkdir_p!(producer_dir)

    camera = %Camera{
      name: "cam1",
      source: "rtsp://example.invalid",
      ffmpeg_input_args: ["-rtsp_transport", "tcp"],
      retention_days: 7
    }

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      cameras: [camera, %Camera{name: "cam2", source: "rtsp://example.invalid/2"}],
      onvif_devices: [%OnvifDevice{id: "dev1", name: "dev1"}]
    }

    {:ok, pid} =
      HLSFragmentCommitter.start_link(config, camera, producer_dir, "init.mp4",
        scan_interval_ms: 10_000
      )

    state = :sys.get_state(pid)

    assert state.config.cameras == []
    assert state.config.onvif_devices == []
    assert state.config.dvr_root == config.dvr_root
    assert state.camera.name == camera.name
    assert state.camera.source == camera.source
    assert state.camera.ffmpeg_input_args == camera.ffmpeg_input_args
    assert state.camera.retention_days == nil

    assert :ok = HLSFragmentCommitter.stop(pid)

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sms_hls_committer_#{System.system_time(:nanosecond)}_#{System.unique_integer([:positive])}"
    )
  end

  defp write_fragment(producer_dir, relative, body) do
    path = Path.join(producer_dir, relative)
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, body)
  end

  defp compressed_external_term?(<<131, 80, _rest::binary>>), do: true
  defp compressed_external_term?(_binary), do: false
end
