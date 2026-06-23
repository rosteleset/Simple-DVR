defmodule SesameDvr.Retention.TombstoneCleanup do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.RawFileIO

  def enqueue_stale_deletes(%Config{} = config) do
    config
    |> Config.storage_volumes()
    |> Enum.map(&enqueue_volume_stale_deletes/1)
    |> merge_reports()
  end

  def enqueue_volume_stale_deletes(%Volume{} = volume) do
    report = %{hourTombstoneFiles: 0, cameraTombstoneFiles: 0, queuedFiles: 0, queuedDirs: 0}

    volume
    |> enqueue_hour_tombstone_deletes(report)
    |> then(&enqueue_camera_tombstone_deletes(volume, &1))
  end

  defp enqueue_hour_tombstone_deletes(%Volume{} = volume, report) do
    volume
    |> hour_tombstone_index_paths()
    |> Enum.reduce(report, fn index_path, report ->
      case read_tombstone_index(index_path) do
        {:ok, %{deleted_filenames: filenames}} when is_list(filenames) ->
          hour_path = Path.dirname(index_path)

          payload_tasks =
            filenames
            |> Enum.filter(&safe_child_filename?/1)
            |> Enum.map(fn filename -> file_delete_task(Path.join(hour_path, filename)) end)

          queued = enqueue_delete_tasks(payload_tasks ++ [file_delete_task(index_path)])

          report
          |> Map.update!(:hourTombstoneFiles, &(&1 + 1))
          |> Map.update!(:queuedFiles, &(&1 + queued.files))

        _other ->
          report
      end
    end)
  end

  defp enqueue_camera_tombstone_deletes(%Volume{} = volume, report) do
    volume
    |> camera_tombstone_index_paths()
    |> Enum.reduce(report, fn index_path, report ->
      case read_tombstone_index(index_path) do
        {:ok, %{deleted_hours: hour_keys}} when is_list(hour_keys) ->
          camera_path = Path.dirname(index_path)

          dir_tasks =
            hour_keys
            |> Enum.filter(&valid_hour_key?/1)
            |> Enum.map(fn hour_key ->
              dir_delete_task(Path.join([camera_path | String.split(hour_key, "/")]))
            end)

          queued = enqueue_delete_tasks(dir_tasks ++ [file_delete_task(index_path)])

          report
          |> Map.update!(:cameraTombstoneFiles, &(&1 + 1))
          |> Map.update!(:queuedDirs, &(&1 + queued.dirs))
          |> Map.update!(:queuedFiles, &(&1 + queued.files))

        _other ->
          report
      end
    end)
  end

  defp enqueue_delete_tasks([]), do: %{files: 0, dirs: 0}

  defp enqueue_delete_tasks(tasks) do
    case DeleteQueue.enqueue_many(tasks) do
      :ok ->
        accepted_task_counts(tasks)

      {:limited, report} ->
        %{
          files: Map.get(report, :acceptedFiles, 0),
          dirs: Map.get(report, :acceptedDirs, 0)
        }

      {:error, _reason} ->
        %{files: 0, dirs: 0}
    end
  end

  defp accepted_task_counts(tasks) do
    Enum.reduce(tasks, %{files: 0, dirs: 0}, fn
      %{type: :file}, acc ->
        Map.update!(acc, :files, &(&1 + 1))

      %{type: type}, acc when type in [:dir, :empty_dir, :indexed_dir] ->
        Map.update!(acc, :dirs, &(&1 + 1))

      _task, acc ->
        acc
    end)
  end

  defp file_delete_task(path), do: %{type: :file, path: path, bytes: :unknown}
  defp dir_delete_task(path), do: %{type: :dir, path: path, bytes: :unknown}

  defp hour_tombstone_index_paths(%Volume{} = volume) do
    volume
    |> ArchiveStorage.segments_root()
    |> child_dirs()
    |> Enum.flat_map(&child_dirs/1)
    |> Enum.flat_map(&child_dirs/1)
    |> Enum.flat_map(&child_dirs/1)
    |> Enum.flat_map(&child_dirs/1)
    |> Enum.flat_map(fn hour_path ->
      hour_path
      |> safe_ls()
      |> Enum.map(&Path.join(hour_path, &1))
      |> Enum.filter(&hour_tombstone_index_path?/1)
    end)
    |> Enum.uniq()
  end

  defp camera_tombstone_index_paths(%Volume{} = volume) do
    volume
    |> ArchiveStorage.segments_root()
    |> child_dirs()
    |> Enum.flat_map(fn camera_path ->
      camera_path
      |> safe_ls()
      |> Enum.map(&Path.join(camera_path, &1))
      |> Enum.filter(&camera_tombstone_index_path?/1)
    end)
  end

  defp read_tombstone_index(path) do
    if hour_index_tombstone_path?(path) do
      read_hour_tombstone_index(path)
    else
      read_term_tombstone_index(path)
    end
  end

  defp read_hour_tombstone_index(path) do
    case HourIndex.load(Path.dirname(path),
           hour_index_paths: [path],
           validate_loaded_segments: false,
           hour_index_hidx_load_source: :tombstone_cleanup_hour_load
         ) do
      {:ok, index} ->
        if tombstone_index?(index), do: {:ok, index}, else: :error

      _error ->
        read_term_tombstone_index(path)
    end
  end

  defp read_term_tombstone_index(path) do
    with {:ok, body} <- RawFileIO.read(path, source: :tombstone_cleanup_read_index),
         index when is_map(index) <- :erlang.binary_to_term(body),
         true <- tombstone_index?(index) do
      {:ok, index}
    else
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp hour_index_tombstone_path?(path) do
    path
    |> Path.basename()
    |> String.starts_with?(".hour_index.")
  end

  defp hour_tombstone_index_path?(path) do
    name = Path.basename(path)

    String.starts_with?(name, ".hour_index.") and
      String.contains?(name, "retention-shard") and
      (String.ends_with?(name, ".hidx") or String.ends_with?(name, ".term"))
  end

  defp camera_tombstone_index_path?(path) do
    name = Path.basename(path)

    String.starts_with?(name, ".camera_index.") and
      String.contains?(name, "retention-shard") and
      String.ends_with?(name, ".term")
  end

  defp child_dirs(path) do
    path
    |> safe_ls()
    |> Enum.map(&Path.join(path, &1))
    |> Enum.filter(&RawFileIO.dir?(&1, source: :tombstone_cleanup_child_dir_check))
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :tombstone_cleanup_safe_ls) do
      {:ok, entries} -> entries
      {:error, _reason} -> []
    end
  end

  defp tombstone_index?(%{deleted_filenames: filenames}) when is_list(filenames), do: true
  defp tombstone_index?(%{deleted_hours: hour_keys}) when is_list(hour_keys), do: true
  defp tombstone_index?(_index), do: false

  defp safe_child_filename?(filename) when is_binary(filename) do
    Path.basename(filename) == filename and filename not in [".", ".."]
  end

  defp safe_child_filename?(_filename), do: false

  defp valid_hour_key?(hour_key) when is_binary(hour_key) do
    case String.split(hour_key, "/", trim: true) do
      [year, month, day, hour] ->
        fixed_digits?(year, 4) and fixed_digits?(month, 2) and fixed_digits?(day, 2) and
          fixed_digits?(hour, 2)

      _other ->
        false
    end
  end

  defp valid_hour_key?(_hour_key), do: false

  defp fixed_digits?(value, size) do
    byte_size(value) == size and String.match?(value, ~r/^\d+$/)
  end

  defp merge_reports(reports) do
    Enum.reduce(
      reports,
      %{hourTombstoneFiles: 0, cameraTombstoneFiles: 0, queuedFiles: 0, queuedDirs: 0},
      fn
        report, acc when is_map(report) ->
          Map.merge(acc, report, fn _key, left, right -> left + right end)

        _other, acc ->
          acc
      end
    )
  end
end
