defmodule SesameDvr.Previews.GeneratorTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Storage.CatalogAudit

  test "builds stable preview keys per minute" do
    assert Generator.preview_key(%{
             relative: "2026-04-20/18/20260420_183104.m4s",
             unix: 1_776_700_864
           }) == "2026-04-20/18/20260420_1831"

    assert Generator.preview_key(%{
             relative: "2026-04-20/18/20260420_183108.m4s",
             unix: 1_776_700_868
           }) == "2026-04-20/18/20260420_1831"
  end

  test "builds preview path from entry key" do
    config = %SesameDvr.Config{dvr_root: "/var/dvr"}

    assert Generator.preview_path(config, "cam2", %{
             relative: "2026-04-20/18/20260420_183104.m4s",
             unix: 1_776_700_864
           }) == "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"

    assert Generator.preview_path(
             config,
             "cam2",
             %{
               relative: "2026-04-20/18/20260420_183104.m4s",
               unix: 1_776_700_864
             },
             :jpg
           ) == "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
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

    fake_bin = install_fake_ffmpeg(root)
    old_path = System.get_env("PATH")
    old_config = :sys.get_state(Store)

    on_exit(fn ->
      restore_env("PATH", old_path)
      :persistent_term.erase({Generator, :ffmpeg_executable})
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    System.put_env("PATH", fake_bin <> ":" <> (old_path || ""))
    :persistent_term.erase({Generator, :ffmpeg_executable})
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

  test "formats float duration arguments without scientific notation" do
    assert Generator.format_duration_arg(0.2) == "0.2"
    assert Generator.format_duration_arg(1.25) == "1.25"
    assert Generator.format_duration_arg(2.0) == "2"
  end

  test "builds preview ffmpeg args for h264 compatibility" do
    args =
      Generator.preview_ffmpeg_args(
        0.2,
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "concat:/var/dvr/segments/cam2/init.mp4|/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
             "-an",
             "-t",
             "0.2",
             "-c:v",
             "libx264",
             "-preset",
             "ultrafast",
             "-profile:v",
             "baseline",
             "-level",
             "3.1",
             "-pix_fmt",
             "yuv420p",
             "-tag:v",
             "avc1",
             "-movflags",
             "+faststart",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
           ]
  end

  test "builds preview ffmpeg args for self-initializing fmp4 segments" do
    args =
      Generator.self_initializing_preview_ffmpeg_args(
        0.2,
        "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
             "-an",
             "-t",
             "0.2",
             "-c:v",
             "libx264",
             "-preset",
             "ultrafast",
             "-profile:v",
             "baseline",
             "-level",
             "3.1",
             "-pix_fmt",
             "yuv420p",
             "-tag:v",
             "avc1",
             "-movflags",
             "+faststart",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.mp4"
           ]
  end

  test "builds jpeg preview ffmpeg args" do
    args =
      Generator.preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "concat:/var/dvr/segments/cam2/init.mp4|/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
             "-an",
             "-vf",
             "scale=320:-2",
             "-frames:v",
             "1",
             "-q:v",
             "3",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
           ]
  end

  test "builds jpeg preview ffmpeg args with configured scale" do
    args =
      Generator.preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg",
        "720p"
      )

    assert "-vf" in args
    assert "scale=720:-2" in args

    original_args =
      Generator.preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/init.mp4",
        "/var/dvr/segments/cam2/2026-04-20/18/20260420_1831.m4s",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg",
        "original"
      )

    refute "-vf" in original_args
    refute Enum.any?(original_args, &String.starts_with?(&1, "scale="))
  end

  test "maps jpeg preview scale to target width" do
    assert Generator.jpeg_preview_width("240p") == 240
    assert Generator.jpeg_preview_width("480p") == 480
    assert Generator.jpeg_preview_width("1080p") == 1080
    assert Generator.jpeg_preview_width("original") == nil
    assert Generator.jpeg_preview_width("unexpected") == 320
    assert Generator.jpeg_preview_width(nil) == 320
  end

  test "builds jpeg preview ffmpeg args for self-initializing fmp4 segments" do
    args =
      Generator.self_initializing_preview_jpeg_ffmpeg_args(
        "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
        "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
      )

    assert args == [
             "-nostdin",
             "-threads",
             "1",
             "-loglevel",
             "error",
             "-i",
             "/var/dvr/segments/cam2/2026/04/20/18/1777390000000.fmp4",
             "-an",
             "-vf",
             "scale=320:-2",
             "-frames:v",
             "1",
             "-q:v",
             "3",
             "/var/dvr/previews/cam2/2026-04-20/18/20260420_1831_preview.jpg"
           ]
  end

  defp write_archive_fmp4_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.mkdir_p!(hour_path)
    File.write!(path, "segment")
    path
  end

  defp online_status(%Volume{} = volume) do
    %{volumes: [%{id: volume.id, online: true, writable: true}]}
  end

  defp install_fake_ffmpeg(root) do
    bin_dir = Path.join(root, "bin")
    path = Path.join(bin_dir, "ffmpeg")
    File.mkdir_p!(bin_dir)

    File.write!(path, """
    #!/bin/sh
    last=""
    for arg in "$@"; do
      last="$arg"
    done
    mkdir -p "$(dirname "$last")"
    printf 'preview\\n' > "$last"
    """)

    File.chmod!(path, 0o755)
    bin_dir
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

  defp restore_env(key, nil), do: System.delete_env(key)
  defp restore_env(key, value), do: System.put_env(key, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_preview_generator_#{System.unique_integer([:positive])}")
  end
end
