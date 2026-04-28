defmodule SimpleMediaServer.Retention.Cleaner do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.EmsLiteLegacyPrune
  alias SimpleMediaServer.DVR.SegmentIndex
  alias SimpleMediaServer.DVR.StorageLayout
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.EventLogStore

  @day_ms 24 * 60 * 60 * 1_000
  @preview_file_regex ~r/^(\d{8})_(\d{4})_preview\.mp4$/

  def cleanup(dvr_root, cameras) do
    cleanup(dvr_root, cameras, System.system_time(:millisecond))
  end

  def cleanup(dvr_root, cameras, now_ms) when is_integer(now_ms) do
    Enum.each(cameras, fn
      %Camera{} = camera -> cleanup_camera(dvr_root, camera, now_ms)
      _other -> :ok
    end)

    :ok
  end

  def cleanup_previews(previews_root, cameras) do
    cleanup_previews(previews_root, cameras, System.system_time(:millisecond))
  end

  def cleanup_previews(previews_root, cameras, now_ms) when is_integer(now_ms) do
    Enum.each(cameras, fn
      %Camera{} = camera -> cleanup_preview_camera(previews_root, camera, now_ms)
      _other -> :ok
    end)

    :ok
  end

  def cleanup_mirrored_legacy(%Config{} = config) do
    cleanup_mirrored_legacy(config, System.system_time(:millisecond))
  end

  def cleanup_mirrored_legacy(
        %Config{ems_lite_prune_mirrored_legacy_enabled: true} = config,
        now_ms
      )
      when is_integer(now_ms) do
    camera_names =
      config.cameras
      |> Enum.filter(&Config.ems_lite_mirror_enabled?(config, &1))
      |> Enum.map(& &1.name)

    if camera_names == [] do
      :ok
    else
      config
      |> EmsLiteLegacyPrune.run(
        cameras: camera_names,
        dry_run: false,
        min_age_seconds: config.ems_lite_prune_mirrored_legacy_min_age_seconds,
        now_unix: div(now_ms, 1_000)
      )
      |> log_mirrored_legacy_cleanup()
    end

    :ok
  end

  def cleanup_mirrored_legacy(%Config{} = _config, now_ms) when is_integer(now_ms), do: :ok

  defp cleanup_camera(_dvr_root, %Camera{retention_days: retention_days}, _now_ms)
       when not is_number(retention_days) or retention_days < 0 do
    :ok
  end

  defp cleanup_camera(
         dvr_root,
         %Camera{name: camera_name, retention_days: retention_days},
         now_ms
       ) do
    base_dir = Path.join(dvr_root, camera_name)
    retention_ms = trunc(retention_days * @day_ms)

    deleted? =
      if File.dir?(base_dir) do
        deleted? =
          base_dir
          |> StorageLayout.list_hour_dirs()
          |> Enum.reduce(false, fn hour_dir, deleted? ->
            cleanup_archive_hour(hour_dir, retention_ms, now_ms) or deleted?
          end)

        prune_empty_child_dirs(base_dir)
        deleted?
      else
        false
      end

    if deleted? do
      EventLogStore.append(
        :info,
        "Retention cleanup deleted expired archive data: #{camera_name}",
        %{
          source: "retention",
          event: "retention_deleted",
          camera: camera_name,
          retentionDays: retention_days
        }
      )

      SegmentIndex.archive_changed(camera_name, :retention_deleted)
    end
  end

  defp cleanup_preview_camera(_previews_root, %Camera{retention_days: retention_days}, _now_ms)
       when not is_number(retention_days) or retention_days < 0 do
    :ok
  end

  defp cleanup_preview_camera(
         previews_root,
         %Camera{name: camera_name, retention_days: retention_days},
         now_ms
       ) do
    base_dir = Path.join(previews_root, camera_name)
    retention_ms = trunc(retention_days * @day_ms)

    deleted? =
      if File.dir?(base_dir) do
        base_dir
        |> safe_ls()
        |> Enum.reduce(false, fn day_name, deleted? ->
          cleanup_preview_day(base_dir, day_name, retention_ms, now_ms) or deleted?
        end)
      else
        false
      end

    if deleted? do
      EventLogStore.append(
        :info,
        "Retention cleanup deleted expired preview data: #{camera_name}",
        %{
          source: "retention",
          event: "retention_previews_deleted",
          camera: camera_name,
          retentionDays: retention_days
        }
      )
    end
  end

  defp cleanup_archive_hour(%{hour_key: hour_key, path: hour_path}, retention_ms, now_ms) do
    case StorageLayout.hour_end_ms(hour_key) do
      {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
        rm_rf_deleted?(hour_path)

      {:ok, _hour_end_ms} ->
        hour_path
        |> safe_ls()
        |> Enum.reduce(false, fn file_name, deleted? ->
          cleanup_segment(hour_path, file_name, retention_ms, now_ms) or deleted?
        end)

      {:error, _reason} ->
        false
    end
  end

  defp cleanup_segment(hour_path, file_name, retention_ms, now_ms) do
    segment_path = Path.join(hour_path, file_name)

    if File.regular?(segment_path) do
      case Timestamps.parse_segment_filename(file_name) do
        {:ok, segment_unix} when now_ms - segment_unix * 1_000 > retention_ms ->
          File.rm(segment_path) == :ok

        _other ->
          false
      end
    else
      false
    end
  end

  defp cleanup_preview_day(base_dir, day_name, retention_ms, now_ms) do
    day_path = Path.join(base_dir, day_name)

    if File.dir?(day_path) and String.match?(day_name, ~r/^\d{4}-\d{2}-\d{2}$/) do
      case day_end_ms(day_name) do
        {:ok, day_end_ms} when now_ms - day_end_ms > retention_ms ->
          rm_rf_deleted?(day_path)

        {:ok, _day_end_ms} ->
          deleted? =
            day_path
            |> safe_ls()
            |> Enum.reduce(false, fn hour_name, deleted? ->
              cleanup_preview_hour(day_path, day_name, hour_name, retention_ms, now_ms) or
                deleted?
            end)

          remove_empty_dir(day_path)
          deleted?

        {:error, _reason} ->
          false
      end
    else
      false
    end
  end

  defp cleanup_preview_hour(day_path, day_name, hour_name, retention_ms, now_ms) do
    hour_path = Path.join(day_path, hour_name)

    if File.dir?(hour_path) and String.match?(hour_name, ~r/^\d{2}$/) do
      case hour_end_ms(day_name, hour_name) do
        {:ok, hour_end_ms} when now_ms - hour_end_ms > retention_ms ->
          rm_rf_deleted?(hour_path)

        {:ok, _hour_end_ms} ->
          deleted? =
            hour_path
            |> safe_ls()
            |> Enum.reduce(false, fn file_name, deleted? ->
              cleanup_preview_file(hour_path, file_name, retention_ms, now_ms) or deleted?
            end)

          remove_empty_dir(hour_path)
          deleted?

        {:error, _reason} ->
          false
      end
    else
      false
    end
  end

  defp cleanup_preview_file(hour_path, file_name, retention_ms, now_ms) do
    preview_path = Path.join(hour_path, file_name)

    if File.regular?(preview_path) do
      case preview_unix(file_name) do
        {:ok, preview_unix} when now_ms - preview_unix * 1_000 > retention_ms ->
          File.rm(preview_path) == :ok

        _other ->
          false
      end
    else
      false
    end
  end

  defp log_mirrored_legacy_cleanup(%{cameras: cameras} = summary) when is_map(cameras) do
    Enum.each(cameras, fn {camera_name, camera_summary} ->
      deleted = Map.get(camera_summary, :deleted, 0)
      errors = Map.get(camera_summary, :errors, 0)

      if deleted > 0 do
        EventLogStore.append(
          :info,
          "EMS-lite cleanup pruned mirrored legacy archive data: #{camera_name}",
          %{
            source: "retention",
            event: "ems_lite_legacy_pruned",
            camera: camera_name,
            deleted: deleted,
            skipped: Map.get(camera_summary, :skipped, 0),
            minAgeSeconds: Map.get(summary, :minAgeSeconds)
          }
        )

        SegmentIndex.archive_changed(camera_name, :ems_lite_legacy_pruned)
      end

      if errors > 0 do
        EventLogStore.append(
          :warning,
          "EMS-lite cleanup failed to prune some mirrored legacy archive data: #{camera_name}",
          %{
            source: "retention",
            event: "ems_lite_legacy_prune_failed",
            camera: camera_name,
            errors: errors
          }
        )
      end
    end)
  end

  defp log_mirrored_legacy_cleanup(_summary), do: :ok

  defp rm_rf_deleted?(path) do
    case File.rm_rf(path) do
      {:ok, [_deleted | _rest]} -> true
      _other -> false
    end
  end

  defp day_end_ms(day_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, 23, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_day}
    end
  end

  defp hour_end_ms(day_name, hour_name) do
    with [year, month, day] <- String.split(day_name, "-", trim: true),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour_name),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, 59, 59),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix * 1_000 + 999}
    else
      _other -> {:error, :bad_hour}
    end
  end

  defp preview_unix(file_name) do
    with [date, hm] <- Regex.run(@preview_file_regex, file_name, capture: :all_but_first),
         <<year::binary-size(4), month::binary-size(2), day::binary-size(2)>> <- date,
         <<hour::binary-size(2), minute::binary-size(2)>> <- hm,
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, minute, 0),
         {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
      {:ok, unix}
    else
      _other -> {:error, :bad_preview}
    end
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end

  defp remove_empty_dir(path) do
    case File.rmdir(path) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp prune_empty_child_dirs(base_dir) do
    if File.dir?(base_dir) do
      base_dir
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(base_dir, entry)) end)
    end
  end

  defp prune_empty_dir(path) do
    if File.dir?(path) do
      path
      |> safe_ls()
      |> Enum.each(fn entry -> prune_empty_dir(Path.join(path, entry)) end)

      remove_empty_dir(path)
    end
  end
end
