defmodule SesameDvr.Storage.HourIndexTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.HourIndexHidx
  alias SesameDvr.Storage.RawFileIO

  test "builds and persists an hour index for archive fMP4 segments" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")
    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment-2")

    assert {:ok, index} =
             HourIndex.rebuild("cam1", hour_key, hour_path, segment_duration: 4)

    assert File.regular?(HourIndex.hidx_path(hour_path))
    refute File.exists?(Path.join(hour_path, ".hour_index.term"))
    assert [] = Path.wildcard(Path.join(hour_path, ".hour_summary*.term"), match_dot: true)

    assert index.camera == "cam1"
    assert index.hour_key == hour_key
    assert index.layout == :archive_fmp4
    assert index.summary.count == 2
    assert index.summary.from_unix_ms == first_ms
    assert index.summary.to_unix_ms == second_ms
    assert Enum.map(index.segments, & &1.filename) == ["#{first_ms}.fmp4", "#{second_ms}.fmp4"]

    assert Enum.map(index.folder_fingerprint.samples, & &1.filename) == [
             "#{first_ms}.fmp4",
             "#{second_ms}.fmp4"
           ]

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.segments == index.segments

    assert {:ok, loaded_summary} = HourIndex.load_summary(hour_path)
    refute Map.has_key?(loaded_summary, :segments)
    assert loaded_summary.camera == index.camera
    assert loaded_summary.hour_key == index.hour_key
    assert loaded_summary.generation == index.generation
    assert loaded_summary.folder_fingerprint.file_count == index.folder_fingerprint.file_count
    assert loaded_summary.summary == index.summary

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "hidx hour index is always enabled and ignores legacy disable knobs" do
    previous = System.get_env("SESAME_DVR_HOUR_INDEX_HIDX_ENABLED")
    System.delete_env("SESAME_DVR_HOUR_INDEX_HIDX_ENABLED")

    on_exit(fn ->
      if is_nil(previous),
        do: System.delete_env("SESAME_DVR_HOUR_INDEX_HIDX_ENABLED"),
        else: System.put_env("SESAME_DVR_HOUR_INDEX_HIDX_ENABLED", previous)
    end)

    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:10:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    assert {:ok, _index} =
             HourIndex.rebuild("cam1", hour_key, hour_path,
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false
             )

    assert File.regular?(HourIndex.hidx_path(hour_path))
    refute File.exists?(HourIndex.path(hour_path))

    legacy_hour_path = Path.join([root, "segments", "cam2" | String.split(hour_key, "/")])
    File.mkdir_p!(legacy_hour_path)
    File.write!(Path.join(legacy_hour_path, "#{unix_ms}.fmp4"), "segment")
    System.put_env("SESAME_DVR_HOUR_INDEX_HIDX_ENABLED", "0")

    assert {:ok, _legacy_index} =
             HourIndex.rebuild("cam2", hour_key, legacy_hour_path,
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false,
               hour_index_hidx_enabled: false
             )

    assert File.regular?(HourIndex.hidx_path(legacy_hour_path))
    refute File.exists?(HourIndex.path(legacy_hour_path))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "legacy term hour index is converted to hidx on first read" do
    root = tmp_dir()
    hour_key = "2026/05/09/13"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 13:10:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    legacy_index =
      HourIndex.build("cam1", hour_key, hour_path,
        segment_duration: 4,
        fingerprint_dir_stat: false,
        fingerprint_samples: false
      )

    File.write!(HourIndex.path(hour_path), :erlang.term_to_binary(legacy_index))
    assert File.regular?(HourIndex.path(hour_path))
    refute File.exists?(HourIndex.hidx_path(hour_path))

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename, second_filename]
    assert loaded.summary == legacy_index.summary
    assert File.regular?(HourIndex.hidx_path(hour_path))

    third_ms = second_ms + 4_000
    third_filename = "#{third_ms}.fmp4"
    File.write!(Path.join(hour_path, third_filename), "segment-3")

    assert {:ok, written} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: third_filename, unix_ms: third_ms, duration: 4.0},
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false
             )

    assert Enum.map(written.segments, & &1.filename) == [
             first_filename,
             second_filename,
             third_filename
           ]

    assert File.regular?(HourIndex.hidx_path(hour_path))

    assert {:ok, loaded_from_hidx} = HourIndex.load(hour_path, segment_duration: 4)

    assert Enum.map(loaded_from_hidx.segments, & &1.filename) == [
             first_filename,
             second_filename,
             third_filename
           ]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuild stores fMP4 fragment counts when mp4 metadata is requested" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    write_fmp4(Path.join(hour_path, "#{unix_ms}.fmp4"), fragments: 3)

    assert {:ok, index} =
             HourIndex.rebuild("cam1", hour_key, hour_path,
               segment_duration: 4,
               include_mp4_info: true
             )

    assert [%{fragment_count: 3}] = index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "writes a volume-scoped hour index filename when writer id is provided" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    writer_id = HourIndex.writer_id_for_volume(%{id: "archive/a", root: Path.join(root, "a")})
    index = HourIndex.build("cam1", hour_key, hour_path)

    assert :ok = HourIndex.save(hour_path, index, hour_index_writer_id: writer_id)
    assert File.regular?(HourIndex.hidx_path(hour_path, hour_index_writer_id: writer_id))
    refute File.exists?(HourIndex.path(hour_path, hour_index_writer_id: writer_id))
    refute File.exists?(HourIndex.path(hour_path))
    assert [] = Path.wildcard(Path.join(hour_path, ".hour_summary*.term"), match_dot: true)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "explicit missing hour index candidates are skipped without read errors" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    writer_id = HourIndex.writer_id_for_volume(%{id: "archive/a", root: Path.join(root, "a")})
    index = HourIndex.build("cam1", hour_key, hour_path)

    assert :ok = HourIndex.save(hour_path, index, hour_index_writer_id: writer_id)
    assert File.regular?(HourIndex.hidx_path(hour_path, hour_index_writer_id: writer_id))

    missing_default_path = HourIndex.path(hour_path)
    missing_retention_path = HourIndex.path(hour_path, hour_index_writer_id: "retention-writer")

    RawFileIO.reset_stats()

    assert {:ok, loaded} =
             HourIndex.load(hour_path,
               hour_index_paths: [
                 missing_default_path,
                 HourIndex.path(hour_path, hour_index_writer_id: writer_id),
                 missing_retention_path
               ]
             )

    assert loaded.generation == index.generation

    refute Enum.any?(RawFileIO.stats().errorBreakdown, fn row ->
             row.operation == "read" and row.pathClass == "hour_index" and row.reason == "enoent"
           end)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads summary from a framed hour index header" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    assert {:ok, index} = HourIndex.rebuild("cam1", hour_key, hour_path)

    assert {:ok, loaded_summary} = HourIndex.load_summary(hour_path)
    refute Map.has_key?(loaded_summary, :segments)
    assert loaded_summary.summary == index.summary

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "does not persist legacy event ranges in hour index summary" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")

    assert {:ok, index} = HourIndex.rebuild("cam1", hour_key, hour_path)

    legacy_index =
      put_in(index, [:summary, :event_ranges], [
        %{from_unix_ms: first_ms, to_unix_ms: first_ms + 2_000}
      ])

    assert :ok = HourIndex.save(hour_path, legacy_index)
    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert {:ok, summary} = HourIndex.load_summary(hour_path)

    refute Map.has_key?(loaded.summary, :event_ranges)
    refute Map.has_key?(summary.summary, :event_ranges)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads legacy term hour index and derives summary when needed" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    index =
      "cam1"
      |> HourIndex.build(hour_key, hour_path)
      |> Map.drop([:summary])

    File.write!(HourIndex.path(hour_path), :erlang.term_to_binary(index))

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.summary.count == 1
    assert loaded.summary.from_unix_ms == unix_ms
    assert File.regular?(HourIndex.hidx_path(hour_path))

    assert {:ok, loaded_summary} = HourIndex.load_summary(hour_path)
    refute Map.has_key?(loaded_summary, :segments)
    assert loaded_summary.summary == loaded.summary

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "read-repairs legacy hour index without generation" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

    index =
      "cam1"
      |> HourIndex.build(hour_key, hour_path)
      |> Map.drop([:generation])

    File.write!(HourIndex.path(hour_path), :erlang.term_to_binary(index))

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert is_integer(loaded.generation)
    assert loaded.summary.count == 1

    assert {:ok, loaded_again} = HourIndex.load(hour_path)
    assert loaded_again.generation == loaded.generation

    assert {:ok, loaded_summary} = HourIndex.load_summary(hour_path)

    refute Map.has_key?(loaded_summary, :segments)
    assert loaded_summary.generation == loaded.generation
    assert loaded_summary.summary == loaded.summary

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "ensure_summary rebuilds a stale summary header" do
    root = tmp_dir()
    hour_key = "2026/05/09/13"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")

    assert {:ok, first_summary} = HourIndex.ensure_summary("cam1", hour_key, hour_path)
    refute Map.has_key?(first_summary, :segments)
    assert first_summary.summary.count == 1

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment-2")

    assert {:ok, rebuilt_summary} = HourIndex.ensure_summary("cam1", hour_key, hour_path)
    refute Map.has_key?(rebuilt_summary, :segments)
    assert rebuilt_summary.summary.count == 2

    assert {:ok, full_index} = HourIndex.load(hour_path)
    assert full_index.summary.count == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "falls back to creating the hour directory when fast index save misses it" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    index = HourIndex.build("cam1", hour_key, hour_path, segment_duration: 4)

    assert :ok = HourIndex.save(hour_path, index, assume_index_dir_exists: true)
    assert File.regular?(HourIndex.hidx_path(hour_path))
    refute File.exists?(HourIndex.path(hour_path))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads and merges multiple hour index files" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    %{segments: [first_segment, second_segment]} =
      index =
      HourIndex.build("cam1", hour_key, hour_path, segment_duration: 4)

    first_index = %{index | segments: [first_segment], summary: single_summary(first_segment)}
    second_index = %{index | segments: [second_segment], summary: single_summary(second_segment)}

    assert :ok = HourIndex.save(hour_path, first_index)

    assert :ok =
             HourIndex.save(hour_path, second_index, hour_index_writer_id: "copied-volume")

    assert Enum.map(HourIndex.paths(hour_path), &Path.basename/1) == [
             ".hour_index.hidx",
             ".hour_index.copied-volume.hidx"
           ]

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename, second_filename]
    assert loaded.summary.count == 2

    File.rm!(Path.join(hour_path, second_filename))

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename]
    assert loaded.summary.count == 1

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can load only the requested writer hour index" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    %{segments: [first_segment, second_segment]} =
      index = HourIndex.build("cam1", hour_key, hour_path, segment_duration: 4)

    assert :ok =
             HourIndex.save(hour_path, %{index | segments: [first_segment]},
               hour_index_writer_id: "writer-a"
             )

    assert :ok =
             HourIndex.save(hour_path, %{index | segments: [second_segment]},
               hour_index_writer_id: "writer-b"
             )

    assert {:ok, loaded} =
             HourIndex.load(hour_path,
               hour_index_writer_id: "writer-b",
               load_writer_only: true,
               segment_duration: 4
             )

    assert Enum.map(loaded.segments, & &1.filename) == [second_filename]

    assert HourIndex.load(hour_path,
             hour_index_writer_id: "missing-writer",
             load_writer_only: true
           ) == :error

    File.rm!(Path.join(hour_path, second_filename))

    assert {:ok, loaded_without_validation} =
             HourIndex.load(hour_path,
               hour_index_writer_id: "writer-b",
               load_writer_only: true,
               validate_loaded_segments: false
             )

    assert Enum.map(loaded_without_validation.segments, & &1.filename) == [second_filename]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can load an exact set of hour index paths without wildcard merging" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    %{segments: [first_segment, second_segment]} =
      index = HourIndex.build("cam1", hour_key, hour_path, segment_duration: 4)

    assert :ok = HourIndex.save(hour_path, %{index | segments: [first_segment]})

    assert :ok =
             HourIndex.save(hour_path, %{index | segments: [second_segment]},
               hour_index_writer_id: "noise-writer"
             )

    assert {:ok, loaded} =
             HourIndex.load(hour_path,
               hour_index_paths: [HourIndex.path(hour_path)],
               validate_loaded_segments: false,
               segment_duration: 4
             )

    assert Enum.map(loaded.segments, & &1.filename) == [first_filename]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "delete_segments_from_index honors write false" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert :ok = HourIndex.save(hour_path, HourIndex.build("cam1", hour_key, hour_path))
    assert {:ok, index} = HourIndex.load(hour_path)

    assert {:ok, updated} =
             HourIndex.delete_segments_from_index(
               "cam1",
               hour_key,
               hour_path,
               index,
               [first_filename],
               write: false
             )

    assert Enum.map(updated.segments, & &1.filename) == [second_filename]
    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename, second_filename]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "drops missing segments from a single stale hour index" do
    root = tmp_dir()
    hour_key = "2026/05/09/12"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 12:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    File.write!(Path.join(hour_path, filename), "segment")

    assert :ok = HourIndex.save(hour_path, HourIndex.build("cam1", hour_key, hour_path))
    File.rm!(Path.join(hour_path, filename))

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.segments == []
    assert loaded.summary.count == 0
    assert loaded.summary.ranges == []

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "rebuilds stale index when hour folder content changes" do
    root = tmp_dir()
    hour_key = "2026/05/09/13"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    File.write!(Path.join(hour_path, "#{first_ms}.fmp4"), "segment-1")

    assert {:ok, first_index} = HourIndex.ensure("cam1", hour_key, hour_path)
    assert first_index.summary.count == 1

    File.write!(Path.join(hour_path, "#{second_ms}.fmp4"), "segment-2")

    assert {:ok, rebuilt_index} = HourIndex.ensure("cam1", hour_key, hour_path)
    assert rebuilt_index.summary.count == 2

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "quarantines invalid term before rebuilding an hour index" do
    root = tmp_dir()
    hour_key = "2026/05/09/13"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 13:00:00Z], :millisecond)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
    File.write!(HourIndex.path(hour_path), "not-a-term")

    assert {:ok, index} = HourIndex.ensure("cam1", hour_key, hour_path)
    assert index.summary.count == 1
    assert {:ok, _loaded} = HourIndex.load(hour_path)

    assert [quarantined] =
             hour_path
             |> Path.join(".hour_index.term.invalid-*")
             |> Path.wildcard(match_dot: true)

    assert File.read!(quarantined) == "not-a-term"

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "upserts exact metadata for a committed archive fMP4 segment" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    File.write!(Path.join(hour_path, filename), "segment")

    assert {:ok, index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: filename,
                 unix_ms: unix_ms,
                 duration: 4.125,
                 duration_exact: true,
                 codecs: %{video: "h264"},
                 source_timing: %{dts: 1000},
                 debug: %{writer: "test"}
               },
               segment_duration: 4
             )

    assert [
             %{
               filename: ^filename,
               duration: 4.125,
               duration_exact: true,
               codecs: %{video: "h264"},
               source_timing: %{dts: 1000},
               debug: %{writer: "test"},
               size: 7
             }
           ] = index.segments

    assert {:ok, loaded} = HourIndex.load(hour_path)

    assert [
             %{
               filename: ^filename,
               duration: 4.125,
               duration_exact: true,
               size: 7
             }
           ] = loaded.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "upserts committed fMP4 metadata size from byteranges" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"

    assert {:ok, index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: filename,
                 unix_ms: unix_ms,
                 init_byterange: %{offset: 0, length: 128},
                 segment_byterange: %{offset: 128, length: 896}
               },
               segment_duration: 4
             )

    assert [%{filename: ^filename, size: 1_024}] = index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "appends monotonic archive fMP4 segments without rebuilding the hour ordering" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    assert {:ok, first_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: first_filename, unix_ms: first_ms, duration: 4.0},
               segment_duration: 4
             )

    assert first_index.summary.count == 1

    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, second_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: second_filename, unix_ms: second_ms, duration: 4.0},
               segment_duration: 4
             )

    assert Enum.map(second_index.segments, & &1.filename) == [first_filename, second_filename]
    assert second_index.summary.count == 2
    assert second_index.summary.to_unix_ms == second_ms
    assert [%{from: from, duration: duration}] = second_index.summary.ranges
    assert from == div(first_ms, 1_000)
    assert duration == 8.0

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "writes and appends archive segments into hidx hour index" do
    previous_header_cache = Application.get_env(:sesame_dvr, :storage_hidx_header_cache_enabled)
    Application.put_env(:sesame_dvr, :storage_hidx_header_cache_enabled, true)
    HourIndexHidx.clear_header_cache()
    HourIndexHidx.reset_metrics()

    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:20:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    opts = [
      segment_duration: 4,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, first_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: first_filename,
                 unix_ms: first_ms,
                 duration: 4.0,
                 init_byterange: %{offset: 0, length: 24},
                 segment_byterange: %{offset: 24, length: 128},
                 init_signature: "init-a",
                 base_decode_time: 90_000,
                 fragment_count: 2
               },
               opts
             )

    hidx_path = HourIndex.hidx_path(hour_path)
    assert File.regular?(hidx_path)
    refute File.exists?(HourIndex.path(hour_path))
    first_size = File.stat!(hidx_path).size
    assert first_index.summary.count == 1

    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, second_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: second_filename,
                 unix_ms: second_ms,
                 duration: 4.0,
                 init_byterange: %{offset: 0, length: 24},
                 segment_byterange: %{offset: 24, length: 128},
                 init_signature: "init-a",
                 base_decode_time: 180_000,
                 fragment_count: 3
               },
               opts
             )

    assert File.stat!(hidx_path).size > first_size
    assert Enum.map(second_index.segments, & &1.filename) == [first_filename, second_filename]

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)

    assert [
             %{filename: ^first_filename, fragment_count: 2, base_decode_time: 90_000},
             %{filename: ^second_filename, fragment_count: 3, base_decode_time: 180_000}
           ] = loaded.segments

    assert loaded.summary.count == 2
    assert [%{from: from, duration: 8.0}] = loaded.summary.ranges
    assert from == div(first_ms, 1_000)

    assert {:ok, summary} = HourIndex.load_summary(hour_path, segment_duration: 4)
    refute Map.has_key?(summary, :segments)
    assert summary.summary == loaded.summary

    hidx_stats = HourIndexHidx.stats()
    assert hidx_stats.rewrite.count >= 1
    assert hidx_stats.rewrite.bytes > 0
    assert hidx_stats.appendCommit.count >= 1
    assert hidx_stats.appendCommit.bytes > 0
    assert hidx_stats.appendCommit.avgBytes < 4_096
    assert hidx_stats.headerCache.hits >= 1
    assert hidx_stats.headerCache.memoryBytes > 0
    assert hidx_stats.replay.count >= 1
    assert hidx_stats.loadSummaryHeader.count >= 1
    assert hidx_stats.rewrite.reasons.missingHidxFirstWrite.count >= 1

    assert {:ok, _replaced_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{
                 filename: first_filename,
                 unix_ms: first_ms,
                 duration: 4.0,
                 init_byterange: %{offset: 0, length: 24},
                 segment_byterange: %{offset: 24, length: 128},
                 init_signature: "init-a",
                 base_decode_time: 270_000,
                 fragment_count: 4
               },
               opts
             )

    replace_stats = HourIndexHidx.stats()
    assert replace_stats.rewrite.reasons.mergeModeReplace.count >= 1

    {:ok, hidx_file} = :file.open(hidx_path, [:read, :write, :raw, :binary])
    assert :ok = :file.pwrite(hidx_file, 8_192, <<"BAD!">>)
    assert :ok = :file.close(hidx_file)

    assert {:ok, header_summary} = HourIndex.load_summary(hour_path, segment_duration: 4)
    assert header_summary.summary == loaded.summary
    assert :error = HourIndex.load(hour_path, segment_duration: 4)

    on_exit(fn ->
      restore_app_env(:storage_hidx_header_cache_enabled, previous_header_cache)
      HourIndexHidx.clear_header_cache()
      File.rm_rf(root)
    end)
  end

  test "fast summary append patches hidx header without loading full hour index" do
    HourIndexHidx.clear_header_cache()
    HourIndexHidx.reset_metrics()

    root = tmp_dir()
    hour_key = "2026/05/09/15"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 15:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    opts = [
      segment_duration: 4,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false,
      load_writer_only: true,
      cache_loaded_index: true,
      fast_summary_append: true
    ]

    assert {:ok, first_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: first_filename, unix_ms: first_ms, duration: 4.0},
               opts
             )

    assert first_index.summary.count == 1
    hidx_path = HourIndex.hidx_path(hour_path)
    assert File.regular?(hidx_path)

    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, fast_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: second_filename, unix_ms: second_ms, duration: 4.0},
               opts
             )

    refute Map.has_key?(fast_index, :segments)
    assert fast_index.summary.count == 2
    assert fast_index.summary.from_unix_ms == first_ms
    assert fast_index.summary.to_unix_ms == second_ms
    assert [%{from: from, duration: duration}] = fast_index.summary.ranges
    assert from == div(first_ms, 1_000)
    assert duration == 8.0

    hidx_stats = HourIndexHidx.stats()
    assert hidx_stats.fastAppend.count == 1
    assert hidx_stats.fastAppend.bytes > 0

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename, second_filename]
    assert loaded.summary.count == fast_index.summary.count
    assert loaded.summary.from_unix_ms == fast_index.summary.from_unix_ms
    assert loaded.summary.to_unix_ms == fast_index.summary.to_unix_ms
    assert loaded.summary.bytes == fast_index.summary.bytes

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "writer-only hidx load prefers hidx sibling before legacy term" do
    HourIndexHidx.reset_metrics()

    root = tmp_dir()
    hour_key = "2026/05/09/15"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 15:20:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    opts = [
      hour_index_writer_id: "hdd01",
      load_writer_only: true,
      segment_duration: 4,
      cache_loaded_index: false,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, first_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: first_filename, unix_ms: first_ms, duration: 4.0},
               opts
             )

    assert first_index.summary.count == 1
    hidx_path = HourIndex.hidx_path(hour_path, opts)
    term_path = HourIndex.path(hour_path, opts)
    assert File.regular?(hidx_path)
    refute File.exists?(term_path)

    RawFileIO.reset_stats()
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, second_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: second_filename, unix_ms: second_ms, duration: 4.0},
               opts
             )

    assert Enum.map(second_index.segments, & &1.filename) == [first_filename, second_filename]

    stats = HourIndexHidx.stats()
    assert stats.appendCommit.count >= 1
    assert stats.rewrite.reasons.missingHidxFirstWrite.count >= 1

    refute Enum.any?(RawFileIO.stats().errorBreakdown, fn row ->
             row.operation == "read" and row.pathClass == "hour_index" and row.reason == "enoent"
           end)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "writer-only hidx append avoids a second existence check on the write path" do
    HourIndexHidx.clear_header_cache()
    HourIndexHidx.reset_metrics()
    RawFileIO.reset_stats()

    root = tmp_dir()
    hour_key = "2026/05/09/16"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 16:20:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    opts = [
      hour_index_writer_id: "hdd01",
      load_writer_only: true,
      segment_duration: 4,
      cache_loaded_index: true,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, first_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: first_filename, unix_ms: first_ms, duration: 4.0},
               opts
             )

    assert first_index.summary.count == 1
    assert File.regular?(HourIndex.hidx_path(hour_path, opts))

    RawFileIO.reset_stats()
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, second_index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: second_filename, unix_ms: second_ms, duration: 4.0},
               opts
             )

    assert Enum.map(second_index.segments, & &1.filename) == [first_filename, second_filename]

    operations = Map.new(RawFileIO.stats().operations, &{&1.operation, &1})

    # Writer-only load should hit the process-local writer cache before any
    # filesystem preflight. ENOENT from the actual open/pwrite remains the
    # fallback signal on cache miss or first write.
    assert Map.get(operations, "exists", %{calls: 0}).calls == 0
    assert Map.get(operations, "regular", %{calls: 0}).calls == 0
    assert HourIndexHidx.stats().appendCommit.count >= 1

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "prefers hidx over a stale legacy term sibling" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 14:30:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    File.write!(Path.join(hour_path, filename), "segment")

    assert {:ok, _index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: filename, unix_ms: unix_ms, duration: 4.0},
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false
             )

    File.write!(HourIndex.path(hour_path), "stale-term")

    assert {:ok, loaded} = HourIndex.load(hour_path, segment_duration: 4)
    assert Enum.map(loaded.segments, & &1.filename) == [filename]
    assert loaded.summary.count == 1

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "legacy tombstone shard remains read-compatible for index merge" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:35:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    ingest_opts = [
      hour_index_writer_id: "ingest-writer",
      segment_duration: 4,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, _index} =
             HourIndex.upsert_segments(
               "cam1",
               hour_key,
               hour_path,
               [
                 %{filename: first_filename, unix_ms: first_ms, duration: 4.0},
                 %{filename: second_filename, unix_ms: second_ms, duration: 4.0}
               ],
               ingest_opts
             )

    now = System.system_time(:second)

    tombstone_index = %{
      version: 1,
      camera: "cam1",
      hour_key: hour_key,
      layout: nil,
      generation: System.unique_integer([:positive, :monotonic]),
      created_at_unix: now,
      updated_at_unix: now,
      folder_fingerprint: %{file_count: 0, samples: [], size: nil, mtime: nil},
      summary: %{count: 0, bytes: 0, ranges: [], from_unix_ms: nil, to_unix_ms: nil},
      segments: [],
      deleted_filenames: [first_filename]
    }

    tombstone_opts = [
      hour_index_writer_id: "retention-shard-0",
      segment_duration: 4,
      validate_loaded_segments: false
    ]

    File.write!(
      HourIndex.path(hour_path, tombstone_opts),
      :erlang.term_to_binary(tombstone_index)
    )

    assert {:ok, tombstone_index} =
             HourIndex.load(hour_path, Keyword.put(tombstone_opts, :load_writer_only, true))

    assert tombstone_index.deleted_filenames == [first_filename]

    assert {:ok, merged} =
             HourIndex.load(hour_path,
               segment_duration: 4,
               validate_loaded_segments: false
             )

    assert Enum.map(merged.segments, & &1.filename) == [second_filename]
    assert merged.deleted_filenames == [first_filename]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "prefix trims hidx hour index by patching only the header" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:40:00Z], :millisecond)

    segments =
      0..3
      |> Enum.map(fn index ->
        unix_ms = first_ms + index * 4_000
        filename = "#{unix_ms}.fmp4"
        File.write!(Path.join(hour_path, filename), "segment-#{index}")
        %{filename: filename, unix_ms: unix_ms, duration: 4.0}
      end)

    opts = [
      segment_duration: 4,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, index} = HourIndex.upsert_segments("cam1", hour_key, hour_path, segments, opts)
    assert index.summary.count == 4
    hidx_path = HourIndex.hidx_path(hour_path)
    initial_size = File.stat!(hidx_path).size
    native_prefix_trim_count = native_hidx_prefix_trim_count()

    [first_segment, second_segment, third_segment, fourth_segment] = segments
    File.rm!(Path.join(hour_path, first_segment.filename))
    File.rm!(Path.join(hour_path, second_segment.filename))

    assert {:ok, trimmed} =
             HourIndex.delete_segments(
               "cam1",
               hour_key,
               hour_path,
               [first_segment.filename, second_segment.filename],
               opts
             )

    assert File.stat!(hidx_path).size == initial_size
    assert_native_hidx_prefix_trim_after(native_prefix_trim_count)

    assert Enum.map(trimmed.segments, & &1.filename) == [
             third_segment.filename,
             fourth_segment.filename
           ]

    fifth_ms = first_ms + 16_000
    fifth_filename = "#{fifth_ms}.fmp4"
    File.write!(Path.join(hour_path, fifth_filename), "segment-4")

    assert {:ok, appended} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: fifth_filename, unix_ms: fifth_ms, duration: 4.0},
               opts
             )

    assert Enum.map(appended.segments, & &1.filename) == [
             third_segment.filename,
             fourth_segment.filename,
             fifth_filename
           ]

    appended_size = File.stat!(hidx_path).size
    assert appended_size > initial_size

    assert {:ok, loaded_after_append} = HourIndex.load(hour_path, segment_duration: 4)

    assert Enum.map(loaded_after_append.segments, & &1.filename) == [
             third_segment.filename,
             fourth_segment.filename,
             fifth_filename
           ]

    File.rm!(Path.join(hour_path, third_segment.filename))

    assert {:ok, trimmed_again} =
             HourIndex.delete_segments(
               "cam1",
               hour_key,
               hour_path,
               [third_segment.filename],
               opts
             )

    assert Enum.map(trimmed_again.segments, & &1.filename) == [
             fourth_segment.filename,
             fifth_filename
           ]

    assert File.stat!(hidx_path).size == appended_size

    assert {:ok, loaded_after_second_trim} = HourIndex.load(hour_path, segment_duration: 4)

    assert Enum.map(loaded_after_second_trim.segments, & &1.filename) == [
             fourth_segment.filename,
             fifth_filename
           ]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can reuse cached writer index on the hot upsert path" do
    root = tmp_dir()
    camera = "cam-cache"
    hour_key = "2026/05/09/15"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 15:10:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")

    hot_opts = [
      cache_loaded_index: true,
      compression_level: 0,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      segment_duration: 4,
      validate_loaded_segments: false
    ]

    assert {:ok, _first_index} =
             HourIndex.upsert_segment(
               camera,
               hour_key,
               hour_path,
               %{
                 filename: first_filename,
                 unix_ms: first_ms,
                 duration: 4.0,
                 source_timing: %{dts: 1000}
               },
               hot_opts
             )

    File.write!(HourIndex.path(hour_path), "not-a-valid-index")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, second_index} =
             HourIndex.upsert_segment(
               camera,
               hour_key,
               hour_path,
               %{filename: second_filename, unix_ms: second_ms, duration: 4.0},
               hot_opts
             )

    assert [
             %{filename: ^first_filename, source_timing: %{dts: 1000}},
             %{filename: ^second_filename}
           ] = second_index.segments

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert Enum.map(loaded.segments, & &1.filename) == [first_filename, second_filename]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "deletes indexed segments without rescanning the whole hour" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)
    second_ms = first_ms + 4_000
    first_filename = "#{first_ms}.fmp4"
    second_filename = "#{second_ms}.fmp4"
    File.write!(Path.join(hour_path, first_filename), "segment-1")
    File.write!(Path.join(hour_path, second_filename), "segment-2")

    assert {:ok, _index} = HourIndex.rebuild("cam1", hour_key, hour_path, segment_duration: 4)

    File.rm!(Path.join(hour_path, first_filename))

    assert {:ok, index} =
             HourIndex.delete_segments("cam1", hour_key, hour_path, [first_filename],
               segment_duration: 4,
               fingerprint_samples: false
             )

    assert Enum.map(index.segments, & &1.filename) == [second_filename]
    assert index.summary.count == 1
    assert index.summary.from_unix_ms == second_ms
    assert index.summary.to_unix_ms == second_ms
    assert index.folder_fingerprint.file_count == 1
    assert index.folder_fingerprint.samples == []

    assert {:ok, loaded} = HourIndex.load(hour_path)
    assert loaded.segments == index.segments

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "trims existing summary ranges when deleting prefix segments" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)

    segments =
      [first_ms, first_ms + 4_000, first_ms + 8_000]
      |> Enum.map(fn unix_ms ->
        segment = hour_segment(unix_ms)
        File.write!(Path.join(hour_path, segment.filename), "segment")
        segment
      end)

    [first_segment, second_segment, third_segment] = segments

    index =
      hour_index("cam1", hour_key, segments, [
        %{from: div(first_ms, 1_000), duration: 10.5}
      ])

    assert {:ok, updated} =
             HourIndex.delete_segments_from_index(
               "cam1",
               hour_key,
               hour_path,
               index,
               [first_segment.filename],
               segment_duration: 4,
               fingerprint_samples: false
             )

    assert Enum.map(updated.segments, & &1.filename) == [
             second_segment.filename,
             third_segment.filename
           ]

    assert updated.summary.count == 2
    assert updated.summary.from_unix_ms == second_segment.unix_ms
    assert updated.summary.to_unix_ms == third_segment.unix_ms
    assert updated.summary.ranges == [%{from: div(second_segment.unix_ms, 1_000), duration: 6.5}]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "prefix range trim preserves existing archive gaps" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)

    segments =
      [first_ms, first_ms + 4_000, first_ms + 20_000, first_ms + 24_000]
      |> Enum.map(fn unix_ms ->
        segment = hour_segment(unix_ms)
        File.write!(Path.join(hour_path, segment.filename), "segment")
        segment
      end)

    [first_segment, second_segment, third_segment, fourth_segment] = segments

    index =
      hour_index("cam1", hour_key, segments, [
        %{from: div(first_ms, 1_000), duration: 8.0},
        %{from: div(third_segment.unix_ms, 1_000), duration: 8.0}
      ])

    assert {:ok, updated} =
             HourIndex.delete_segments_from_index(
               "cam1",
               hour_key,
               hour_path,
               index,
               [first_segment.filename, second_segment.filename],
               segment_duration: 4,
               fingerprint_samples: false
             )

    assert Enum.map(updated.segments, & &1.filename) == [
             third_segment.filename,
             fourth_segment.filename
           ]

    assert updated.summary.ranges == [
             %{from: div(third_segment.unix_ms, 1_000), duration: 8.0}
           ]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "retention prefix delete can return summary without carrying segment list" do
    root = tmp_dir()
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:00:00Z], :millisecond)

    segments =
      [first_ms, first_ms + 4_000, first_ms + 20_000, first_ms + 24_000]
      |> Enum.map(fn unix_ms ->
        segment = hour_segment(unix_ms)
        File.write!(Path.join(hour_path, segment.filename), "segment")
        segment
      end)

    [first_segment, second_segment, third_segment, fourth_segment] = segments

    index =
      hour_index("cam1", hour_key, segments, [
        %{from: div(first_ms, 1_000), duration: 8.0},
        %{from: div(third_segment.unix_ms, 1_000), duration: 8.0}
      ])

    assert {:ok, updated} =
             HourIndex.delete_segments_from_index(
               "cam1",
               hour_key,
               hour_path,
               index,
               [first_segment.filename, second_segment.filename],
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false,
               retention_prefix_summary_only: true,
               write: false
             )

    refute Map.has_key?(updated, :segments)
    assert updated.summary.count == 2
    assert updated.summary.from_unix_ms == third_segment.unix_ms
    assert updated.summary.to_unix_ms == fourth_segment.unix_ms
    assert updated.summary.bytes == 14

    assert updated.summary.ranges == [
             %{from: div(third_segment.unix_ms, 1_000), duration: 8.0}
           ]

    assert updated.folder_fingerprint.file_count == 2
    assert updated.folder_fingerprint.samples == []

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "retention delete does not fill full HourIndex cache unless explicitly requested" do
    HourIndexCache.clear()

    root = tmp_dir()
    camera = "cam-cache-delete"
    hour_key = "2026/05/09/14"
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    first_ms = DateTime.to_unix(~U[2026-05-09 14:10:00Z], :millisecond)

    segments =
      0..1
      |> Enum.map(fn index ->
        unix_ms = first_ms + index * 4_000
        filename = "#{unix_ms}.fmp4"
        File.write!(Path.join(hour_path, filename), "segment-#{index}")
        %{filename: filename, unix_ms: unix_ms, duration: 4.0, layout: :archive_fmp4, size: 9}
      end)

    opts = [
      hour_index_writer_id: "hdd01",
      load_writer_only: true,
      segment_duration: 4,
      cache_loaded_index: false,
      fingerprint_dir_stat: false,
      fingerprint_samples: false,
      validate_loaded_segments: false
    ]

    assert {:ok, index} = HourIndex.upsert_segments(camera, hour_key, hour_path, segments, opts)
    HourIndexCache.clear()
    [first_segment | _rest] = segments

    assert {:ok, updated} =
             HourIndex.delete_segments_from_index(
               camera,
               hour_key,
               hour_path,
               index,
               [first_segment.filename],
               Keyword.put(opts, :hour_index_cache_volume_id, "hdd01")
             )

    parent = self()

    loader = fn ->
      send(parent, :full_cache_loader_called)
      {:ok, %{generation: updated.generation, loaded_from: :loader}}
    end

    assert {:ok, %{loaded_from: :loader}} =
             HourIndexCache.get_or_load("hdd01", hour_path, updated.generation, loader)

    assert_receive :full_cache_loader_called

    on_exit(fn ->
      HourIndexCache.clear()
      File.rm_rf(root)
    end)
  end

  test "can skip fingerprint samples on hot upsert path" do
    root = tmp_dir()
    hour_key = "2026/05/09/15"
    hour_path = Path.join([root, "segments", "cam1" | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)

    unix_ms = DateTime.to_unix(~U[2026-05-09 15:00:00Z], :millisecond)
    filename = "#{unix_ms}.fmp4"
    File.write!(Path.join(hour_path, filename), "segment")

    assert {:ok, index} =
             HourIndex.upsert_segment(
               "cam1",
               hour_key,
               hour_path,
               %{filename: filename, unix_ms: unix_ms, duration: 4.0},
               segment_duration: 4,
               fingerprint_dir_stat: false,
               fingerprint_samples: false
             )

    assert index.folder_fingerprint.file_count == 1
    assert index.folder_fingerprint.mtime == nil
    assert index.folder_fingerprint.size == nil
    assert index.folder_fingerprint.samples == []
    assert index.summary.count == 1
    assert index.summary.from_unix_ms == unix_ms
    assert index.summary.to_unix_ms == unix_ms

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_hour_index_#{System.unique_integer([:positive])}")
  end

  defp single_summary(%{unix_ms: unix_ms}) do
    %{count: 1, from_unix_ms: unix_ms, to_unix_ms: unix_ms, ranges: []}
  end

  defp hour_segment(unix_ms) do
    %{
      filename: "#{unix_ms}.fmp4",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      duration: 4.0,
      layout: :archive_fmp4,
      size: 7
    }
  end

  defp hour_index(camera, hour_key, segments, ranges) do
    now = System.system_time(:second)

    %{
      version: 1,
      camera: camera,
      hour_key: hour_key,
      layout: :archive_fmp4,
      generation: System.unique_integer([:positive]),
      created_at_unix: now,
      updated_at_unix: now,
      folder_fingerprint: %{mtime: nil, size: nil, file_count: length(segments), samples: []},
      summary: %{
        count: length(segments),
        from_unix_ms: List.first(segments).unix_ms,
        to_unix_ms: List.last(segments).unix_ms,
        ranges: ranges
      },
      segments: segments
    }
  end

  defp assert_native_hidx_prefix_trim_after(nil), do: :ok

  defp assert_native_hidx_prefix_trim_after(count) when is_integer(count) do
    assert wait_until(fn ->
             case native_hidx_prefix_trim_count() do
               value when is_integer(value) -> value > count
               _other -> false
             end
           end)
  end

  defp native_hidx_prefix_trim_count do
    HourIndexHidx.stats()
    |> Map.get(:native)
    |> map_get(:prefixTrim)
    |> map_get(:count)
    |> case do
      value when is_integer(value) -> value
      _other -> nil
    end
  end

  defp map_get(map, key) when is_map(map) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp map_get(_other, _key), do: nil

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp wait_until(fun, attempts \\ 100)

  defp wait_until(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(20)
      wait_until(fun, attempts - 1)
    end
  end

  defp wait_until(_fun, 0), do: false

  defp write_fmp4(path, opts) do
    fragments = Keyword.get(opts, :fragments, 1)
    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    styp = box("styp", "msdh")

    moofs =
      Enum.map(0..(fragments - 1), fn index ->
        box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, index::64>>)))
      end)

    mdat = box("mdat", "media")
    File.write!(path, [ftyp, moov, styp, moofs, mdat])
  end

  defp box(type, payload) do
    payload = IO.iodata_to_binary(payload)
    <<byte_size(payload) + 8::32, type::binary-size(4), payload::binary>>
  end
end
