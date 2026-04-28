defmodule SimpleMediaServer.DVR.EmsLiteBackfill do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.DVR.EmsLiteMirror
  alias SimpleMediaServer.DVR.StorageLayout

  def run(%Config{} = config, opts \\ []) do
    selected_cameras = selected_cameras(config.cameras, Keyword.get(opts, :cameras, []))
    limit = Keyword.get(opts, :limit)
    dry_run = Keyword.get(opts, :dry_run, true)
    from_unix = Keyword.get(opts, :from_unix)
    to_unix = Keyword.get(opts, :to_unix)

    initial = %{
      dryRun: dry_run,
      limit: limit,
      planned: 0,
      mirrored: 0,
      skipped: 0,
      errors: 0,
      cameras: %{}
    }

    selected_cameras
    |> Enum.reduce_while(initial, fn camera, summary ->
      camera_summary = camera_summary(summary, camera.name)

      config
      |> legacy_segment_paths(camera, from_unix, to_unix)
      |> Enum.reduce_while({summary, camera_summary}, fn path, {summary_acc, camera_acc} ->
        cond do
          limit_reached?(summary_acc, limit) ->
            {:halt, {summary_acc, camera_acc}}

          mirrored_exists?(config, camera, path) ->
            {:cont, {increment(summary_acc, :skipped), increment(camera_acc, :skipped)}}

          dry_run ->
            {:cont, {increment(summary_acc, :planned), increment(camera_acc, :planned)}}

          true ->
            case mirror(config, camera, path) do
              {:ok, _output_path} ->
                {:cont, {increment(summary_acc, :mirrored), increment(camera_acc, :mirrored)}}

              _other ->
                {:cont, {increment(summary_acc, :errors), increment(camera_acc, :errors)}}
            end
        end
      end)
      |> then(fn {summary_acc, camera_acc} ->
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

  defp legacy_segment_paths(%Config{} = config, %Camera{} = camera, from_unix, to_unix) do
    camera_path = Config.segment_camera_path(config, camera.name)

    camera_path
    |> StorageLayout.list_hour_dirs()
    |> Enum.filter(&legacy_hour?/1)
    |> Enum.flat_map(&legacy_hour_segment_paths(camera_path, &1))
    |> Enum.filter(&in_time_range?(&1, camera_path, from_unix, to_unix))
  end

  defp legacy_hour?(%{hour_key: hour_key}) do
    match?([_day, _hour], String.split(hour_key, "/", trim: true))
  end

  defp legacy_hour_segment_paths(camera_path, %{path: hour_path}) do
    case File.ls(hour_path) do
      {:ok, filenames} ->
        filenames
        |> Enum.sort()
        |> Enum.map(&Path.join(hour_path, &1))
        |> Enum.filter(fn path ->
          match?(
            {:ok, %{layout: :legacy_m4s}},
            StorageLayout.segment_entry_from_path(camera_path, path)
          )
        end)

      {:error, _reason} ->
        []
    end
  end

  defp in_time_range?(path, camera_path, from_unix, to_unix) do
    case StorageLayout.segment_entry_from_path(camera_path, path) do
      {:ok, %{unix: unix}} ->
        (is_nil(from_unix) or unix >= from_unix) and (is_nil(to_unix) or unix <= to_unix)

      _other ->
        false
    end
  end

  defp mirrored_exists?(%Config{} = config, %Camera{} = camera, path) do
    case mirrored_output_path(config, camera, path) do
      {:ok, output_path} -> File.regular?(output_path)
      :error -> false
    end
  end

  defp mirrored_output_path(%Config{} = config, %Camera{} = camera, path) do
    camera_path = Config.segment_camera_path(config, camera.name)

    with {:ok, %{layout: :legacy_m4s, unix: unix}} <-
           StorageLayout.segment_entry_from_path(camera_path, path),
         {:ok, relative} <- StorageLayout.ems_lite_relative_for_unix(unix) do
      {:ok, Path.join(camera_path, relative)}
    else
      _other -> :error
    end
  end

  defp mirror(%Config{} = config, %Camera{} = camera, path) do
    config = %{config | ems_lite_mirror_enabled: true}
    camera = %{camera | ems_lite_mirror_enabled: true}

    EmsLiteMirror.mirror_segment(config, camera, path)
  end

  defp camera_summary(summary, camera_name) do
    Map.get(summary.cameras, camera_name, %{
      planned: 0,
      mirrored: 0,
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
    summary.planned + summary.mirrored + summary.errors
  end
end
