defmodule SesameDvr.Config.MigratorTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Migrator

  test "rewrites supported config to canonical writer schema" do
    path = tmp_path()

    File.write!(
      path,
      Jason.encode!(%{
        "dvrRoot" => "/var/custom",
        "srsApiUrl" => "http://127.0.0.1:1985",
        "onvifDevices" => [
          %{
            "host" => "CAMERA-1.local",
            "eventsRetentionDays" => "3d",
            "eventsPullIntervalMs" => "10000"
          }
        ],
        "cameras" => [
          %{
            "name" => "cam1",
            "source" => "rtsp://camera-source",
            "retentionDays" => "180m",
            "ffmpegInputArgs" => ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"],
            "membraneStorage" => "archive"
          }
        ]
      })
    )

    assert {:ok, %{changed: true, dry_run: false, target_path: ^path}} = Migrator.migrate(path)
    assert {:ok, decoded} = path |> File.read!() |> Jason.decode()

    assert decoded["dvrRoot"] == "/var/custom"
    refute Map.has_key?(decoded, "srsApiUrl")

    [device] = decoded["onvifDevices"]
    assert device["host"] == "camera-1.local"
    assert device["eventsRetentionDays"] == 3
    assert device["eventsPullIntervalMs"] == 10_000

    [camera] = decoded["cameras"]
    assert camera["source"] == "rtsp://camera-source"
    assert camera["retentionDays"] == 0.125
    assert camera["ffmpegInputArgs"] == ["-bsf:v", "dump_extra", "-max_interleave_delta", "0"]
    assert camera["ffmpegArgs"] == []
    refute Map.has_key?(camera, "membraneStorage")

    assert {:ok, %{changed: false}} = Migrator.migrate(path)

    File.rm(path)
  end

  test "dry run returns canonical JSON without modifying the source file" do
    path = tmp_path()
    raw = Jason.encode!(%{"cameras" => [%{"name" => "cam1", "source" => "rtsp://camera-source"}]})
    File.write!(path, raw)

    assert {:ok, %{changed: true, dry_run: true, canonical_json: canonical_json}} =
             Migrator.migrate(path, dry_run: true)

    assert File.read!(path) == raw
    assert {:ok, decoded} = Jason.decode(canonical_json)
    assert decoded["cameras"] |> hd() |> Map.fetch!("source") == "rtsp://camera-source"

    File.rm(path)
  end

  test "does not migrate configs that still use legacy rtsp source" do
    path = tmp_path()
    raw = Jason.encode!(%{"cameras" => [%{"name" => "cam1", "rtsp" => "rtsp://legacy-source"}]})
    File.write!(path, raw)

    assert {:error, {:invalid_camera, 0, :missing_source}} = Migrator.migrate(path)
    assert File.read!(path) == raw

    File.rm(path)
  end

  defp tmp_path do
    Path.join(
      System.tmp_dir!(),
      "sesame_dvr_config_migrator_#{System.unique_integer([:positive])}.json"
    )
  end
end
