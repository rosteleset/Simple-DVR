defmodule SesameDvr.Timelapse.GeneratorTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.TimelapseCameraIndex
  alias SesameDvr.Timelapse.Generator
  alias SesameDvr.Timelapse.Metrics, as: TimelapseMetrics

  setup do
    SesameDvr.Timelapse.Cache.clear()
    TimelapseMetrics.reset!()
    MP4SegmentInfo.clear_cache()
    old_export_fun = Application.fetch_env(:sesame_dvr, :timelapse_fmp4_export_fun)
    old_chunk_export_fun = Application.fetch_env(:sesame_dvr, :timelapse_chunk_export_fun)
    old_chunk_pack_mode = Application.fetch_env(:sesame_dvr, :timelapse_playlist_chunk_pack_mode)
    old_backfill = Application.fetch_env(:sesame_dvr, :timelapse_playlist_backfill)
    root = tmp_dir()

    on_exit(fn ->
      restore_app_env(:timelapse_fmp4_export_fun, old_export_fun)
      restore_app_env(:timelapse_chunk_export_fun, old_chunk_export_fun)
      restore_app_env(:timelapse_playlist_chunk_pack_mode, old_chunk_pack_mode)
      restore_app_env(:timelapse_playlist_backfill, old_backfill)
      File.rm_rf(root)
      TimelapseMetrics.reset!()
      MP4SegmentInfo.clear_cache()
    end)

    {:ok, root: root}
  end

  test "generates one fMP4 timelapse frame per configured slot", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    unix_ms = 1_777_896_062_123
    source_path = write_archive_segment(volume, camera.name, "2026/05/04/12", unix_ms)
    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn input_path,
                                                                    output_path,
                                                                    duration ->
      send(test_pid, {:timelapse_export, input_path, output_path, duration})
      File.cp!(input_path, output_path)
      :ok
    end)

    assert {:ok, timelapse_path} =
             Generator.generate(config, camera, archive_entry(volume, source_path, unix_ms))

    assert_receive {:timelapse_export, ^source_path, export_path, duration}
    assert export_path != timelapse_path
    assert_in_delta duration, 0.04, 0.001
    assert File.exists?(timelapse_path)
    assert timelapse_path =~ "/timelapse/#{camera.name}/2026/05/04/12/"
    assert Path.basename(timelapse_path) =~ ~r/^1777896060000_1777896062123_timelapse\.mp4$/

    assert {:ok, camera_index} = TimelapseCameraIndex.load(volume, camera.name)
    assert [%{kind: :raw, count: 1}] = camera_index.hours["2026/05/04/12"]

    assert {:ok, [indexed_entry]} =
             TimelapseCameraIndex.indexed_entries_for_volume(volume, camera.name, nil, nil)

    assert indexed_entry.kind == :raw
    assert indexed_entry.full_path == timelapse_path

    assert {:ok, :exists} =
             Generator.generate(config, camera, archive_entry(volume, source_path, unix_ms))

    refute_receive {:timelapse_export, _, _, _}, 50

    assert %{
             generate: %{attempted: 2, succeeded: 1, skipped: 1, errors: 0},
             rawExport: %{attempted: 1, succeeded: 1, errors: 0, maxMs: raw_max_ms}
           } = TimelapseMetrics.snapshot()

    assert raw_max_ms >= 0
  end

  test "keeps timelapse ETS caches owned by the supervised cache process", %{root: root} do
    cache_pid = start_supervised!(SesameDvr.Timelapse.Cache)
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    unix_ms = 1_777_896_062_123
    source_path = write_archive_segment(volume, camera.name, "2026/05/04/12", unix_ms)

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn input_path,
                                                                    output_path,
                                                                    _duration ->
      File.cp!(input_path, output_path)
      :ok
    end)

    assert {:ok, _timelapse_path} =
             Task.async(fn ->
               Generator.generate(config, camera, archive_entry(volume, source_path, unix_ms))
             end)
             |> Task.await()

    # Live ingest runs timelapse generation in short-lived tasks. The ETS tables
    # must be owned by a supervised process, otherwise they disappear when the
    # first task that happened to create them exits.
    for table_name <- SesameDvr.Timelapse.Cache.tables() do
      assert :ets.info(table_name, :owner) == cache_pid
    end
  end

  test "does not generate duplicate frames for one timelapse slot", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    first_unix_ms = 1_777_896_002_000
    second_unix_ms = 1_777_896_010_000
    first_source_path = write_archive_segment(volume, camera.name, "2026/05/04/12", first_unix_ms)

    second_source_path =
      write_archive_segment(volume, camera.name, "2026/05/04/12", second_unix_ms)

    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn input_path,
                                                                    output_path,
                                                                    _duration ->
      send(test_pid, {:timelapse_export, input_path})
      File.cp!(input_path, output_path)
      :ok
    end)

    assert {:ok, _timelapse_path} =
             Generator.generate(
               config,
               camera,
               archive_entry(volume, first_source_path, first_unix_ms)
             )

    clear_timelapse_slot_claim(camera.name, Generator.slot_unix_ms(first_unix_ms, 60))

    assert {:ok, :exists} =
             Generator.generate(
               config,
               camera,
               archive_entry(volume, second_source_path, second_unix_ms)
             )

    assert_receive {:timelapse_export, ^first_source_path}
    refute_receive {:timelapse_export, ^second_source_path}, 50

    timelapse_files =
      volume
      |> ArchiveStorage.timelapse_hour_path(camera.name, "2026/05/04/12")
      |> File.ls!()
      |> Enum.filter(&String.ends_with?(&1, "_timelapse.mp4"))

    assert length(timelapse_files) == 1
  end

  test "does not expose generated timelapse frames before chunk is complete", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    unix_ms = 1_777_896_062_123
    source_path = write_archive_segment(volume, camera.name, "2026/05/04/12", unix_ms)

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn input_path,
                                                                    output_path,
                                                                    _duration ->
      File.cp!(input_path, output_path)
      :ok
    end)

    assert {:ok, _path} =
             Generator.generate(config, camera, archive_entry(volume, source_path, unix_ms))

    assert {:error, :empty_timelapse} =
             Generator.playlist(config, camera, 1_777_896_000, 1_777_896_120)
  end

  test "packs closed partial timelapse runs but keeps the latest tail hidden", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    closed_paths =
      for index <- 0..1 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    tail_paths =
      for index <- 4..5 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, self(), input_paths, output_path, frame_duration})

      receive do
        :finish_async_export ->
          File.write!(output_path, valid_fmp4())
          :ok
      after
        5_000 -> {:error, :test_timeout}
      end
    end)

    assert {:error, :empty_timelapse} = Generator.playlist(config, camera)

    assert_receive {:timelapse_chunk_export, packer_pid, input_paths, chunk_path, frame_duration}
    assert input_paths == closed_paths
    assert_in_delta frame_duration, 1.0, 0.001
    assert chunk_path =~ "_2_timelapse_chunk.mp4"

    assert Enum.all?(closed_paths, &File.exists?/1)
    assert Enum.all?(tail_paths, &File.exists?/1)

    final_chunk_path = Regex.replace(~r/\.\d+\.tmp$/, chunk_path, "")

    send(packer_pid, :finish_async_export)
    assert wait_until(fn -> File.exists?(final_chunk_path) end)

    assert {:ok, playlist} = Generator.playlist(config, camera)
    assert playlist =~ "#{start_slot_ms}_#{start_slot_ms + 60_000}_2_timelapse_chunk.mp4"
    refute playlist =~ "_timelapse.mp4"
    assert Enum.all?(closed_paths, &(not File.exists?(&1)))
    assert Enum.all?(tail_paths, &File.exists?/1)
    refute_receive {:timelapse_chunk_export, _, _, _}, 50
  end

  test "packs adjacent timelapse frames into segment-sized chunks", %{root: root} do
    use_sync_timelapse_playlist_pack()

    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    raw_paths =
      for index <- 0..3 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, input_paths, output_path, frame_duration})
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    assert {:ok, playlist} = Generator.playlist(config, camera)

    assert_receive {:timelapse_chunk_export, input_paths, chunk_path, frame_duration}
    assert length(input_paths) == 4
    assert_in_delta frame_duration, 1.0, 0.001
    assert chunk_path =~ "/timelapse/#{camera.name}/_chunks/v1/2026/05/04/12/"
    assert playlist =~ "_timelapse_chunk.mp4"
    assert playlist =~ "#EXTINF:4"
    refute playlist =~ "_timelapse.mp4"
    assert Enum.all?(raw_paths, &(not File.exists?(&1)))

    index_path = Path.join(Path.dirname(chunk_path), "chunks.index")
    assert File.exists?(index_path)
    assert [index_record] = index_path |> File.read!() |> String.split("\n", trim: true)

    assert %{
             "relative" => relative,
             "frameCount" => 4,
             "duration" => 4.0,
             "encodingMode" => "h264_transcode",
             "encodingVersion" => 1,
             "encodingCodec" => "h264",
             "encodingKeyframePolicy" => "chunk_gop"
           } =
             Jason.decode!(index_record)

    assert relative =~ "_timelapse_chunk.mp4"

    assert {:ok, playlist_again} = Generator.playlist(config, camera)
    assert playlist_again =~ "_timelapse_chunk.mp4"

    catalog_path =
      volume
      |> ArchiveStorage.timelapse_camera_path(camera.name)
      |> Path.join("_chunks/v1/chunks.index")

    assert File.exists?(catalog_path)

    assert [%{"type" => "timelapse_chunk_catalog"}, %{"relative" => ^relative}] =
             catalog_path
             |> File.read!()
             |> String.split("\n", trim: true)
             |> Enum.map(&Jason.decode!/1)

    assert {:ok, camera_index} = TimelapseCameraIndex.load(volume, camera.name)
    assert [%{kind: :chunk, count: 1}] = camera_index.hours["2026/05/04/12"]

    assert {:ok, [indexed_chunk]} =
             TimelapseCameraIndex.indexed_entries_for_volume(volume, camera.name, nil, nil)

    assert indexed_chunk.kind == :chunk
    assert indexed_chunk.relative == relative

    File.rm!(index_path)
    File.rm!(catalog_path)

    assert {:ok, playlist_from_index} = Generator.playlist(config, camera)
    assert playlist_from_index =~ "_timelapse_chunk.mp4"
    refute playlist_from_index =~ "_timelapse.mp4"

    refute_receive {:timelapse_chunk_export, _, _, _}, 50

    assert %{
             chunkPack: %{
               attempted: 1,
               succeeded: 1,
               errors: 0,
               active: 0,
               maxMs: chunk_max_ms
             }
           } = TimelapseMetrics.snapshot()

    assert chunk_max_ms >= 0
  end

  test "skips indexed timelapse chunks whose files were removed", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    stale_chunk =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 60_000,
        2
      )

    live_chunk =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms + 2 * 60_000,
        start_slot_ms + 3 * 60_000,
        2
      )

    File.rm!(stale_chunk)

    assert {:ok, playlist} = Generator.playlist(config, camera)
    refute playlist =~ Path.basename(stale_chunk)
    assert playlist =~ Path.basename(live_chunk)
  end

  test "packs raw tail after prepared chunks", %{root: root} do
    use_sync_timelapse_playlist_pack()

    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    existing_chunk =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 3 * 60_000,
        4
      )

    raw_paths =
      for index <- 4..7 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, input_paths, output_path, frame_duration})
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    assert {:ok, playlist} = Generator.playlist(config, camera)

    assert_receive {:timelapse_chunk_export, input_paths, tail_chunk_path, frame_duration}
    assert length(input_paths) == 4
    assert_in_delta frame_duration, 1.0, 0.001
    assert playlist =~ Path.basename(existing_chunk)
    assert playlist =~ Path.basename(final_chunk_path(tail_chunk_path))
    assert Enum.all?(raw_paths, &(not File.exists?(&1)))
  end

  test "packs closed raw gaps before prepared chunks without exposing live tail", %{root: root} do
    use_sync_timelapse_playlist_pack()

    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    raw_gap_paths =
      for index <- 0..3 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    existing_chunk =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms + 4 * 60_000,
        start_slot_ms + 7 * 60_000,
        4
      )

    live_tail_paths =
      for index <- 8..9 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, input_paths, output_path, frame_duration})
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    assert {:ok, playlist} = Generator.playlist(config, camera)

    assert_receive {:timelapse_chunk_export, input_paths, gap_chunk_path, frame_duration}
    assert input_paths == raw_gap_paths
    assert_in_delta frame_duration, 1.0, 0.001
    assert playlist =~ Path.basename(existing_chunk)
    assert playlist =~ Path.basename(final_chunk_path(gap_chunk_path))
    refute playlist =~ "_timelapse.mp4"
    assert Enum.all?(raw_gap_paths, &(not File.exists?(&1)))
    assert Enum.all?(live_tail_paths, &File.exists?/1)
    refute_receive {:timelapse_chunk_export, _, _, _}, 50
  end

  test "packs completed timelapse chunks across volumes and hours", %{root: root} do
    {config, camera, [volume_a, volume_b]} =
      timelapse_multi_volume_config(root,
        frames_per_hour: 60,
        playback_fps: 2,
        volumes: [
          {"volume-a", Path.join(root, "volume-a")},
          {"volume-b", Path.join(root, "volume-b")}
        ]
      )

    test_pid = self()
    start_slot_ms = 1_777_899_360_000

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn _input_path,
                                                                    output_path,
                                                                    _duration ->
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, input_paths, output_path, frame_duration})
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    for index <- 0..6 do
      slot_ms = start_slot_ms + index * 60_000
      volume = Enum.at([volume_a, volume_b], rem(index, 2))
      hour_key = DateTime.from_unix!(slot_ms, :millisecond) |> Calendar.strftime("%Y/%m/%d/%H")

      write_timelapse_frame(volume, camera.name, hour_key, slot_ms, slot_ms)
    end

    last_slot_ms = start_slot_ms + 7 * 60_000
    source_path = write_archive_segment(volume_b, camera.name, "2026/05/04/13", last_slot_ms)

    assert {:ok, _timelapse_path} =
             Generator.generate(
               config,
               camera,
               %{
                 archive_entry(volume_b, source_path, last_slot_ms)
                 | hour_key: "2026/05/04/13",
                   relative: "2026/05/04/13/#{last_slot_ms}.fmp4"
               }
             )

    assert_receive {:timelapse_chunk_export, input_paths, chunk_path, frame_duration}
    assert length(input_paths) == 8
    assert_in_delta frame_duration, 0.5, 0.001
    assert chunk_path =~ "_timelapse_chunk.mp4"
  end

  test "does not fall back to raw frames when timelapse chunk export fails", %{root: root} do
    use_sync_timelapse_playlist_pack()

    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    for index <- 0..3 do
      slot_ms = start_slot_ms + index * 60_000
      write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
    end

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn _input_paths,
                                                                     _output_path,
                                                                     _frame_duration ->
      {:error, :export_failed}
    end)

    assert {:error, :empty_timelapse} = Generator.playlist(config, camera)
  end

  test "ignores obsolete overlapping timelapse chunks", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    start_slot_ms = 1_777_896_000_000

    obsolete_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 34 * 60_000,
        35
      )

    current_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 88 * 60_000,
        89
      )

    assert {:ok, playlist} = Generator.playlist(config, camera)
    refute playlist =~ Path.basename(obsolete_path)
    assert playlist =~ Path.basename(current_path)
  end

  test "packs a completed timelapse chunk during generation", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000
    test_pid = self()

    Application.put_env(:sesame_dvr, :timelapse_fmp4_export_fun, fn input_path,
                                                                    output_path,
                                                                    _duration ->
      File.cp!(input_path, output_path)
      :ok
    end)

    Application.put_env(:sesame_dvr, :timelapse_chunk_export_fun, fn input_paths,
                                                                     output_path,
                                                                     frame_duration ->
      send(test_pid, {:timelapse_chunk_export, input_paths, output_path, frame_duration})
      File.write!(output_path, valid_fmp4())
      :ok
    end)

    raw_paths =
      for index <- 0..3 do
        unix_ms = start_slot_ms + index * 60_000
        source_path = write_archive_segment(volume, camera.name, "2026/05/04/12", unix_ms)

        assert {:ok, timelapse_path} =
                 Generator.generate(config, camera, archive_entry(volume, source_path, unix_ms))

        timelapse_path
      end

    assert_receive {:timelapse_chunk_export, input_paths, chunk_path, frame_duration}
    assert length(input_paths) == 4
    assert_in_delta frame_duration, 1.0, 0.001
    assert chunk_path =~ "_timelapse_chunk.mp4"
    assert Enum.all?(raw_paths, &(not File.exists?(&1)))
    assert File.exists?(Path.join(Path.dirname(chunk_path), "chunks.index"))
  end

  test "builds full timelapse HLS playlist without a time range", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    first_slot_ms = 1_777_892_400_000
    second_slot_ms = 1_777_896_000_000

    first_path =
      write_timelapse_chunk(volume, camera.name, "2026/05/04/11", first_slot_ms, first_slot_ms, 1)

    second_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        second_slot_ms,
        second_slot_ms,
        1
      )

    assert {:ok, playlist} = Generator.playlist(config, camera)
    assert playlist =~ "#EXTM3U"
    assert playlist =~ "#EXT-X-PLAYLIST-TYPE:VOD"
    assert playlist =~ Path.basename(first_path)
    assert playlist =~ Path.basename(second_path)
    assert playlist =~ "#EXT-X-PROGRAM-DATE-TIME:2026-05-04T11:00:00.000Z"
    assert playlist =~ "#EXT-X-PROGRAM-DATE-TIME:2026-05-04T12:00:00.000Z"
  end

  test "cleans timelapse files by configured retention", %{root: root} do
    {config, camera, volume} = timelapse_config(root, retention_days: "1h")
    old_slot_ms = 1_777_892_400_000
    fresh_slot_ms = 1_777_896_000_000

    old_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/11", old_slot_ms, old_slot_ms)

    old_chunk_path =
      write_timelapse_chunk(volume, camera.name, "2026/05/04/11", old_slot_ms, old_slot_ms, 1)

    fresh_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/12", fresh_slot_ms, fresh_slot_ms)

    report = Generator.cleanup_with_report(config, fresh_slot_ms + 10_000)

    refute File.exists?(old_path)
    refute File.exists?(old_chunk_path)
    assert File.exists?(fresh_path)
    assert report.deleted_files == 2
    assert report.mode == :timelapse
  end

  test "cleans indexed timelapse files by configured retention", %{root: root} do
    {config, camera, volume} = timelapse_config(root, retention_days: "1h")
    old_slot_ms = 1_777_892_400_000
    fresh_slot_ms = 1_777_896_000_000

    old_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/11", old_slot_ms, old_slot_ms)

    old_chunk_path =
      write_timelapse_chunk(volume, camera.name, "2026/05/04/11", old_slot_ms, old_slot_ms, 1)

    fresh_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/12", fresh_slot_ms, fresh_slot_ms)

    assert {:ok, _index} = TimelapseCameraIndex.rebuild(volume, camera.name)

    assert {:ok, indexed_before} =
             TimelapseCameraIndex.indexed_entries_for_volume(volume, camera.name, nil, nil)

    assert length(indexed_before) == 3

    report = Generator.cleanup_with_report(config, fresh_slot_ms + 10_000)

    refute File.exists?(old_path)
    refute File.exists?(old_chunk_path)
    assert File.exists?(fresh_path)
    assert report.deleted_dirs == 1
    assert report.deleted_files == 1
    assert report.mode == :timelapse

    assert {:ok, [indexed_after]} =
             TimelapseCameraIndex.indexed_entries_for_volume(volume, camera.name, nil, nil)

    assert indexed_after.kind == :raw
    assert indexed_after.filename == Path.basename(fresh_path)
  end

  test "bounded async cleanup enqueues expired timelapse hour dirs", %{root: root} do
    {config, camera, volume} = timelapse_config(root, retention_days: "1h")
    old_slot_ms = 1_777_888_800_000
    older_slot_ms = 1_777_892_400_000
    fresh_slot_ms = 1_777_896_000_000

    old_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/10", old_slot_ms, old_slot_ms)

    older_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/11", older_slot_ms, older_slot_ms)

    fresh_path =
      write_timelapse_frame(volume, camera.name, "2026/05/04/12", fresh_slot_ms, fresh_slot_ms)

    if is_nil(DeleteQueue.pid()) do
      start_supervised!(
        {DeleteQueue, drain_interval_ms: 60_000, fast_drain_interval_ms: 60_000, max_workers: 1}
      )
    end

    before_stats = DeleteQueue.stats()

    report =
      Generator.cleanup_with_report(config, fresh_slot_ms + 10_000,
        delete_mode: :async,
        max_hours_per_volume: 1
      )

    after_stats = DeleteQueue.stats()

    assert report.deleted_dirs == 1
    assert report.deleted_files == 0
    assert report.mode == :timelapse
    assert after_stats.enqueuedDirs >= before_stats.enqueuedDirs + 1
    assert File.exists?(old_path)
    assert File.exists?(older_path)
    assert File.exists?(fresh_path)
  end

  test "bounded indexed async cleanup does not scan retained chunk-covered raw frames", %{
    root: root
  } do
    {config, camera, volume} = timelapse_config(root, retention_days: "1d")
    start_slot_ms = 1_777_896_000_000

    raw_paths =
      for index <- 0..3 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    chunk_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 3 * 60_000,
        4
      )

    assert {:ok, _index} = TimelapseCameraIndex.rebuild(volume, camera.name)

    if is_nil(DeleteQueue.pid()) do
      start_supervised!(
        {DeleteQueue, drain_interval_ms: 60_000, fast_drain_interval_ms: 60_000, max_workers: 1}
      )
    end

    before_stats = DeleteQueue.stats()

    report =
      Generator.cleanup_with_report(config, start_slot_ms + 10_000,
        delete_mode: :async,
        max_hours_per_volume: 1
      )

    after_stats = DeleteQueue.stats()

    assert report.deleted_dirs == 0
    assert report.deleted_files == 0
    assert after_stats.enqueuedFiles == before_stats.enqueuedFiles
    assert Enum.all?(raw_paths, &File.exists?/1)
    assert File.exists?(chunk_path)
  end

  test "cleans retained raw timelapse frames covered by a chunk", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 1)
    start_slot_ms = 1_777_896_000_000

    raw_paths =
      for index <- 0..3 do
        slot_ms = start_slot_ms + index * 60_000
        write_timelapse_frame(volume, camera.name, "2026/05/04/12", slot_ms, slot_ms)
      end

    chunk_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 3 * 60_000,
        4
      )

    report = Generator.cleanup_with_report(config, start_slot_ms + 10_000)

    assert Enum.all?(raw_paths, &(not File.exists?(&1)))
    assert File.exists?(chunk_path)
    assert report.deleted_files == 4
    assert report.mode == :timelapse
  end

  test "cleans retained obsolete overlapping timelapse chunks", %{root: root} do
    {config, camera, volume} = timelapse_config(root, frames_per_hour: 60, playback_fps: 25)
    start_slot_ms = 1_777_896_000_000

    obsolete_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 34 * 60_000,
        35
      )

    current_path =
      write_timelapse_chunk(
        volume,
        camera.name,
        "2026/05/04/12",
        start_slot_ms,
        start_slot_ms + 88 * 60_000,
        89
      )

    report = Generator.cleanup_with_report(config, start_slot_ms + 10_000)

    refute File.exists?(obsolete_path)
    assert File.exists?(current_path)
    assert report.deleted_files == 1
    assert report.mode == :timelapse
  end

  test "caps effective frames per hour by archive segment cadence", %{root: root} do
    {config, camera, _volume} = timelapse_config(root, frames_per_hour: 3_600)

    assert Generator.frames_per_hour(camera) == 3_600
    assert Generator.frames_per_hour(config, camera) == 900
  end

  defp timelapse_config(root, opts) do
    camera = %Camera{
      name: "cam-timelapse",
      source: "rtsp://example.invalid/stream",
      timelapse_enabled: true,
      timelapse_frames_per_hour: Keyword.get(opts, :frames_per_hour, 60),
      timelapse_retention_days: Keyword.get(opts, :retention_days, "1d"),
      timelapse_playback_fps: Keyword.get(opts, :playback_fps, 25)
    }

    config = %Config{
      dvr_root: root,
      segment_duration: 4,
      storage: Config.default_storage(root),
      cameras: [camera]
    }

    {config, camera, hd(Config.storage_volumes(config))}
  end

  defp timelapse_multi_volume_config(root, opts) do
    {config, camera, _volume} = timelapse_config(root, opts)

    volumes =
      opts
      |> Keyword.fetch!(:volumes)
      |> Enum.map(fn {id, volume_root} ->
        %Config.Storage.Volume{id: id, root: volume_root, role: "primary"}
      end)

    config = %{
      config
      | storage: %Config.Storage{
          mode: "multi_volume",
          volumes: volumes
        }
    }

    {config, camera, volumes}
  end

  defp archive_entry(volume, full_path, unix_ms) do
    %{
      layout: :archive_fmp4,
      relative: "2026/05/04/12/#{unix_ms}.fmp4",
      hour_key: "2026/05/04/12",
      volume_id: volume.id,
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      full_path: full_path
    }
  end

  defp write_archive_segment(volume, camera_name, hour_key, unix_ms) do
    path =
      volume |> ArchiveStorage.hour_path(camera_name, hour_key) |> Path.join("#{unix_ms}.fmp4")

    File.mkdir_p!(Path.dirname(path))
    File.write!(path, valid_fmp4())
    path
  end

  defp write_timelapse_frame(volume, camera_name, hour_key, slot_ms, source_ms) do
    path =
      volume
      |> ArchiveStorage.timelapse_hour_path(camera_name, hour_key)
      |> Path.join("#{slot_ms}_#{source_ms}_timelapse.mp4")

    File.mkdir_p!(Path.dirname(path))
    File.write!(path, valid_fmp4())
    path
  end

  defp write_timelapse_chunk(volume, camera_name, hour_key, start_ms, end_ms, count) do
    path =
      volume
      |> ArchiveStorage.timelapse_camera_path(camera_name)
      |> Path.join("_chunks/v1")
      |> Path.join(hour_key)
      |> Path.join("#{start_ms}_#{end_ms}_#{count}_timelapse_chunk.mp4")

    File.mkdir_p!(Path.dirname(path))
    File.write!(path, valid_fmp4())
    write_timelapse_chunk_index(volume, camera_name, hour_key, path, start_ms, end_ms, count)
    path
  end

  defp final_chunk_path(path) do
    String.replace(path, ~r/\.\d+\.tmp$/, "")
  end

  defp write_timelapse_chunk_index(volume, _camera_name, hour_key, path, start_ms, end_ms, count) do
    {:ok, %{init: init, media: media} = info} = MP4SegmentInfo.for_file(path)
    relative = Path.join(["_chunks", "v1", hour_key, Path.basename(path)])

    record = %{
      "version" => 1,
      "volumeId" => volume.id,
      "relative" => relative,
      "filename" => Path.basename(path),
      "startUnixMs" => start_ms,
      "lastSlotUnixMs" => end_ms,
      "endUnixMs" => end_ms + 60_000,
      "frameCount" => count,
      "duration" => count / 25,
      "frameDuration" => 1 / 25,
      "framesPerHour" => 60,
      "playbackFps" => 25,
      "segmentDuration" => 4,
      "initByterange" => byterange_to_json(init),
      "segmentByterange" => byterange_to_json(media),
      "initSignature" => Map.get(info, :init_signature),
      "encodingMode" => "h264_transcode",
      "encodingVersion" => 1,
      "encodingCodec" => "h264",
      "encodingKeyframePolicy" => "chunk_gop",
      "encodingMaxWidth" => 1280,
      "encodingBitRate" => 0,
      "encodingCrf" => 30
    }

    index_path = Path.join(Path.dirname(path), "chunks.index")

    records =
      case File.read(index_path) do
        {:ok, body} -> body |> String.split("\n", trim: true) |> Enum.map(&Jason.decode!/1)
        {:error, _reason} -> []
      end

    content = Enum.map_join(records ++ [record], "", &(Jason.encode!(&1) <> "\n"))
    File.write!(index_path, content)
  end

  defp byterange_to_json(%{offset: offset, length: length}) do
    %{"offset" => offset, "length" => length}
  end

  defp clear_timelapse_slot_claim(camera_name, slot_ms) do
    case :ets.whereis(:sesame_dvr_timelapse_slot_claims) do
      :undefined -> :ok
      table -> :ets.delete(table, {camera_name, slot_ms})
    end
  end

  defp valid_fmp4 do
    [
      box("ftyp", "isom"),
      box("moov", "metadata"),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, 123::64>>))),
      box("mdat", "media")
    ]
  end

  defp box(type, payload) do
    size = 8 + IO.iodata_length(payload)
    <<size::32, type::binary-size(4)>> <> IO.iodata_to_binary(payload)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_timelapse_generator_#{System.unique_integer([:positive])}")
  end

  defp use_sync_timelapse_playlist_pack do
    Application.put_env(:sesame_dvr, :timelapse_playlist_chunk_pack_mode, :sync)
  end

  defp wait_until(fun, attempts \\ 20)

  defp wait_until(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(25)
      wait_until(fun, attempts - 1)
    end
  end

  defp wait_until(_fun, 0), do: false

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
