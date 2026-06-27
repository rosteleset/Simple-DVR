defmodule SesameDvr.Storage.ActualIndexRepairTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.HourIndex

  test "segment commit preserves hidx media metadata in actual snapshot" do
    if FFmpegIngest.available?() do
      suffix = System.unique_integer([:positive])
      root = Path.join(System.tmp_dir!(), "sms_actual_index_metadata_#{suffix}")
      camera = "cam#{suffix}"
      volume = %Volume{id: "dvr-#{suffix}", root: root}
      hour_key = "2026/05/09/17"
      hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
      unix_ms = 1_778_346_000_000
      segment_path = Path.join(hour_path, "#{unix_ms}.fmp4")

      File.mkdir_p!(hour_path)
      File.write!(segment_path, "segment")

      assert :ok =
               ActualIndexState.segment_committed(
                 volume,
                 camera,
                 hour_key,
                 hour_path,
                 segment_path,
                 %{
                   unix_ms: unix_ms,
                   duration: 4.0,
                   bytes: 7,
                   duration_exact: true,
                   layout: :archive_fmp4,
                   init_byterange: %{offset: 0, length: 24},
                   segment_byterange: %{offset: 24, length: 128},
                   init_signature: "init-sig",
                   base_decode_time: 90_000,
                   fragment_count: 2
                 }
               )

      assert {:ok, %{hour_index: %{segments: [segment]}}} =
               ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path)

      assert %{
               filename: filename,
               size: 7,
               layout: :archive_fmp4,
               duration: 4.0,
               duration_exact: true,
               init_byterange: %{offset: 0, length: 24},
               segment_byterange: %{offset: 24, length: 128},
               init_signature: "init-sig",
               base_decode_time: 90_000,
               fragment_count: 2
             } = segment

      assert filename == Path.basename(segment_path)

      assert %{"failed" => 0, "written" => written} =
               ActualIndexState.hidx_materialize_pending(16)

      assert written >= 1

      File.rm_rf!(root)
    else
      assert true
    end
  end

  test "native files repair populates actual state and materializes hidx disk mirror" do
    if FFmpegIngest.available?() do
      suffix = System.unique_integer([:positive])
      root = Path.join(System.tmp_dir!(), "sms_actual_index_repair_#{suffix}")
      camera = "cam#{suffix}"
      volume = %Volume{id: "dvr-#{suffix}", root: root}
      hour_key = "2026/05/09/16"
      hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
      unix_ms = 1_778_342_400_000

      File.mkdir_p!(hour_path)
      File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")

      config = %Config{
        segment_duration: 4,
        storage: %Storage{mode: "single_volume", volumes: [volume]}
      }

      status_snapshot = %{volumes: [%{id: volume.id, online: true, writable: true}]}

      assert %{status: "ok", summary: %{cameras: 1, hours: 1, segments: 1}} =
               CatalogAudit.audit(config,
                 status_snapshot: status_snapshot,
                 catalog_rebuild_mode: "files"
               )

      assert [%{from: 1_778_342_400, duration: 4}] =
               CatalogReader.ranges(config, camera, status_snapshot: status_snapshot)

      assert {:ok, %{hours: %{^hour_key => %{hidx_status: "hidx_pending"}}}} =
               ActualIndexState.cidx_camera_snapshot(volume, camera)

      assert %{"attempted" => 1, "written" => 1, "failed" => 0} =
               ActualIndexState.hidx_materialize_pending(16)

      writer_id = HourIndex.writer_id_for_volume(volume)
      hidx_path = Path.join(hour_path, ".hour_index.#{writer_id}.hidx")
      assert File.regular?(hidx_path)

      assert {:ok,
              %{
                dirty_hidx?: false,
                disk_generation: disk_generation,
                hour_index: %{summary: %{count: 1, ranges: [%{duration: 4}]}}
              }} =
               ActualIndexState.hidx_hour_snapshot(volume, camera, hour_key, hour_path)

      assert disk_generation > 0

      assert {:ok,
              %{
                hours: %{
                  ^hour_key => %{
                    hidx_status: "hidx_materialized",
                    hidx_materialized_generation: materialized_generation
                  }
                }
              }} = ActualIndexState.cidx_camera_snapshot(volume, camera)

      assert materialized_generation > 0

      assert {:ok, %{hidx_files: 1, hours: 1, segments: 1}} =
               ActualIndexState.repair_volume(volume,
                 catalog_rebuild_mode: "hour-indexes",
                 camera_name: camera,
                 segment_duration: 4
               )
    else
      assert true
    end
  end
end
