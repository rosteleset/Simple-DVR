defmodule SimpleMediaServer.DVR.EmsLiteLegacyPrune do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.StorageLayout

  def prune_path(%Config{} = config, %Camera{} = camera, path, opts \\ [])
      when is_binary(path) do
    min_age_seconds =
      Keyword.get(
        opts,
        :min_age_seconds,
        config.ems_lite_prune_mirrored_legacy_min_age_seconds
      )

    now_unix = Keyword.get(opts, :now_unix, System.system_time(:second))
    archive_camera_path = Config.segment_camera_path(config, camera.name)

    with {:ok, %{layout: :legacy_m4s, unix: unix}} <- legacy_input_entry(config, camera, path),
         true <- prunable?(archive_camera_path, %{unix: unix}, min_age_seconds, now_unix) do
      case File.rm(path) do
        :ok -> :deleted
        {:error, reason} -> {:error, reason}
      end
    else
      _other -> :kept
    end
  end

  defp legacy_input_entry(%Config{} = config, %Camera{} = camera, path) do
    [
      Config.segment_camera_path(config, camera.name),
      Config.ffmpeg_ingest_camera_path(config, camera.name)
    ]
    |> Enum.reduce_while(:ignore, fn input_camera_path, _acc ->
      case StorageLayout.segment_entry_from_path(input_camera_path, path) do
        {:ok, %{layout: :legacy_m4s} = entry} -> {:halt, {:ok, entry}}
        {:ok, %{layout: _other_layout}} -> {:halt, :ignore}
        :ignore -> {:cont, :ignore}
      end
    end)
  end

  def run(%Config{} = config, opts \\ []) do
    selected_cameras = selected_cameras(config.cameras, Keyword.get(opts, :cameras, []))
    limit = Keyword.get(opts, :limit)
    dry_run = Keyword.get(opts, :dry_run, true)
    from_unix = Keyword.get(opts, :from_unix)
    to_unix = Keyword.get(opts, :to_unix)
    min_age_seconds = Keyword.get(opts, :min_age_seconds, 0)
    now_unix = Keyword.get(opts, :now_unix, System.system_time(:second))

    initial = %{
      dryRun: dry_run,
      limit: limit,
      minAgeSeconds: min_age_seconds,
      planned: 0,
      deleted: 0,
      skipped: 0,
      errors: 0,
      cameras: %{}
    }

    selected_cameras
    |> Enum.reduce_while(initial, fn camera, summary ->
      camera_summary = camera_summary(summary, camera.name)

      config
      |> prunable_legacy_segments(camera, from_unix, to_unix, min_age_seconds, now_unix)
      |> Enum.reduce_while({summary, camera_summary}, fn segment, {summary_acc, camera_acc} ->
        cond do
          limit_reached?(summary_acc, limit) ->
            {:halt, {summary_acc, camera_acc}}

          not segment.prunable? ->
            {:cont, {increment(summary_acc, :skipped), increment(camera_acc, :skipped)}}

          dry_run ->
            {:cont, {increment(summary_acc, :planned), increment(camera_acc, :planned)}}

          true ->
            case File.rm(segment.path) do
              :ok ->
                {:cont, {increment(summary_acc, :deleted), increment(camera_acc, :deleted)}}

              {:error, _reason} ->
                {:cont, {increment(summary_acc, :errors), increment(camera_acc, :errors)}}
            end
        end
      end)
      |> then(fn {summary_acc, camera_acc} ->
        if not dry_run and camera_acc.deleted > camera_summary.deleted do
          prune_empty_legacy_dirs(Config.segment_camera_path(config, camera.name))
        end

        next_summary = put_camera_summary(summary_acc, camera.name, camera_acc)

        if limit_reached?(next_summary, limit) do
          {:halt, next_summary}
        else
          {:cont, next_summary}
        end
      end)
    end)
  end

  defp selected_cameras(cameras, []), do: cameras

  defp selected_cameras(cameras, selected_names) do
    selected = MapSet.new(selected_names)
    Enum.filter(cameras, &MapSet.member?(selected, &1.name))
  end

  defp prunable_legacy_segments(
         %Config{} = config,
         %Camera{} = camera,
         from_unix,
         to_unix,
         min_age_seconds,
         now_unix
       ) do
    camera_path = Config.segment_camera_path(config, camera.name)

    camera_path
    |> StorageLayout.list_hour_dirs()
    |> Enum.filter(&legacy_hour?/1)
    |> Enum.flat_map(&legacy_hour_segments(camera_path, &1))
    |> Enum.filter(&in_time_range?(&1, from_unix, to_unix))
    |> Enum.map(fn segment ->
      Map.put(segment, :prunable?, prunable?(camera_path, segment, min_age_seconds, now_unix))
    end)
  end

  defp legacy_hour?(%{hour_key: hour_key}) do
    match?([_day, _hour], String.split(hour_key, "/", trim: true))
  end

  defp legacy_hour_segments(camera_path, %{path: hour_path}) do
    case File.ls(hour_path) do
      {:ok, filenames} ->
        filenames
        |> Enum.sort()
        |> Enum.map(&Path.join(hour_path, &1))
        |> Enum.flat_map(&legacy_segment(camera_path, &1))

      {:error, _reason} ->
        []
    end
  end

  defp legacy_segment(camera_path, path) do
    case StorageLayout.segment_entry_from_path(camera_path, path) do
      {:ok, %{layout: :legacy_m4s, unix: unix}} -> [%{path: path, unix: unix}]
      _other -> []
    end
  end

  defp in_time_range?(%{unix: unix}, from_unix, to_unix) do
    (is_nil(from_unix) or unix >= from_unix) and (is_nil(to_unix) or unix <= to_unix)
  end

  defp prunable?(camera_path, %{unix: unix}, min_age_seconds, now_unix) do
    old_enough? = now_unix - unix >= min_age_seconds

    with true <- old_enough?,
         {:ok, relative} <- StorageLayout.ems_lite_relative_for_unix(unix),
         mirrored_path = Path.join(camera_path, relative),
         true <- File.regular?(mirrored_path) do
      true
    else
      _other -> false
    end
  end

  defp prune_empty_legacy_dirs(camera_path) do
    camera_path
    |> safe_ls()
    |> Enum.each(fn day_name ->
      day_path = Path.join(camera_path, day_name)

      if legacy_day_dir?(day_name) and File.dir?(day_path) do
        day_path
        |> safe_ls()
        |> Enum.each(fn hour_name ->
          hour_path = Path.join(day_path, hour_name)

          if hour_dir?(hour_name) and File.dir?(hour_path) do
            remove_empty_dir(hour_path)
          end
        end)

        remove_empty_dir(day_path)
      end
    end)
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp remove_empty_dir(path) do
    case File.rmdir(path) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp camera_summary(summary, camera_name) do
    Map.get(summary.cameras, camera_name, %{
      planned: 0,
      deleted: 0,
      skipped: 0,
      errors: 0
    })
  end

  defp put_camera_summary(summary, camera_name, camera_summary) do
    %{summary | cameras: Map.put(summary.cameras, camera_name, camera_summary)}
  end

  defp increment(summary, key), do: Map.update!(summary, key, &(&1 + 1))

  defp limit_reached?(_summary, nil), do: false
  defp limit_reached?(summary, limit), do: processed(summary) >= limit

  defp processed(summary) do
    summary.planned + summary.deleted + summary.errors
  end

  defp legacy_day_dir?(value),
    do: is_binary(value) and Regex.match?(~r/^\d{4}-\d{2}-\d{2}$/, value)

  defp hour_dir?(value), do: is_binary(value) and Regex.match?(~r/^\d{2}$/, value)
end
