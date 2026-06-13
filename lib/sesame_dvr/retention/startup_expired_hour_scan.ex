defmodule SesameDvr.Retention.StartupExpiredHourScan do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.EventLogStore
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO

  @day_ms 24 * 60 * 60 * 1_000
  @default_enqueue_batch_size 1024

  def enqueue_expired_hour_deletes(
        %Config{} = config,
        now_ms \\ System.system_time(:millisecond),
        opts \\ []
      )
      when is_integer(now_ms) and is_list(opts) do
    started_ms = System.monotonic_time(:millisecond)

    if startup_expired_hour_scan_enabled?(opts) do
      report =
        config
        |> do_enqueue_expired_hour_deletes(now_ms, opts)
        |> Map.put(:elapsedMs, elapsed_ms(started_ms))

      log_report(report)
      report
    else
      %{
        enabled: false,
        status: "disabled",
        volumes: 0,
        cameras: 0,
        cameraVolumes: 0,
        expiredHourDirs: 0,
        queuedDirs: 0,
        rejectedDirs: 0,
        enqueueFailures: 0,
        elapsedMs: elapsed_ms(started_ms)
      }
    end
  end

  defp do_enqueue_expired_hour_deletes(%Config{} = config, now_ms, opts) do
    volumes =
      config
      |> Config.storage_volumes()
      |> Enum.filter(&(&1.enabled != false))

    retention_days_limit =
      Keyword.get_lazy(opts, :retention_days_limit, &LicenseGuard.retention_days_limit/0)

    batch_size = enqueue_batch_size(opts)

    Enum.reduce(config.cameras, new_report(volumes), fn
      %Camera{name: camera_name} = camera, report when is_binary(camera_name) ->
        case effective_retention_days(camera.retention_days, retention_days_limit) do
          retention_days when is_number(retention_days) ->
            cutoff_ms = max(now_ms - trunc(retention_days * @day_ms), 0)
            cutoff = cutoff_datetime(cutoff_ms)

            Enum.reduce(volumes, %{report | cameras: report.cameras + 1}, fn volume, acc ->
              scan_camera_volume(acc, volume, camera_name, cutoff, batch_size)
            end)

          _no_retention ->
            report
        end

      _other, report ->
        report
    end)
  end

  defp new_report(volumes) do
    %{
      enabled: true,
      status: "done",
      volumes: length(volumes),
      cameras: 0,
      cameraVolumes: 0,
      expiredHourDirs: 0,
      queuedDirs: 0,
      rejectedDirs: 0,
      enqueueFailures: 0
    }
  end

  defp scan_camera_volume(report, %Volume{} = volume, camera_name, cutoff, batch_size) do
    camera_path = Path.join(ArchiveStorage.segments_root(volume), camera_name)
    tasks = expired_hour_delete_tasks(volume, camera_path, cutoff)

    report
    |> Map.update!(:cameraVolumes, &(&1 + 1))
    |> Map.update!(:expiredHourDirs, &(&1 + length(tasks)))
    |> enqueue_tasks(tasks, batch_size)
  end

  defp scan_camera_volume(report, _volume, _camera_name, _cutoff, _batch_size), do: report

  defp enqueue_tasks(report, [], _batch_size), do: report

  defp enqueue_tasks(report, tasks, batch_size) do
    Enum.reduce(Enum.chunk_every(tasks, batch_size), report, fn batch, acc ->
      case DeleteQueue.enqueue_many(batch) do
        :ok ->
          Map.update!(acc, :queuedDirs, &(&1 + length(batch)))

        {:limited, report} ->
          Logger.warning(
            "retention startup expired hour scan partially enqueued dirs count=#{length(batch)} accepted=#{Map.get(report, :acceptedDirs, 0)} rejected=#{Map.get(report, :rejectedDirs, 0)}"
          )

          acc
          |> Map.update!(:queuedDirs, &(&1 + Map.get(report, :acceptedDirs, 0)))
          |> Map.update!(:rejectedDirs, &(&1 + Map.get(report, :rejectedDirs, 0)))
          |> Map.update!(:enqueueFailures, &(&1 + 1))

        {:error, reason} ->
          Logger.warning(
            "retention startup expired hour scan failed to enqueue dirs count=#{length(batch)} reason=#{inspect(reason)}"
          )

          Map.update!(acc, :enqueueFailures, &(&1 + 1))
      end
    end)
  end

  defp expired_hour_delete_tasks(%Volume{} = volume, camera_path, cutoff) do
    if dir?(camera_path) do
      camera_path
      |> safe_ls()
      |> Enum.flat_map(&expired_year_hour_tasks(volume, camera_path, &1, cutoff))
    else
      []
    end
  end

  defp expired_year_hour_tasks(volume, camera_path, year_name, cutoff) do
    with {:ok, year} <- parse_fixed_int(year_name, 4),
         true <- year <= cutoff.year,
         year_path = Path.join(camera_path, year_name),
         true <- dir?(year_path) do
      year_path
      |> safe_ls()
      |> Enum.flat_map(&expired_month_hour_tasks(volume, year_path, year_name, year, &1, cutoff))
    else
      _other -> []
    end
  end

  defp expired_month_hour_tasks(volume, year_path, year_name, year, month_name, cutoff) do
    with {:ok, month} <- parse_fixed_int(month_name, 2),
         true <- month >= 1 and month <= 12,
         true <- date_prefix_expired_or_boundary?(year, month, cutoff),
         month_path = Path.join(year_path, month_name),
         true <- dir?(month_path) do
      month_path
      |> safe_ls()
      |> Enum.flat_map(
        &expired_day_hour_tasks(
          volume,
          month_path,
          year_name,
          month_name,
          year,
          month,
          &1,
          cutoff
        )
      )
    else
      _other -> []
    end
  end

  defp expired_day_hour_tasks(
         volume,
         month_path,
         year_name,
         month_name,
         year,
         month,
         day_name,
         cutoff
       ) do
    with {:ok, day} <- parse_fixed_int(day_name, 2),
         {:ok, _date} <- Date.new(year, month, day),
         true <- date_prefix_expired_or_boundary?(year, month, day, cutoff),
         day_path = Path.join(month_path, day_name),
         true <- dir?(day_path) do
      day_path
      |> safe_ls()
      |> Enum.flat_map(
        &expired_hour_task(
          volume,
          day_path,
          year_name,
          month_name,
          day_name,
          year,
          month,
          day,
          &1,
          cutoff
        )
      )
    else
      _other -> []
    end
  end

  defp expired_hour_task(
         volume,
         day_path,
         year_name,
         month_name,
         day_name,
         year,
         month,
         day,
         hour_name,
         cutoff
       ) do
    with {:ok, hour} <- parse_fixed_int(hour_name, 2),
         true <- hour >= 0 and hour <= 23,
         true <- hour_fully_expired?(year, month, day, hour, cutoff),
         hour_path = Path.join(day_path, hour_name),
         true <- dir?(hour_path) do
      [
        %{
          type: :dir,
          path: hour_path,
          bytes: :unknown,
          metric: :hour_dir,
          source: :startup_expired_hour_scan,
          io_volume_key: volume_key(volume),
          hour_key: Enum.join([year_name, month_name, day_name, hour_name], "/")
        }
      ]
    else
      _other -> []
    end
  end

  defp date_prefix_expired_or_boundary?(year, month, cutoff) do
    year < cutoff.year or (year == cutoff.year and month <= cutoff.month)
  end

  defp date_prefix_expired_or_boundary?(year, month, day, cutoff) do
    Date.compare(Date.new!(year, month, day), Date.new!(cutoff.year, cutoff.month, cutoff.day)) !=
      :gt
  end

  defp hour_fully_expired?(year, month, day, hour, cutoff) do
    {:ok, hour_start} =
      DateTime.new(Date.new!(year, month, day), Time.new!(hour, 0, 0), "Etc/UTC")

    hour_end_ms = DateTime.to_unix(hour_start, :millisecond) + 60 * 60 * 1_000
    hour_end_ms < cutoff.unix_ms
  end

  defp cutoff_datetime(cutoff_ms) do
    case DateTime.from_unix(cutoff_ms, :millisecond) do
      {:ok, datetime} ->
        %{
          year: datetime.year,
          month: datetime.month,
          day: datetime.day,
          hour: datetime.hour,
          unix_ms: cutoff_ms
        }

      _error ->
        %{year: 1970, month: 1, day: 1, hour: 0, unix_ms: 0}
    end
  end

  defp effective_retention_days(configured_days, license_limit_days) do
    configured_days = RetentionDuration.to_days(configured_days)
    license_limit_days = RetentionDuration.to_days(license_limit_days)

    cond do
      valid_retention_days?(configured_days) and valid_retention_days?(license_limit_days) ->
        min(configured_days, license_limit_days)

      valid_retention_days?(license_limit_days) ->
        license_limit_days

      valid_retention_days?(configured_days) ->
        configured_days

      true ->
        nil
    end
  end

  defp valid_retention_days?(days), do: is_number(days) and days >= 0

  defp parse_fixed_int(value, size) when is_binary(value) and byte_size(value) == size do
    case Integer.parse(value) do
      {parsed, ""} -> {:ok, parsed}
      _other -> :error
    end
  end

  defp parse_fixed_int(_value, _size), do: :error

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp dir?(path) do
    case RawFileIO.stat_optional(path) do
      {:ok, %{type: :directory}} -> true
      _other -> false
    end
  end

  defp volume_key(%Volume{id: id}) when is_binary(id) and id != "", do: {:volume, id}
  defp volume_key(%Volume{root: root}) when is_binary(root), do: {:path, Path.expand(root)}
  defp volume_key(_volume), do: :unknown

  defp enqueue_batch_size(opts) do
    opts
    |> Keyword.get(:enqueue_batch_size, @default_enqueue_batch_size)
    |> normalize_positive_int(@default_enqueue_batch_size)
  end

  defp normalize_positive_int(value, _default) when is_integer(value) and value > 0, do: value

  defp normalize_positive_int(value, default) when is_binary(value) do
    case Integer.parse(value) do
      {parsed, ""} when parsed > 0 -> parsed
      _other -> default
    end
  end

  defp normalize_positive_int(_value, default), do: default

  defp startup_expired_hour_scan_enabled?(opts) do
    case Keyword.fetch(opts, :enabled) do
      {:ok, value} ->
        truthy?(value)

      :error ->
        case System.get_env("SESAME_DVR_RETENTION_STARTUP_EXPIRED_HOUR_SCAN_ENABLED") do
          nil ->
            Application.get_env(:sesame_dvr, :retention_startup_expired_hour_scan_enabled, true) !=
              false

          value ->
            truthy?(value)
        end
    end
  end

  defp truthy?(value) when value in [true, 1, "1", "true", "TRUE", "yes", "YES"], do: true
  defp truthy?(_value), do: false

  defp elapsed_ms(started_ms), do: max(System.monotonic_time(:millisecond) - started_ms, 0)

  defp log_report(%{enabled: true} = report) do
    Logger.info(
      "retention startup expired hour scan finished volumes=#{report.volumes} cameras=#{report.cameras} camera_volumes=#{report.cameraVolumes} expired_hour_dirs=#{report.expiredHourDirs} queued_dirs=#{report.queuedDirs} enqueue_failures=#{report.enqueueFailures} elapsed_ms=#{report.elapsedMs}"
    )

    EventLogStore.append(:info, "Retention startup expired hour scan finished", %{
      source: "retention",
      event: "retention_startup_expired_hour_scan_finished",
      report: report
    })
  end

  defp log_report(_report), do: :ok
end
