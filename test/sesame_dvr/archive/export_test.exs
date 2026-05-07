defmodule SesameDvr.Archive.ExportTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Archive.Export
  alias SesameDvr.Config
  alias SesameDvr.Config.Store

  setup do
    old_store = :sys.get_state(Store)
    old_version_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")
    old_export_fun = Application.fetch_env(:sesame_dvr, :archive_export_nif_fun)

    dvr_root =
      Path.join(System.tmp_dir!(), "sms_archive_export_#{System.unique_integer([:positive])}")

    :sys.replace_state(Store, fn _old_state ->
      %Config{
        dvr_root: dvr_root,
        segment_duration: 4,
        live_window: 6,
        cleanup_interval_minutes: 5,
        cameras: []
      }
    end)

    write_version!(dvr_root, protected: false)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store end)
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_version_path)
      restore_app_env(:archive_export_nif_fun, old_export_fun)
      File.rm_rf!(dvr_root)
    end)

    {:ok, dvr_root: dvr_root}
  end

  test "falls back to CLI ffmpeg after native export failure in unprotected runtime", %{
    dvr_root: dvr_root
  } do
    args_file = install_fake_ffmpeg()

    set_export_nif(fn playlist_url, tmp_file ->
      send(self(), {:nif_export, playlist_url, tmp_file})
      File.write!(tmp_file, "partial")
      {:error, :native_unavailable}
    end)

    assert {:ok, tmp_file} =
             Export.create("cam1", 1_714_300_000, 12, "http://127.0.0.1:4000", "token=abc")

    assert_receive {:nif_export, playlist_url, ^tmp_file}
    assert playlist_url == "http://127.0.0.1:4000/cam1/index-1714300000-12.fmp4.m3u8?token=abc"
    assert File.read!(tmp_file) == "fake-mp4"

    ffmpeg_args = File.read!(args_file)
    assert ffmpeg_args =~ "-i\n#{playlist_url}\n"
    assert Path.dirname(tmp_file) == Path.join(dvr_root, "tmp")

    File.rm!(tmp_file)
  end

  test "does not fall back to CLI ffmpeg after native export failure in protected runtime", %{
    dvr_root: dvr_root
  } do
    write_version!(dvr_root, protected: true)
    args_file = install_fake_ffmpeg()

    set_export_nif(fn _playlist_url, tmp_file ->
      File.write!(tmp_file, "partial")
      {:error, :native_unavailable}
    end)

    assert {:error, :native_unavailable} =
             Export.create("cam1", 1_714_300_000, 12, "http://127.0.0.1:4000")

    refute File.exists?(args_file)
    assert Path.wildcard(Path.join([dvr_root, "tmp", "*.mp4"])) == []
  end

  defp set_export_nif(fun) when is_function(fun, 2) do
    Application.put_env(:sesame_dvr, :archive_export_nif_fun, fun)
  end

  defp write_version!(dvr_root, opts) do
    path = Path.join(dvr_root, "server-version.json")
    File.mkdir_p!(Path.dirname(path))

    File.write!(
      path,
      Jason.encode!(%{
        "buildId" => "test-build",
        "protected" => Keyword.fetch!(opts, :protected)
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)
  end

  defp install_fake_ffmpeg do
    old_path = System.get_env("PATH") || ""
    old_args_file = System.get_env("FFMPEG_ARGS_FILE")
    dir = Path.join(System.tmp_dir!(), "sms_fake_ffmpeg_#{System.unique_integer([:positive])}")
    args_file = Path.join(dir, "args.txt")
    ffmpeg = Path.join(dir, "ffmpeg")

    File.mkdir_p!(dir)

    File.write!(ffmpeg, """
    #!/bin/sh
    printf '%s\\n' "$@" > "$FFMPEG_ARGS_FILE"
    out=""
    for arg in "$@"; do
      out="$arg"
    done
    printf 'fake-mp4' > "$out"
    exit 0
    """)

    File.chmod!(ffmpeg, 0o755)
    System.put_env("FFMPEG_ARGS_FILE", args_file)
    System.put_env("PATH", dir <> ":" <> old_path)

    on_exit(fn ->
      System.put_env("PATH", old_path)

      if old_args_file do
        System.put_env("FFMPEG_ARGS_FILE", old_args_file)
      else
        System.delete_env("FFMPEG_ARGS_FILE")
      end

      File.rm_rf!(dir)
    end)

    args_file
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
