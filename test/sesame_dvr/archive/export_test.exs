defmodule SesameDvr.Archive.ExportTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Archive.Export
  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Web.InternalPlaybackToken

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

  test "uses native export result in unprotected runtime", %{
    dvr_root: dvr_root
  } do
    set_export_nif(fn playlist_url, tmp_file ->
      send(self(), {:nif_export, playlist_url, tmp_file})
      File.write!(tmp_file, "native-mp4")
      :ok
    end)

    assert {:ok, tmp_file} =
             Export.create("cam1", 1_714_300_000, 12, "http://127.0.0.1:4000", "token=abc")

    assert_receive {:nif_export, playlist_url, ^tmp_file}
    uri = URI.parse(playlist_url)
    params = URI.decode_query(uri.query)

    assert "#{uri.scheme}://#{uri.host}:#{uri.port}#{uri.path}" ==
             "http://127.0.0.1:4000/cam1/index-1714300000-12.fmp4.m3u8"

    assert params["token"] == "abc"
    assert is_binary(params[InternalPlaybackToken.query_param()])
    assert File.read!(tmp_file) == "native-mp4"
    assert Path.dirname(tmp_file) == Path.join(dvr_root, "tmp")

    File.rm!(tmp_file)
  end

  test "does not fall back to CLI ffmpeg after native export failure", %{
    dvr_root: dvr_root
  } do
    write_version!(dvr_root, protected: true)

    set_export_nif(fn _playlist_url, tmp_file ->
      File.write!(tmp_file, "partial")
      {:error, :native_unavailable}
    end)

    assert {:error, :native_unavailable} =
             Export.create("cam1", 1_714_300_000, 12, "http://127.0.0.1:4000")

    assert Path.wildcard(Path.join([dvr_root, "tmp", "*.mp4"])) == []
  end

  test "adds an internal playback token when original query string is empty" do
    set_export_nif(fn playlist_url, tmp_file ->
      send(self(), {:nif_export, playlist_url, tmp_file})
      File.write!(tmp_file, "native-mp4")
      :ok
    end)

    assert {:ok, tmp_file} =
             Export.create("cam1", 1_714_300_000, 12, "http://127.0.0.1:4000")

    assert_receive {:nif_export, playlist_url, ^tmp_file}
    params = playlist_url |> URI.parse() |> Map.fetch!(:query) |> URI.decode_query()
    assert is_binary(params[InternalPlaybackToken.query_param()])

    File.rm!(tmp_file)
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

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
