defmodule SesameDvr.Ingest.ArchiveTargetPlanTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Ingest.ArchiveTargetPlan

  test "builds native camera-segment weighted plan from writable volumes" do
    root = tmp_dir()

    config =
      config(root,
        write_policy: %WritePolicy{
          type: "weighted_round_robin",
          scope: "camera_segment",
          volume_id: "hdd01"
        },
        volumes: [
          %Volume{id: "hdd01", root: Path.join(root, "hdd01"), weight: 1},
          %Volume{id: "hdd02", root: Path.join(root, "hdd02"), weight: 2}
        ]
      )

    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/live"}

    assert %{
             "version" => 1,
             "mode" => "round_robin",
             "initialCursor" => initial_cursor,
             "preview" => preview,
             "volumes" => volumes
           } = ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct")

    assert is_integer(initial_cursor)
    assert initial_cursor in 0..2
    assert preview["mode"] == "archive"
    assert preview["format"] == "mp4"
    assert is_binary(preview["settingsHash"])

    assert Enum.map(volumes, &Map.take(&1, ["id", "root"])) == [
             %{"id" => "hdd01", "root" => Path.join(root, "hdd01")},
             %{"id" => "hdd02", "root" => Path.join(root, "hdd02")},
             %{"id" => "hdd02", "root" => Path.join(root, "hdd02")}
           ]

    assert Enum.all?(volumes, fn volume ->
             is_binary(volume["hourIndexWriterId"]) and
               String.starts_with?(volume["hourIndexWriterId"], volume["id"])
           end)

    assert %{"mode" => "round_robin", "volumes" => live_buffer_volumes} =
             ArchiveTargetPlan.build(config, camera, "archive_fmp4_live_buffer")

    assert Enum.map(live_buffer_volumes, &Map.take(&1, ["id", "root"])) ==
             Enum.map(volumes, &Map.take(&1, ["id", "root"]))

    refute Enum.any?(live_buffer_volumes, &Map.has_key?(&1, "hourIndexWriterId"))
  end

  test "builds sticky single-volume plan for camera-scoped policy" do
    root = tmp_dir()

    config =
      config(root,
        write_policy: %WritePolicy{
          type: "round_robin",
          scope: "camera",
          volume_id: "hdd01"
        },
        volumes: [
          %Volume{id: "hdd01", root: Path.join(root, "hdd01")},
          %Volume{id: "hdd02", root: Path.join(root, "hdd02")}
        ]
      )

    camera = %Camera{name: "cam-sticky", source: "rtsp://example.invalid/live"}

    assert %{"mode" => "single", "volumes" => [%{"id" => id}]} =
             ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct")

    assert id in ["hdd01", "hdd02"]
  end

  test "routes live-only memory buffer plan to configured tmpfs mountpoint" do
    root = tmp_dir()
    tmpfs_root = Path.join(root, "tmpfs-live")
    config = config(root)

    camera = %Camera{
      name: "cam-live-only",
      source: "rtsp://example.invalid/live",
      archive_enabled: false
    }

    with_live_buffer_app_env(
      "memory",
      tmpfs_root,
      fn ->
        assert %{
                 "mode" => "single",
                 "liveBufferSegmentLimit" => 4,
                 "preview" => %{"mode" => "memory_live_buffer", "format" => "mp4"},
                 "volumes" => [%{"id" => id, "root" => ^tmpfs_root} = volume]
               } = ArchiveTargetPlan.build(config, camera, "archive_fmp4_live_buffer")

        assert id == "live-buffer-memory"
        assert volume["memoryAvio"] == true
        refute Map.has_key?(volume, "hourIndexWriterId")
      end,
      4
    )
  end

  test "routes live-only disk buffer plan to per-volume live-buffer roots" do
    root = tmp_dir()

    config =
      config(root,
        write_policy: %WritePolicy{
          type: "weighted_round_robin",
          scope: "camera_segment",
          volume_id: "hdd01"
        },
        volumes: [
          %Volume{id: "hdd01", root: Path.join(root, "hdd01"), weight: 1},
          %Volume{id: "hdd02", root: Path.join(root, "hdd02"), weight: 2}
        ]
      )

    camera = %Camera{
      name: "cam-live-only",
      source: "rtsp://example.invalid/live",
      archive_enabled: false
    }

    with_live_buffer_app_env("disk", Path.join(root, "tmpfs-live"), fn ->
      assert %{"mode" => "round_robin", "volumes" => volumes} =
               ArchiveTargetPlan.build(config, camera, "archive_fmp4_live_buffer")

      assert %{"preview" => %{"mode" => "disk_live_buffer", "format" => "mp4"}} =
               ArchiveTargetPlan.build(config, camera, "archive_fmp4_live_buffer")

      assert Enum.map(volumes, &Map.take(&1, ["id", "root"])) == [
               %{
                 "id" => "live-buffer-disk:hdd01",
                 "root" => Path.join(root, "hdd01/live-buffer")
               },
               %{
                 "id" => "live-buffer-disk:hdd02",
                 "root" => Path.join(root, "hdd02/live-buffer")
               },
               %{
                 "id" => "live-buffer-disk:hdd02",
                 "root" => Path.join(root, "hdd02/live-buffer")
               }
             ]

      refute Enum.any?(volumes, &Map.has_key?(&1, "hourIndexWriterId"))
      refute Enum.any?(volumes, &Map.get(&1, "memoryAvio"))
    end)
  end

  test "does not build native plan for canary/temp/static modes" do
    root = tmp_dir()
    config = config(root)
    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/live"}
    static_camera = %Camera{name: "still", source: "/tmp/still.jpg", archive_enabled: false}

    assert ArchiveTargetPlan.build(config, camera, "archive_fmp4_temp_only") == nil
    assert ArchiveTargetPlan.build(config, camera, "archive_fmp4_discard") == nil
    assert ArchiveTargetPlan.build(config, static_camera, "static_image_live") == nil
  end

  test "omits native preview plan when mp4 previews are disabled" do
    root = tmp_dir()
    config = config(root, preview_mp4_cache_enabled: false)
    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/live"}

    refute Map.has_key?(
             ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct"),
             "preview"
           )
  end

  test "adds native jpeg preview plan when jpeg previews are enabled" do
    root = tmp_dir()
    config = config(root, preview_jpeg_enabled: true, preview_jpeg_scale: "480p")
    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/live"}

    assert %{
             "preview" => %{"format" => "mp4"},
             "jpegPreview" => jpeg_preview
           } = ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct")

    assert jpeg_preview["mode"] == "archive"
    assert jpeg_preview["format"] == "jpg"
    assert jpeg_preview["jpegWidth"] == 480
    assert is_binary(jpeg_preview["settingsHash"])
  end

  test "passes native cidx materializer flag to native plan" do
    previous = Application.fetch_env(:sesame_dvr, :native_cidx_materializer_enabled)
    root = tmp_dir()
    config = config(root)
    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/live"}

    try do
      Application.put_env(:sesame_dvr, :native_cidx_materializer_enabled, true)

      assert %{"nativeCidxMaterializer" => true} =
               ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct")

      Application.put_env(:sesame_dvr, :native_cidx_materializer_enabled, false)

      assert %{"nativeCidxMaterializer" => false} =
               ArchiveTargetPlan.build(config, camera, "archive_fmp4_direct")
    after
      restore_app_env(:native_cidx_materializer_enabled, previous)
    end
  end

  defp config(root, opts \\ []) do
    volumes =
      Keyword.get(opts, :volumes, [
        %Volume{id: "hdd01", root: Path.join(root, "hdd01")}
      ])

    write_policy =
      Keyword.get(opts, :write_policy, %WritePolicy{
        type: "single",
        scope: "camera",
        volume_id: "hdd01"
      })

    %Config{
      dvr_root: Path.join(root, "legacy"),
      preview_enabled: Keyword.get(opts, :preview_enabled, true),
      preview_mp4_cache_enabled: Keyword.get(opts, :preview_mp4_cache_enabled, true),
      preview_jpeg_enabled: Keyword.get(opts, :preview_jpeg_enabled, false),
      preview_jpeg_scale: Keyword.get(opts, :preview_jpeg_scale, "320p"),
      preview_duration: Keyword.get(opts, :preview_duration, 0.2),
      preview_min_interval_ms: Keyword.get(opts, :preview_min_interval_ms, 60_000),
      storage: %Storage{
        mode: "multi_volume",
        volumes: volumes,
        write_policy: write_policy
      }
    }
  end

  defp tmp_dir do
    Path.join(
      System.tmp_dir!(),
      "sesame_archive_target_plan_#{System.unique_integer([:positive])}"
    )
  end

  defp with_live_buffer_app_env(mode, tmpfs_root, fun, segment_count \\ :unset) do
    previous_mode = Application.fetch_env(:sesame_dvr, :live_buffer_mode)
    previous_root = Application.fetch_env(:sesame_dvr, :live_buffer_tmpfs_root)
    previous_segment_count = Application.fetch_env(:sesame_dvr, :live_buffer_segment_count)

    try do
      Application.put_env(:sesame_dvr, :live_buffer_mode, mode)
      Application.put_env(:sesame_dvr, :live_buffer_tmpfs_root, tmpfs_root)

      if is_integer(segment_count) do
        Application.put_env(:sesame_dvr, :live_buffer_segment_count, segment_count)
      end

      fun.()
    after
      restore_app_env(:live_buffer_mode, previous_mode)
      restore_app_env(:live_buffer_tmpfs_root, previous_root)
      restore_app_env(:live_buffer_segment_count, previous_segment_count)
    end
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
