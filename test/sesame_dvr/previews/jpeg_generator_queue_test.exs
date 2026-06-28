defmodule SesameDvr.Previews.JPEGGeneratorQueueTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Previews.JPEGGeneratorQueue

  test "queued jobs use preview generator to build jpeg only" do
    ensure_queue_started()

    root = tmp_dir()
    volume = %Volume{id: "archive-a", root: Path.join(root, "volume-a")}

    camera = %Camera{
      name: "cam-jpeg-queue",
      source: "rtsp://example.invalid/stream",
      archive_enabled: true
    }

    unix_ms = 1_778_342_400_000
    segment_path = write_archive_fmp4_segment(volume.root, camera.name, "2026/05/09/12", unix_ms)

    entry = %{
      relative: "2026/05/09/12/#{unix_ms}.fmp4",
      full_path: segment_path,
      hour_key: "2026/05/09/12",
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: :archive_fmp4,
      volume_id: volume.id
    }

    config = %Config{
      dvr_root: Path.join(root, "legacy"),
      segment_duration: 4,
      preview_enabled: true,
      preview_jpeg_enabled: true,
      preview_jpeg_scale: "320p",
      preview_mp4_cache_enabled: false,
      cameras: [camera],
      storage: %Storage{
        mode: "multi_volume",
        volumes: [volume],
        write_policy: %WritePolicy{type: "single", volume_id: volume.id}
      }
    }

    old_config = :sys.get_state(Store)
    old_jpeg_export_fun = Application.fetch_env(:sesame_dvr, :preview_jpeg_export_fun)
    old_mp4_export_fun = Application.fetch_env(:sesame_dvr, :preview_mp4_export_fun)
    test_pid = self()

    on_exit(fn ->
      restore_app_env(:preview_jpeg_export_fun, old_jpeg_export_fun)
      restore_app_env(:preview_mp4_export_fun, old_mp4_export_fun)
      :sys.replace_state(Store, fn _state -> old_config end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :preview_jpeg_export_fun, fn input_url, output_path, width ->
      send(test_pid, {:jpeg_export, input_url, output_path, width})
      File.mkdir_p!(Path.dirname(output_path))
      File.write!(output_path, "jpeg-preview")
      :ok
    end)

    Application.put_env(:sesame_dvr, :preview_mp4_export_fun, fn input_url,
                                                                 output_path,
                                                                 duration ->
      send(test_pid, {:unexpected_mp4_export, input_url, output_path, duration})
      :ok
    end)

    :sys.replace_state(Store, fn _state -> config end)

    jpg_path = Generator.preview_path(config, camera.name, entry, :jpg)
    mp4_path = Generator.preview_path(config, camera.name, entry, :mp4)

    assert :ok = JPEGGeneratorQueue.enqueue(camera.name, entry)
    assert_receive {:jpeg_export, ^segment_path, ^jpg_path, 320}, 1_000
    wait_for_file(jpg_path)

    assert File.read!(jpg_path) == "jpeg-preview"
    refute_receive {:unexpected_mp4_export, _input_url, _output_path, _duration}, 100
    refute File.exists?(mp4_path)
  end

  test "worker limit follows preview max concurrency from global config" do
    ensure_queue_started()

    old_state = :sys.get_state(Store)
    old_public_config = :persistent_term.get({Store, :public_config}, :__missing__)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_state end)
      restore_persistent_term({Store, :public_config}, old_public_config)
    end)

    put_public_config(%{old_state | preview_max_concurrency: 7})
    assert %{maxWorkers: 7} = JPEGGeneratorQueue.stats()

    put_public_config(%{old_state | preview_max_concurrency: 0})
    assert %{maxWorkers: 0} = JPEGGeneratorQueue.stats()
  end

  defp ensure_queue_started do
    if Process.whereis(SesameDvr.PreviewTaskSupervisor) == nil do
      start_supervised!({Task.Supervisor, name: SesameDvr.PreviewTaskSupervisor})
    end

    case Process.whereis(JPEGGeneratorQueue) do
      nil -> start_supervised!({JPEGGeneratorQueue, []})
      _pid -> :ok
    end
  end

  defp write_archive_fmp4_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    path = Path.join(hour_path, "#{unix_ms}.fmp4")
    File.mkdir_p!(hour_path)
    File.write!(path, "segment")
    path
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

  defp put_public_config(%Config{} = config) do
    :sys.replace_state(Store, fn _state -> config end)
    :persistent_term.put({Store, :public_config}, config)
  end

  defp restore_persistent_term(key, :__missing__), do: :persistent_term.erase(key)
  defp restore_persistent_term(key, value), do: :persistent_term.put(key, value)

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_jpeg_preview_queue_#{System.unique_integer([:positive])}")
  end
end
