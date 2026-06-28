defmodule SesameDvr.Previews.GeneratorTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Previews.JPEGGeneratorQueue
  alias SesameDvr.Previews.MemoryCache
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.PreviewActualIndex

  test "builds stable preview keys per minute" do
    assert Generator.preview_key(%{
             relative: "2026/04/20/18/1776700864123.fmp4",
             unix: 1_776_700_864
           }) == "2026-04-20/20/20260420_2001"

    assert Generator.preview_key(%{
             relative: "2026/04/20/18/1776700868123.fmp4",
             unix: 1_776_700_868
           }) == "2026-04-20/20/20260420_2001"
  end

  test "builds source-shard preview path for volume fmp4 entries" do
    config = %SesameDvr.Config{
      dvr_root: "/var/dvr",
      storage: %SesameDvr.Config.Storage{
        mode: "multi_volume",
        volumes: [
          %SesameDvr.Config.Storage.Volume{id: "archive-a", root: "/mnt/archive-a"}
        ],
        write_policy: %SesameDvr.Config.Storage.WritePolicy{
          type: "single",
          volume_id: "archive-a"
        }
      }
    }

    entry = %{
      relative: "2026/04/20/18/1776700864123.fmp4",
      hour_key: "2026/04/20/18",
      unix: 1_776_700_864,
      unix_ms: 1_776_700_864_123,
      layout: :archive_fmp4,
      volume_id: "archive-a"
    }

    assert Generator.preview_path(config, "cam2", entry, :jpg) ==
             "/mnt/archive-a/segments/cam2/2026/04/20/18/.previews/1776700864123_preview.jpg"
  end

  test "stores live-only source-shard preview next to the live-buffer hour" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    live_volume = LiveBuffer.disk_volume(volume)

    camera = %Camera{
      name: "cam-live-preview",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    unix_ms = 1_778_342_400_000

    segment_path =
      write_archive_fmp4_segment(live_volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_jpeg_enabled: false,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    entry = %{
      relative: "2026/05/09/12/#{unix_ms}.fmp4",
      full_path: segment_path,
      hour_key: "2026/05/09/12",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: live_volume.id
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    test_pid = self()

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration_seconds ->
      send(test_pid, {:preview_export, input_url, output_path, duration_seconds})
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "live-preview")
      :ok
    end)

    :sys.replace_state(Store, fn _state -> config end)

    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert preview_path ==
             Path.join([
               live_volume.root,
               "segments",
               camera.name,
               "2026",
               "05",
               "09",
               "12",
               ".previews",
               "#{unix_ms}_preview.mp4"
             ])

    assert Generator.preview_key(camera, entry) == entry.relative

    assert :ok = Generator.generate(camera.name, entry, :mp4)
    assert_receive {:preview_export, ^segment_path, tmp_path_1, _duration}
    assert String.starts_with?(tmp_path_1, preview_path <> ".")
    assert File.read!(preview_path) == "live-preview"

    File.write!(preview_path, "stale-preview")

    assert :ok = Generator.generate(camera.name, entry, :mp4)
    assert_receive {:preview_export, ^segment_path, tmp_path_2, _duration}
    assert String.starts_with?(tmp_path_2, preview_path <> ".")
    assert tmp_path_2 != tmp_path_1
    assert File.read!(preview_path) == "live-preview"

    preview_dir = Path.join(Path.dirname(segment_path), ".previews")
    assert File.exists?(preview_dir)

    assert {:ok, ^preview_path} =
             PreviewActualIndex.latest_preview_path(config, camera.name, :mp4,
               include_live_buffer: true
             )

    assert {:ok, previews} =
             PreviewActualIndex.hour_previews(
               live_volume,
               camera.name,
               entry.hour_key,
               preview_dir
             )

    assert length(previews) == 1

    newer_unix_ms = unix_ms + 4_000

    newer_segment_path =
      write_archive_fmp4_segment(live_volume.root, camera.name, "2026/05/09/12", newer_unix_ms)

    newer_entry = %{
      entry
      | relative: "2026/05/09/12/#{newer_unix_ms}.fmp4",
        full_path: newer_segment_path,
        unix: div(newer_unix_ms, 1_000),
        unix_ms: newer_unix_ms
    }

    newer_preview_path = Generator.preview_path(config, camera.name, newer_entry, :mp4)

    assert :ok = Generator.generate(camera.name, newer_entry, :mp4)
    assert_receive {:preview_export, ^newer_segment_path, tmp_path_3, _duration}
    assert String.starts_with?(tmp_path_3, newer_preview_path <> ".")
    assert File.read!(newer_preview_path) == "live-preview"

    assert {:ok, ^newer_preview_path} =
             PreviewActualIndex.latest_preview_path(config, camera.name, :mp4,
               include_live_buffer: true
             )

    assert {:ok, previews} =
             PreviewActualIndex.hour_previews(
               live_volume,
               camera.name,
               entry.hour_key,
               preview_dir
             )

    assert length(previews) == 1
    _ = PreviewActualIndex.flush()

    assert Path.wildcard(Path.join([live_volume.root, "segments", camera.name, "**/*.pidx"]),
             match_dot: true
           ) != []
  end

  test "commit-driven live-buffer preview uses provided segment entry without scheduler scan" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    live_volume = LiveBuffer.disk_volume(volume)

    camera = %Camera{
      name: "cam-commit-live-preview",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    unix_ms = 1_778_342_400_000

    segment_path =
      write_archive_fmp4_segment(live_volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_jpeg_enabled: false,
      preview_min_interval_ms: 60_000,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    entry = %{
      relative: "2026/05/09/12/#{unix_ms}.fmp4",
      full_path: segment_path,
      hour_key: "2026/05/09/12",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: live_volume.id
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    test_pid = self()

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration_seconds ->
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "commit-preview")
      send(test_pid, {:commit_preview_export, input_url, output_path, duration_seconds})
      :ok
    end)

    :sys.replace_state(Store, fn _state -> config end)

    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert :ok = Generator.generate_for_committed_segment(camera.name, entry)
    assert_receive {:commit_preview_export, ^segment_path, tmp_path, _duration}, 1_000
    assert String.starts_with?(tmp_path, preview_path <> ".")
    wait_for_file(preview_path)
    assert File.read!(preview_path) == "commit-preview"

    assert :ok = Generator.generate_for_committed_segment(camera.name, entry)
    refute_receive {:commit_preview_export, _input_url, _output_path, _duration}, 100
  end

  test "native mp4 target respects preview min interval before ingest generation" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    camera = %Camera{
      name: "cam-native-preview-gate-#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    unix_ms = 1_778_342_400_000

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_mp4_cache_enabled: true,
      preview_min_interval_ms: 300_000,
      preview_duration: 0.2,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    on_exit(fn -> File.rm_rf(root) end)

    assert %{format: :mp4, settings_hash: first_settings_hash} =
             Generator.mp4_target_for_segment_target(
               config,
               camera,
               archive_target(volume, unix_ms)
             )

    refute Generator.mp4_target_for_segment_target(
             config,
             camera,
             archive_target(volume, unix_ms + 4_000)
           )

    updated_config = %{config | preview_duration: 0.4}

    assert %{format: :mp4, settings_hash: updated_settings_hash} =
             Generator.mp4_target_for_segment_target(
               updated_config,
               camera,
               archive_target(volume, unix_ms + 8_000)
             )

    refute updated_settings_hash == first_settings_hash
  end

  test "native-registered jpeg enqueue does not own preview min interval" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    camera = %Camera{
      name: "cam-commit-jpeg-preview-#{System.unique_integer([:positive])}",
      source: "rtsp://example.invalid/stream"
    }

    unix_ms = 1_778_342_400_000
    segment_path = write_archive_fmp4_segment(volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_jpeg_enabled: true,
      preview_mp4_cache_enabled: false,
      preview_min_interval_ms: 300_000,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    entry = %{
      relative: "2026/05/09/12/#{unix_ms}.fmp4",
      full_path: segment_path,
      hour_key: "2026/05/09/12",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: volume.id
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_jpeg_export_fun)

    on_exit(fn ->
      restore_app_env(:preview_jpeg_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :preview_jpeg_export_fun, fn _input_url,
                                                                  output_path,
                                                                  _width ->
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "jpeg-preview")
      :ok
    end)

    :sys.replace_state(Store, fn _state -> config end)

    accepted_before = JPEGGeneratorQueue.stats().accepted

    assert :ok = Generator.enqueue_jpeg_for_committed_segment(config, camera, entry)
    assert :ok = Generator.enqueue_jpeg_for_committed_segment(config, camera, entry)

    assert JPEGGeneratorQueue.stats().accepted == accepted_before + 2
  end

  test "stores memory live-buffer preview only in memory cache" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    memory_volume = LiveBuffer.memory_volume(%Config{})

    camera = %Camera{
      name: "cam-memory-live-preview",
      source: "rtsp://example.invalid/stream",
      archive_enabled: false
    }

    unix_ms = 1_778_342_400_000

    virtual_segment_path =
      Path.join([
        memory_volume.root,
        "segments",
        camera.name,
        "2026/05/09/12",
        "#{unix_ms}.fmp4"
      ])

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_duration: 1.5,
      preview_jpeg_enabled: true,
      preview_mp4_cache_enabled: true,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    entry = %{
      relative: "2026/05/09/12/#{unix_ms}.fmp4",
      full_path: virtual_segment_path,
      hour_key: "2026/05/09/12",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: LiveBuffer.memory_volume_id(),
      payload_ref: "lbp-test-preview"
    }

    old_config = :sys.get_state(Store)
    old_mp4_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_memory_export_fun)
    old_jpeg_fun = Application.fetch_env(:sesame_dvr, :preview_jpeg_memory_export_fun)
    test_pid = self()

    on_exit(fn ->
      restore_app_env(:preview_mp4_memory_export_fun, old_mp4_fun)
      restore_app_env(:preview_jpeg_memory_export_fun, old_jpeg_fun)
      MemoryCache.clear()
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    MemoryCache.clear()

    Application.put_env(:sesame_dvr, :preview_mp4_memory_export_fun, fn payload_ref,
                                                                        input_label,
                                                                        duration_seconds ->
      send(test_pid, {:memory_mp4_export, payload_ref, input_label, duration_seconds})
      {:ok, "mp4-preview"}
    end)

    Application.put_env(:sesame_dvr, :preview_jpeg_memory_export_fun, fn payload_ref,
                                                                         input_label,
                                                                         target_width ->
      send(test_pid, {:memory_jpeg_export, payload_ref, input_label, target_width})
      {:ok, "jpg-preview"}
    end)

    :sys.replace_state(Store, fn _state -> config end)

    refute File.exists?(virtual_segment_path)

    assert :ok = Generator.generate(camera.name, entry, :mp4)
    assert_receive {:memory_mp4_export, "lbp-test-preview", ^virtual_segment_path, 1.5}

    assert {:ok,
            %{
              payload: "mp4-preview",
              payload_ref: "lbp-test-preview",
              source_path: ^virtual_segment_path,
              bytes: 11
            }} = MemoryCache.get_latest(camera.name, :mp4)

    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)
    refute is_binary(preview_path) and File.exists?(preview_path)

    assert :ok = Generator.generate(camera.name, entry, :jpg)
    assert_receive {:memory_jpeg_export, "lbp-test-preview", ^virtual_segment_path, 320}

    assert {:ok, %{payload: "jpg-preview", bytes: 11}} =
             MemoryCache.get_latest(camera.name, :jpg)

    Application.put_env(:sesame_dvr, :preview_mp4_memory_export_fun, fn _payload_ref,
                                                                        _input_label,
                                                                        _duration_seconds ->
      {:ok, "new-mp4"}
    end)

    assert :ok = Generator.generate(camera.name, entry, :mp4)
    assert {:ok, %{payload: "new-mp4", bytes: 7}} = MemoryCache.get_latest(camera.name, :mp4)
    assert %{entries: 2, mp4: 1, jpg: 1, bytes: 18} = MemoryCache.stats()
  end

  test "regenerates missing source-shard preview from online fmp4 segment" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    camera = %Camera{name: "cam-preview", source: "rtsp://example.invalid/stream"}
    unix_ms = 1_778_342_400_000
    segment_path = write_archive_fmp4_segment(volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_jpeg_enabled: false,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn _input_url,
                                                                 output_path,
                                                                 _duration_seconds ->
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "preview\n")
      :ok
    end)

    :sys.replace_state(Store, fn _state -> config end)

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status(volume))
    pid = start_supervised!({SegmentIndex, camera})
    wait_for_latest_entry(camera.name)

    entry = SegmentIndex.latest_entry(camera.name)
    assert entry.full_path == segment_path

    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert :ok = Generator.generate(camera.name)
    assert File.read!(preview_path) == "preview\n"

    File.rm!(preview_path)
    refute File.exists?(preview_path)

    assert :ok = Generator.generate(camera.name)
    assert File.read!(preview_path) == "preview\n"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "uses native mp4 preview export with configured duration" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    camera = %Camera{name: "cam-native-preview", source: "rtsp://example.invalid/stream"}
    unix_ms = 1_778_342_400_000
    segment_path = write_archive_fmp4_segment(volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_duration: 1.25,
      preview_jpeg_enabled: false,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration_seconds ->
      send(test_pid, {:preview_export, input_url, output_path, duration_seconds})
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "native-preview")
      :ok
    end)

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status(volume))
    pid = start_supervised!({SegmentIndex, camera})
    wait_for_latest_entry(camera.name)

    entry = SegmentIndex.latest_entry(camera.name)
    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert :ok = Generator.generate(camera.name)
    assert_receive {:preview_export, ^segment_path, ^preview_path, 1.25}
    assert File.read!(preview_path) == "native-preview"

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "skips mp4 preview export when mp4 cache is disabled" do
    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}
    camera = %Camera{name: "cam-no-mp4-preview", source: "rtsp://example.invalid/stream"}
    unix_ms = 1_778_342_400_000

    _segment_path =
      write_archive_fmp4_segment(volume.root, camera.name, "2026/05/09/12", unix_ms)

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_mp4_cache_enabled: false,
      preview_jpeg_enabled: false,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    old_config = :sys.get_state(Store)
    old_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    test_pid = self()

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration_seconds ->
      send(test_pid, {:unexpected_preview_export, input_url, output_path, duration_seconds})
      File.write!(output_path, "unexpected")
      :ok
    end)

    on_exit(fn ->
      restore_app_env(:preview_mp4_export_fun, old_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: online_status(volume))
    pid = start_supervised!({SegmentIndex, camera})
    wait_for_latest_entry(camera.name)

    entry = SegmentIndex.latest_entry(camera.name)
    preview_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert :ok = Generator.generate(camera.name)
    refute_receive {:unexpected_preview_export, _input_url, _output_path, _duration_seconds}
    refute File.exists?(preview_path)

    if Process.alive?(pid), do: GenServer.stop(pid)
  end

  test "maps jpeg preview scale to target width" do
    assert Generator.jpeg_preview_width("240p") == 240
    assert Generator.jpeg_preview_width("480p") == 480
    assert Generator.jpeg_preview_width("1080p") == 1080
    assert Generator.jpeg_preview_width("original") == nil
    assert Generator.jpeg_preview_width("unexpected") == 320
    assert Generator.jpeg_preview_width(nil) == 320
  end

  defp write_archive_fmp4_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.mkdir_p!(hour_path)
    File.write!(path, "segment")
    path
  end

  defp archive_target(%Volume{id: volume_id, root: root}, unix_ms) do
    hour_key = "2026/05/09/12"
    relative = "#{hour_key}/#{unix_ms}.fmp4"

    %{
      relative: relative,
      segment_path: Path.join([root, "segments", "cam", relative]),
      hour_key: hour_key,
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: volume_id
    }
  end

  defp online_status(%Volume{} = volume) do
    %{volumes: [%{id: volume.id, online: true, writable: true}]}
  end

  defp wait_for_latest_entry(camera_name) do
    deadline = System.monotonic_time(:millisecond) + 500
    wait_for_latest_entry(camera_name, deadline)
  end

  defp wait_for_latest_entry(camera_name, deadline) do
    if SegmentIndex.latest_entry(camera_name) || System.monotonic_time(:millisecond) >= deadline do
      :ok
    else
      Process.sleep(10)
      wait_for_latest_entry(camera_name, deadline)
    end
  end

  defp wait_for_file(path) do
    deadline = System.monotonic_time(:millisecond) + 500
    wait_for_file(path, deadline)
  end

  defp wait_for_file(path, deadline) do
    if File.exists?(path) || System.monotonic_time(:millisecond) >= deadline do
      :ok
    else
      Process.sleep(10)
      wait_for_file(path, deadline)
    end
  end

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_generator_#{System.unique_integer([:positive])}")
  end
end
