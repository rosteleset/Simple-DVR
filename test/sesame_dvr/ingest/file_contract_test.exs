defmodule SesameDvr.Ingest.FileContractTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeIndex
  alias SesameDvr.Storage.VolumeIndexMaterializer

  test "keeps producer output in archive" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert FileContract.producer_root(config, camera) == "/var/dvr/segments"
    assert FileContract.producer_camera_path(config, camera) == "/var/dvr/segments/cam1"
  end

  test "keeps producer output on the configured storage write volume" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}

    assert FileContract.producer_root(config, camera) == Path.join(volume.root, "segments")

    assert FileContract.producer_camera_path(config, camera) ==
             Path.join(volume.root, "segments/cam1")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "builds durable archive fmp4 segment path" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert FileContract.archive_segment_path(config, camera, unix_ms) ==
             {:ok, "/var/dvr/segments/cam1/2024/06/15/14/1718461800000.fmp4"}
  end

  test "builds a durable archive fmp4 write target on the selected volume" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    assert target.volume_id == "archive-a"
    assert target.relative == "2024/06/15/14/1718461800000.fmp4"
    assert target.hour_key == "2024/06/15/14"

    assert target.segment_path ==
             Path.join(volume.root, "segments/cam1/2024/06/15/14/1718461800000.fmp4")

    assert target.tmp_path ==
             Path.join(volume.root, "segments/cam1/2024/06/15/14/.1718461800000.fmp4.writer.tmp")

    assert target.preview_dir == Path.join(volume.root, "segments/cam1/2024/06/15/14/.previews")

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "returns no writable volume when selector rejects the write target" do
    config = %Config{dvr_root: "/var/dvr"}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert FileContract.archive_segment_target(config, camera, unix_ms,
             volume_selector: fn _config, _camera -> {:error, :no_writable_volume} end
           ) == {:error, :no_writable_volume}
  end

  test "commits archive fmp4 segment atomically and updates indexes" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    assert {:ok, ^target} =
             FileContract.write_archive_segment(target, "segment",
               segment_duration: 4,
               segment_metadata: %{
                 duration: 4.125,
                 duration_exact: true,
                 codecs: %{video: "h264"}
               }
             )

    assert File.read!(target.segment_path) == "segment"
    refute File.exists?(target.tmp_path)

    assert {:ok, hour_index} = HourIndex.load(target.hour_path)

    assert [
             %{
               filename: "1718461800000.fmp4",
               size: 7,
               layout: :archive_fmp4,
               duration: 4.125,
               duration_exact: true
             }
           ] =
             hour_index.segments

    flush_materializers()

    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")

    assert [%{hour_path: "segments/cam1/2024/06/15/14", summary: %{count: 1}}] =
             camera_index.hours["2024/06/15/14"]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras["cam1"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "commit does not overwrite an existing archive segment" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    File.mkdir_p!(Path.dirname(target.tmp_path))
    File.write!(target.segment_path, "old")
    File.write!(target.tmp_path, "new")

    assert FileContract.commit_archive_segment(target, register_index: false) ==
             {:error, :target_exists}

    assert File.read!(target.segment_path) == "old"
    assert File.read!(target.tmp_path) == "new"

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "persists self-initializing fmp4 byte ranges in the hour index" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    fmp4 = self_initializing_fmp4(123)
    File.mkdir_p!(Path.dirname(target.tmp_path))
    File.write!(target.tmp_path, fmp4)

    assert {:ok, ^target} =
             FileContract.commit_archive_segment(target,
               segment_duration: 4,
               segment_metadata: %{duration: 4.125, duration_exact: true}
             )

    ftyp = box("ftyp", "isom")
    moov = box("moov", "metadata")
    init_length = IO.iodata_length(ftyp) + IO.iodata_length(moov)
    media_length = IO.iodata_length(fmp4) - init_length

    assert {:ok, hour_index} = HourIndex.load(target.hour_path)

    assert [
             %{
               init_byterange: %{offset: 0, length: ^init_length},
               segment_byterange: %{offset: ^init_length, length: ^media_length},
               base_decode_time: 123,
               duration_exact: true
             } = segment
           ] = hour_index.segments

    assert is_binary(segment.init_signature)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "writes hls passthrough segments directly to their final path" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}

    camera = %Camera{
      name: "cam1",
      source_type: "hls_passthrough",
      source: "https://example.invalid/live.m3u8"
    }

    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.hls_passthrough_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    assert target.relative == "2024/06/15/14/1718461800000.ts"
    assert target.layout == :hls_passthrough

    assert {:ok, ^target} =
             FileContract.write_archive_segment_direct(target, "ts-segment",
               register_index: false
             )

    assert File.read!(target.segment_path) == "ts-segment"
    refute File.exists?(target.tmp_path)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "routes live-only hls passthrough segments to memory live buffer when enabled" do
    root = tmp_dir()
    tmpfs_root = Path.join(root, "live-buffer")
    previous_mode = Application.fetch_env(:sesame_dvr, :live_buffer_mode)
    previous_root = Application.fetch_env(:sesame_dvr, :live_buffer_tmpfs_root)

    on_exit(fn ->
      restore_app_env(:live_buffer_mode, previous_mode)
      restore_app_env(:live_buffer_tmpfs_root, previous_root)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :live_buffer_mode, "memory")
    Application.put_env(:sesame_dvr, :live_buffer_tmpfs_root, tmpfs_root)

    config = %Config{dvr_root: Path.join(root, "legacy")}

    camera = %Camera{
      name: "cam1",
      source_type: "hls_passthrough",
      source: "https://example.invalid/live.m3u8",
      archive_enabled: false
    }

    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.hls_passthrough_segment_target(config, camera, unix_ms,
               tmp_suffix: "writer"
             )

    assert target.volume_id == LiveBuffer.memory_volume_id()
    assert target.volume.root == tmpfs_root

    assert target.segment_path ==
             Path.join(tmpfs_root, "segments/cam1/2024/06/15/14/1718461800000.ts")
  end

  test "routes live-only hls passthrough segments to disk live buffer when configured" do
    root = tmp_dir()
    previous_mode = Application.fetch_env(:sesame_dvr, :live_buffer_mode)

    on_exit(fn ->
      restore_app_env(:live_buffer_mode, previous_mode)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :live_buffer_mode, "disk")

    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      storage: %Storage{
        mode: "single_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    camera = %Camera{
      name: "cam1",
      source_type: "hls_passthrough",
      source: "https://example.invalid/live.m3u8",
      archive_enabled: false
    }

    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.hls_passthrough_segment_target(config, camera, unix_ms,
               tmp_suffix: "writer"
             )

    assert target.volume_id == LiveBuffer.disk_volume_id(volume)
    assert target.volume.root == Path.join(volume.root, "live-buffer")

    assert target.segment_path ==
             Path.join(volume.root, "live-buffer/segments/cam1/2024/06/15/14/1718461800000.ts")
  end

  test "cleans disk live buffer roots without touching archive segments" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    live_buffer_file = Path.join(volume.root, "live-buffer/segments/cam1/old.ts")
    archive_file = Path.join(volume.root, "segments/cam1/current.ts")

    File.mkdir_p!(Path.dirname(live_buffer_file))
    File.mkdir_p!(Path.dirname(archive_file))
    File.write!(live_buffer_file, "stale")
    File.write!(archive_file, "archive")

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      storage: %Storage{mode: "multi_volume", volumes: [volume]}
    }

    assert :ok = LiveBuffer.cleanup_disk_dirs(config)
    refute File.exists?(Path.join(volume.root, "live-buffer"))
    assert File.read!(archive_file) == "archive"

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can defer archive index writes and register committed segments in a batch" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    first_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)
    second_ms = first_ms + 4_000

    assert {:ok, first_target} =
             FileContract.archive_segment_target(config, camera, first_ms,
               volume: volume,
               tmp_suffix: "first"
             )

    assert {:ok, second_target} =
             FileContract.archive_segment_target(config, camera, second_ms,
               volume: volume,
               tmp_suffix: "second"
             )

    assert {:ok, ^first_target} =
             FileContract.write_archive_segment(first_target, "segment-1",
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true}
             )

    assert {:ok, ^second_target} =
             FileContract.write_archive_segment(second_target, "segment-2",
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true}
             )

    refute File.exists?(HourIndex.path(first_target.hour_path))
    refute File.exists?(VolumeIndex.path(volume))

    assert :ok =
             FileContract.register_archive_segments([
               {first_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]},
               {second_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
             ])

    flush_materializers()

    assert {:ok, hour_index} = HourIndex.load(first_target.hour_path)

    assert Enum.map(hour_index.segments, & &1.filename) == [
             "#{first_ms}.fmp4",
             "#{second_ms}.fmp4"
           ]

    assert {:ok, [catalog_update]} =
             FileContract.register_archive_segments(
               [
                 {first_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]},
                 {second_target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}
               ],
               defer_global_catalog: true
             )

    refute Map.has_key?(catalog_update.hour_index, :segments)
    assert %{summary: %{count: 2}, generation: generation} = catalog_update.hour_index
    assert is_integer(generation)

    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [%{summary: %{count: 2}}] = camera_index.hours["2024/06/15/14"]

    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 2} = volume_index.cameras["cam1"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "can skip volume index updates for hot catalog flushes" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "skip-volume-index"
             )

    assert {:ok, ^target} =
             FileContract.write_archive_segment(target, "segment",
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true}
             )

    assert {:ok, [catalog_update]} =
             FileContract.register_archive_segments(
               [{target, [segment_duration: 4, segment_metadata: %{duration: 4.0}]}],
               defer_global_catalog: true
             )

    skip_volume_update =
      Map.update(catalog_update, :opts, [skip_volume_index: true], fn opts ->
        Keyword.put(opts, :skip_volume_index, true)
      end)

    assert :ok = FileContract.flush_archive_catalog_updates([skip_volume_update])
    assert :ok = CameraIndexMaterializer.flush(timeout: 5_000, cascade: true)
    assert {:ok, camera_index} = CameraIndex.load(volume, "cam1")
    assert [%{summary: %{count: 1}}] = camera_index.hours["2024/06/15/14"]
    assert VolumeIndex.load(volume) == :error

    assert :ok = FileContract.flush_archive_catalog_updates([catalog_update])
    flush_materializers()
    assert {:ok, volume_index} = VolumeIndex.load(volume)
    assert %{hour_count: 1, segment_count: 1} = volume_index.cameras["cam1"]

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "uses native hour index summary without duplicate BEAM hour upsert" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "native-index"
             )

    File.mkdir_p!(Path.dirname(target.segment_path))
    File.write!(target.segment_path, "segment")

    native_hour_index = %{
      version: 1,
      camera: "cam1",
      hour_key: target.hour_key,
      layout: :archive_fmp4,
      generation: 123_456,
      created_at_unix: div(unix_ms, 1_000),
      updated_at_unix: div(unix_ms, 1_000),
      folder_fingerprint: %{mtime: nil, size: nil, file_count: 1, samples: []},
      summary: %{
        count: 1,
        from_unix_ms: unix_ms,
        to_unix_ms: unix_ms,
        ranges: [%{from: div(unix_ms, 1_000), duration: 4}],
        bytes: 7
      }
    }

    assert {:ok, [catalog_update]} =
             FileContract.register_archive_segments(
               [
                 {target,
                  [
                    segment_duration: 4,
                    segment_metadata: %{
                      duration: 4.0,
                      native_hour_index: native_hour_index
                    }
                  ]}
               ],
               defer_global_catalog: true
             )

    assert catalog_update.hour_index == %{
             generation: 123_456,
             folder_fingerprint: %{mtime: nil, size: nil, file_count: 1, samples: []},
             summary: %{
               count: 1,
               from_unix_ms: unix_ms,
               to_unix_ms: unix_ms,
               ranges: [%{from: div(unix_ms, 1_000), duration: 4}],
               bytes: 7
             }
           }

    refute File.exists?(
             HourIndex.hidx_path(target.hour_path,
               hour_index_writer_id: HourIndex.writer_id_for_volume(volume)
             )
           )

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "moves staged archive fmp4 segment when index writes are deferred" do
    root = tmp_dir()
    config = %Config{dvr_root: Path.join(root, "legacy")}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)
    source_path = Path.join(root, "staging/#{unix_ms}.fmp4")

    File.mkdir_p!(Path.dirname(source_path))
    File.write!(source_path, "segment")

    assert {:ok, target} =
             FileContract.archive_segment_target(config, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    assert {:ok, ^target} =
             FileContract.move_archive_segment(target, source_path,
               register_index: false,
               segment_metadata: %{duration: 4.0, duration_exact: true}
             )

    assert File.read!(target.segment_path) == "segment"
    refute File.exists?(source_path)
    refute File.exists?(target.tmp_path)
    refute File.exists?(HourIndex.path(target.hour_path))
    refute File.exists?(VolumeIndex.path(volume))

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "does not overwrite an existing archive fmp4 segment" do
    root = tmp_dir()
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid"}
    volume = %Volume{id: "archive-a", root: Path.join(root, "a")}
    unix_ms = DateTime.to_unix(~U[2024-06-15 14:30:00Z], :millisecond)

    assert {:ok, target} =
             FileContract.archive_segment_target(%Config{dvr_root: root}, camera, unix_ms,
               volume: volume,
               tmp_suffix: "writer"
             )

    File.mkdir_p!(Path.dirname(target.segment_path))
    File.write!(target.segment_path, "existing")
    File.write!(target.tmp_path, "replacement")

    assert FileContract.commit_archive_segment(target) == {:error, :target_exists}
    assert File.read!(target.segment_path) == "existing"
    assert File.read!(target.tmp_path) == "replacement"

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    suffix = "#{System.unique_integer([:positive])}_#{System.os_time(:nanosecond)}"
    Path.join(System.tmp_dir!(), "sms_ingest_contract_#{suffix}")
  end

  defp flush_materializers do
    assert :ok = CameraIndexMaterializer.flush(timeout: 5_000, cascade: true)
    assert :ok = VolumeIndexMaterializer.flush(timeout: 5_000)
  end

  defp self_initializing_fmp4(base_decode_time) do
    [
      box("ftyp", "isom"),
      box("moov", "metadata"),
      box("styp", "msdh"),
      box("moof", box("traf", box("tfdt", <<1, 0, 0, 0, base_decode_time::64>>))),
      box("mdat", "media")
    ]
  end

  defp box(type, payload) when is_binary(type) and byte_size(type) == 4 do
    size = 8 + IO.iodata_length(payload)
    [<<size::32, type::binary-size(4)>>, payload]
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
