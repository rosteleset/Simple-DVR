defmodule SesameDvr.Retention.TmpCleanup do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.RawFileIO

  @export_tmp_globs ["archive_*.mp4", "timelapse_*.mp4"]
  @startup_tmp_globs [
    "artifact-*",
    "sesame-dvr-artifact-*",
    "sesame-dvr-release-test-*",
    "sesame-dvr-install-backup-*",
    "sesame-dvr-release-tmp-preflight-*",
    "sesame-dvr-release-tmp-fingerprint-*",
    "post-update-*.json",
    "pre-update-*.json",
    "side-retention-*.json",
    "*ingest-only*.jsonl",
    "ingest_only_sampler.exs",
    "movflags-test*"
  ]

  @default_export_min_age_ms :timer.hours(2)
  @default_startup_min_age_ms :timer.hours(2)
  @default_max_entries 5_000
  @unix_epoch_seconds :calendar.datetime_to_gregorian_seconds({{1970, 1, 1}, {0, 0, 0}})

  def enqueue_export_tmp_deletes(%Config{} = config, opts \\ []) do
    root = tmp_root(config)
    now_ms = Keyword.get_lazy(opts, :now_ms, fn -> System.system_time(:millisecond) end)

    min_age_ms =
      option_ms(
        opts,
        :min_age_ms,
        "SESAME_DVR_EXPORT_TMP_CLEANUP_MIN_AGE_MS",
        :export_tmp_cleanup_min_age_ms,
        @default_export_min_age_ms
      )

    max_entries = max_entries(opts)

    {entries, list_error, truncated?} = tmp_entries(root, max_entries)

    {tasks, skipped_fresh, errors} =
      entries
      |> Enum.filter(&glob_match?(&1.name, @export_tmp_globs))
      |> Enum.reduce({[], 0, 0}, fn entry, {tasks, skipped_fresh, errors} ->
        case old_regular_file?(entry, now_ms, min_age_ms) do
          {:ok, true} ->
            task = %{
              type: :file,
              path: entry.path,
              bytes: entry.stat.size,
              metric: :export_tmp
            }

            {[task | tasks], skipped_fresh, errors}

          {:ok, false} ->
            {tasks, skipped_fresh + 1, errors}

          {:error, _reason} ->
            {tasks, skipped_fresh, errors + 1}
        end
      end)

    tasks = Enum.reverse(tasks)
    enqueue_result = enqueue_delete_tasks(tasks, opts)
    accepted_tasks = accepted_delete_tasks(tasks, enqueue_result)

    report = %{
      tmpRoot: root,
      exportQueuedFiles: length(accepted_tasks),
      exportQueuedBytes: sum_task_bytes(accepted_tasks),
      exportRejectedFiles: max(length(tasks) - length(accepted_tasks), 0),
      exportSkippedFresh: skipped_fresh,
      exportErrors: errors,
      exportListError: list_error,
      exportTruncated: truncated?,
      exportEnqueueResult: enqueue_result
    }

    maybe_log_export_report(report)
    report
  end

  def cleanup_startup_tmp(%Config{} = config, opts \\ []) do
    root = tmp_root(config)
    now_ms = Keyword.get_lazy(opts, :now_ms, fn -> System.system_time(:millisecond) end)

    min_age_ms =
      option_ms(
        opts,
        :min_age_ms,
        "SESAME_DVR_TMP_STARTUP_CLEANUP_MIN_AGE_MS",
        :tmp_startup_cleanup_min_age_ms,
        @default_startup_min_age_ms
      )

    max_entries = max_entries(opts)
    {entries, list_error, truncated?} = tmp_entries(root, max_entries)

    report =
      entries
      |> Enum.filter(&glob_match?(&1.name, @startup_tmp_globs))
      |> Enum.reduce(
        %{
          tmpRoot: root,
          startupDeleted: 0,
          startupDeletedBytes: 0,
          startupSkippedFresh: 0,
          startupErrors: 0,
          startupListError: list_error,
          startupTruncated: truncated?
        },
        fn entry, acc ->
          case old_entry?(entry, now_ms, min_age_ms) do
            {:ok, true} -> delete_startup_entry(entry, acc)
            {:ok, false} -> Map.update!(acc, :startupSkippedFresh, &(&1 + 1))
            {:error, _reason} -> Map.update!(acc, :startupErrors, &(&1 + 1))
          end
        end
      )

    maybe_log_startup_report(report)
    report
  end

  def tmp_root(%Config{dvr_root: root}) when is_binary(root),
    do: Path.expand(Path.join(root, "tmp"))

  def tmp_root(_config), do: Path.expand("/var/dvr/tmp")

  defp tmp_entries(root, max_entries) do
    case RawFileIO.ls(root) do
      {:ok, names} ->
        truncated? = length(names) > max_entries

        names =
          names
          |> Enum.sort()
          |> Enum.take(max_entries)

        entries =
          names
          |> Enum.map(&entry(root, &1))
          |> Enum.reject(&is_nil/1)

        {entries, nil, truncated?}

      {:error, :enoent} ->
        {[], nil, false}

      {:error, reason} ->
        {[], inspect(reason), false}
    end
  end

  defp entry(root, name) when is_binary(name) do
    path = Path.join(root, name)

    case RawFileIO.stat(path) do
      {:ok, stat} -> %{name: name, path: path, stat: stat}
      {:error, _reason} -> nil
    end
  end

  defp old_regular_file?(%{stat: %{type: :regular}} = entry, now_ms, min_age_ms),
    do: old_entry?(entry, now_ms, min_age_ms)

  defp old_regular_file?(_entry, _now_ms, _min_age_ms), do: {:ok, false}

  defp old_entry?(%{stat: %{mtime: mtime}}, now_ms, min_age_ms) do
    case mtime_ms(mtime) do
      {:ok, value} -> {:ok, value <= now_ms - min_age_ms}
      {:error, _reason} = error -> error
    end
  end

  defp mtime_ms({date, time}) do
    seconds = :calendar.datetime_to_gregorian_seconds({date, time}) - @unix_epoch_seconds
    {:ok, seconds * 1_000}
  rescue
    _error -> {:error, :bad_mtime}
  end

  defp mtime_ms(_mtime), do: {:error, :bad_mtime}

  defp delete_startup_entry(%{path: path, stat: %{type: :directory}}, acc) do
    case RawFileIO.rm_rf(path, io_lane: :delete_dir) do
      result when result in [:ok, :missing] -> mark_startup_deleted(acc, 0)
      {:error, _reason} -> Map.update!(acc, :startupErrors, &(&1 + 1))
    end
  end

  defp delete_startup_entry(%{path: path, stat: %{size: size}}, acc) do
    case RawFileIO.rm(path, io_lane: :delete_file) do
      result when result in [:ok, :missing] -> mark_startup_deleted(acc, size)
      {:error, _reason} -> Map.update!(acc, :startupErrors, &(&1 + 1))
    end
  end

  defp mark_startup_deleted(acc, bytes) do
    acc
    |> Map.update!(:startupDeleted, &(&1 + 1))
    |> Map.update!(:startupDeletedBytes, &(&1 + max(bytes || 0, 0)))
  end

  defp enqueue_delete_tasks([], _opts), do: :ok

  defp enqueue_delete_tasks(tasks, opts) do
    fun = Keyword.get(opts, :delete_queue_fun, &DeleteQueue.enqueue_many/1)
    fun.(tasks)
  end

  defp accepted_delete_tasks(tasks, :ok), do: tasks

  defp accepted_delete_tasks(tasks, {:limited, %{rejected: rejected}}) when is_list(rejected) do
    rejected_keys =
      rejected
      |> Enum.map(&task_identity/1)
      |> MapSet.new()

    Enum.reject(tasks, &(task_identity(&1) in rejected_keys))
  end

  defp accepted_delete_tasks(_tasks, {:limited, _report}), do: []
  defp accepted_delete_tasks(_tasks, {:error, _reason}), do: []
  defp accepted_delete_tasks(_tasks, _other), do: []

  defp task_identity(%{type: type, path: path}), do: {type, path}
  defp task_identity(task), do: task

  defp max_entries(opts) do
    opts
    |> Keyword.get(
      :max_entries,
      env_or_app_int(
        "SESAME_DVR_TMP_CLEANUP_MAX_ENTRIES",
        :tmp_cleanup_max_entries,
        @default_max_entries
      )
    )
    |> normalize_int(@default_max_entries, 1)
  end

  defp option_ms(opts, key, env_name, app_key, default) do
    opts
    |> Keyword.get(key, env_or_app_int(env_name, app_key, default))
    |> normalize_int(default, 0)
  end

  defp env_or_app_int(env_name, app_key, default) do
    case System.get_env(env_name) do
      nil -> Application.get_env(:sesame_dvr, app_key, default)
      value -> value
    end
  end

  defp normalize_int(value, _default, min) when is_integer(value) and value >= min, do: value

  defp normalize_int(value, default, min) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed >= min -> parsed
      _other -> default
    end
  end

  defp normalize_int(_value, default, _min), do: default

  defp glob_match?(name, globs) do
    Enum.any?(globs, fn glob ->
      glob
      |> glob_regex()
      |> Regex.match?(name)
    end)
  end

  defp glob_regex(glob) do
    source =
      glob
      |> Regex.escape()
      |> String.replace("\\*", ".*")
      |> String.replace("\\?", ".")

    Regex.compile!("^#{source}$")
  end

  defp sum_task_bytes(tasks) do
    Enum.reduce(tasks, 0, fn
      %{bytes: bytes}, acc when is_integer(bytes) and bytes > 0 -> acc + bytes
      _task, acc -> acc
    end)
  end

  defp maybe_log_export_report(%{exportQueuedFiles: 0, exportErrors: 0, exportListError: nil}),
    do: :ok

  defp maybe_log_export_report(report) do
    Logger.info(
      "tmp export cleanup queued files=#{report.exportQueuedFiles} bytes=#{report.exportQueuedBytes} skipped_fresh=#{report.exportSkippedFresh} errors=#{report.exportErrors} list_error=#{inspect(report.exportListError)} enqueue_result=#{inspect(report.exportEnqueueResult)}"
    )
  end

  defp maybe_log_startup_report(%{startupDeleted: 0, startupErrors: 0, startupListError: nil}),
    do: :ok

  defp maybe_log_startup_report(report) do
    Logger.info(
      "tmp startup cleanup deleted=#{report.startupDeleted} bytes=#{report.startupDeletedBytes} skipped_fresh=#{report.startupSkippedFresh} errors=#{report.startupErrors} list_error=#{inspect(report.startupListError)}"
    )
  end
end
