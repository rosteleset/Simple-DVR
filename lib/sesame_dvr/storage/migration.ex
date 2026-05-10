defmodule SesameDvr.Storage.Migration do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeStatus

  @commands [
    :audit,
    :rebuild_catalog,
    :rebuild_hour_indexes,
    :smoke,
    :reverse_merge_report,
    :reverse_merge
  ]

  def run(config, command, opts \\ [])

  def run(%Config{} = config, command, opts) when command in @commands do
    case command do
      :smoke -> storage_smoke(config, opts)
      :reverse_merge_report -> reverse_merge_report(config, opts)
      :reverse_merge -> reverse_merge(config, opts)
      _other -> run_catalog_command(config, command, opts)
    end
  end

  def run(%Config{}, command, _opts), do: {:error, {:unknown_command, command}}

  defp run_catalog_command(%Config{} = config, command, opts) do
    write? = write?(command, opts)
    include_legacy? = Keyword.get(opts, :include_implicit_legacy?, false)

    report =
      opts
      |> Keyword.put(:write, write?)
      |> Keyword.put(:include_implicit_legacy?, include_legacy?)
      |> then(&CatalogAudit.audit(config, &1))

    {:ok,
     report
     |> Map.put(:command, command)
     |> Map.put(:dryRun, not write?)
     |> Map.put(:includeImplicitLegacy, include_legacy?)}
  end

  defp reverse_merge_report(%Config{} = config, opts) do
    {:ok, %{report: report}} = reverse_merge_plan(config, opts)
    {:ok, report}
  end

  defp storage_smoke(%Config{} = config, opts) do
    started_at = DateTime.utc_now()

    status_snapshot =
      Keyword.get_lazy(opts, :status_snapshot, fn -> VolumeStatus.snapshot(config, opts) end)

    opts =
      opts
      |> Keyword.put(:status_snapshot, status_snapshot)
      |> Keyword.put(:write, false)
      |> Keyword.put(:include_implicit_legacy?, true)

    audit = CatalogAudit.audit(config, opts)
    camera_reports = Enum.map(config.cameras, &smoke_camera(config, &1, opts))

    volume_status_summary = volume_status_summary(status_snapshot)

    production_readiness = production_readiness(status_snapshot)

    report = %{
      command: :smoke,
      dryRun: true,
      status: smoke_status(audit, camera_reports),
      startedAt: DateTime.to_iso8601(started_at),
      completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      mode: Config.storage(config).mode,
      volumeStatus: volume_status_summary,
      productionReadiness: production_readiness,
      summary: smoke_summary(audit, camera_reports, status_snapshot),
      volumes: audit.volumes,
      cameras: camera_reports
    }

    {:ok, report}
  end

  defp smoke_camera(%Config{} = config, camera, opts) do
    ranges = CatalogReader.ranges(config, camera.name, opts)
    latest = CatalogReader.latest_entry(config, camera.name, opts)
    gaps = CatalogReader.gap_reasons(config, camera.name, opts)
    latest_path = latest && Map.get(latest, :full_path)
    latest_path_exists = is_binary(latest_path) and File.regular?(latest_path)

    %{
      name: camera.name,
      enabled: camera.enabled,
      status: smoke_camera_status(camera, ranges, latest, latest_path_exists),
      ranges: length(ranges),
      rangeSeconds: ranges |> Enum.map(&Map.get(&1, :duration, 0)) |> Enum.sum(),
      latestUnix: latest && Map.get(latest, :unix),
      latestRelative: latest && Map.get(latest, :relative),
      latestVolumeId: latest && Map.get(latest, :volume_id),
      latestPath: latest_path,
      latestPathExists: latest_path_exists,
      gapCount: length(gaps),
      gaps: gaps
    }
  end

  defp smoke_camera_status(%{enabled: false}, _ranges, _latest, _latest_path_exists),
    do: "disabled"

  defp smoke_camera_status(_camera, _ranges, %{full_path: full_path}, false)
       when is_binary(full_path),
       do: "missing_latest_file"

  defp smoke_camera_status(_camera, ranges, nil, _latest_path_exists) do
    if ranges == [], do: "no_archive", else: "stale_catalog"
  end

  defp smoke_camera_status(_camera, _ranges, _latest, _latest_path_exists), do: "ok"

  defp smoke_status(audit, camera_reports) do
    cond do
      audit.status == "error" -> "error"
      Enum.any?(camera_reports, &(&1.status == "missing_latest_file")) -> "error"
      Enum.any?(camera_reports, &(&1.status == "stale_catalog")) -> "error"
      Enum.any?(camera_reports, &(&1.status == "no_archive")) -> "warning"
      Enum.any?(camera_reports, &(&1.gapCount > 0)) -> "warning"
      true -> "ok"
    end
  end

  defp smoke_summary(audit, camera_reports, status_snapshot) do
    volume_status_summary = volume_status_summary(status_snapshot)

    %{
      volumes: Map.get(volume_status_summary, :total, 0),
      onlineVolumes: Map.get(volume_status_summary, :online, 0),
      writableVolumes: Map.get(volume_status_summary, :writable, 0),
      auditedVolumes: get_in(audit, [:summary, :audited]) || 0,
      skippedVolumes: get_in(audit, [:summary, :skipped]) || 0,
      auditErrors: get_in(audit, [:summary, :errors]) || 0,
      hours: get_in(audit, [:summary, :hours]) || 0,
      segments: get_in(audit, [:summary, :segments]) || 0,
      retentionPending: get_in(audit, [:summary, :retentionPending]) || 0,
      cameras: length(camera_reports),
      enabledCameras: Enum.count(camera_reports, & &1.enabled),
      camerasWithArchive: Enum.count(camera_reports, &(&1.ranges > 0)),
      camerasWithoutArchive: Enum.count(camera_reports, &(&1.status == "no_archive")),
      camerasWithGaps: Enum.count(camera_reports, &(&1.gapCount > 0)),
      staleCatalogCameras: Enum.count(camera_reports, &(&1.status == "stale_catalog")),
      missingLatestFiles: Enum.count(camera_reports, &(&1.status == "missing_latest_file"))
    }
  end

  defp volume_status_summary(%{summary: summary}) when is_map(summary), do: summary

  defp volume_status_summary(%{volumes: volumes}) when is_list(volumes) do
    %{
      total: length(volumes),
      online: Enum.count(volumes, &Map.get(&1, :online)),
      writable: Enum.count(volumes, &Map.get(&1, :writable))
    }
  end

  defp volume_status_summary(_status_snapshot), do: %{}

  defp production_readiness(%{volumes: volumes}) when is_list(volumes) do
    enabled = Enum.filter(volumes, &volume_enabled?/1)
    online = Enum.filter(enabled, &Map.get(&1, :online))
    writable = Enum.filter(enabled, &Map.get(&1, :writable))
    exact_mountpoints = Enum.filter(enabled, &Map.get(&1, :exactMountpoint))
    filesystem_groups = filesystem_groups(enabled)

    shared_filesystems =
      Enum.filter(filesystem_groups, &(length(Map.get(&1, :volumeIds, [])) > 1))

    reasons =
      []
      |> maybe_reason(length(enabled) < 2, "less_than_two_enabled_volumes")
      |> maybe_reason(length(online) < 2, "less_than_two_online_volumes")
      |> maybe_reason(length(writable) < 2, "less_than_two_writable_volumes")
      |> maybe_reason(
        length(exact_mountpoints) < length(enabled),
        "volumes_are_not_exact_mountpoints"
      )
      |> maybe_reason(shared_filesystems != [], "volumes_share_filesystem")
      |> maybe_reason(filesystem_groups == [], "volume_filesystem_unknown")

    %{
      ready: reasons == [],
      reasons: Enum.reverse(reasons),
      requiredVolumes: 2,
      enabledVolumes: length(enabled),
      onlineVolumes: length(online),
      writableVolumes: length(writable),
      exactMountpointVolumes: length(exact_mountpoints),
      distinctFilesystems: length(filesystem_groups),
      sharedFilesystemGroups: shared_filesystems
    }
  end

  defp production_readiness(_status_snapshot) do
    %{
      ready: false,
      reasons: ["volume_status_unavailable"],
      requiredVolumes: 2,
      enabledVolumes: 0,
      onlineVolumes: 0,
      writableVolumes: 0,
      exactMountpointVolumes: 0,
      distinctFilesystems: 0,
      sharedFilesystemGroups: []
    }
  end

  defp volume_enabled?(volume), do: Map.get(volume, :enabled, true)

  defp filesystem_groups(volumes) do
    volumes
    |> Enum.group_by(&Map.get(&1, :filesystem))
    |> Enum.reject(fn {filesystem, _volumes} -> is_nil(filesystem) or filesystem == "" end)
    |> Enum.map(fn {filesystem, grouped} ->
      %{
        filesystem: filesystem,
        volumeIds: grouped |> Enum.map(&Map.get(&1, :id)) |> Enum.reject(&is_nil/1) |> Enum.sort()
      }
    end)
    |> Enum.sort_by(& &1.filesystem)
  end

  defp maybe_reason(reasons, true, reason), do: [reason | reasons]
  defp maybe_reason(reasons, false, _reason), do: reasons

  defp reverse_merge(%Config{} = config, opts) do
    {:ok, %{report: report, segments: segments, target_volume: target_volume}} =
      reverse_merge_plan(config, opts)

    cond do
      is_nil(target_volume) ->
        {:error, :target_volume_not_found}

      report.status == "conflict" ->
        {:ok,
         report
         |> Map.put(:command, :reverse_merge)
         |> Map.put(:dryRun, false)
         |> Map.put(:copied, [])
         |> Map.put(:kept, [])
         |> Map.put(:copyErrors, [])}

      active_writes = blocking_active_writes(config, opts) ->
        {:ok,
         report
         |> Map.put(:command, :reverse_merge)
         |> Map.put(:dryRun, false)
         |> Map.put(:status, "active_writes")
         |> Map.put(:activeWrites, active_writes)
         |> Map.put(:copied, [])
         |> Map.put(:kept, [])
         |> Map.put(:copyErrors, [])}

      true ->
        copy_results = copy_reverse_merge_segments(target_volume, segments)
        copy_errors = Enum.filter(copy_results, &match?({:error, _}, &1))

        if copy_errors == [] do
          _ = GlobalCatalog.rebuild(target_volume, opts)
        end

        {:ok,
         report
         |> Map.put(:command, :reverse_merge)
         |> Map.put(:dryRun, false)
         |> Map.put(:status, if(copy_errors == [], do: "ok", else: "error"))
         |> Map.put(:copied, copied_segments(copy_results))
         |> Map.put(:kept, kept_segments(copy_results))
         |> Map.put(:copyErrors, copy_error_segments(copy_results))
         |> put_in([:summary, :copied], count_result(copy_results, :copied))
         |> put_in([:summary, :kept], count_result(copy_results, :kept))
         |> put_in([:summary, :copyErrors], length(copy_errors))}
    end
  end

  defp reverse_merge_plan(%Config{} = config, opts) do
    started_at = DateTime.utc_now()
    volumes = Config.storage_volumes(config)

    target_volume_id =
      Keyword.get(opts, :target_volume_id) || (List.first(volumes) && List.first(volumes).id)

    status_snapshot =
      Keyword.get_lazy(opts, :status_snapshot, fn -> VolumeStatus.snapshot(config, opts) end)

    status_by_id = Map.new(status_snapshot.volumes, &{&1.id, &1})

    volume_reports =
      Enum.map(volumes, fn volume ->
        reverse_merge_volume_report(volume, Map.get(status_by_id, volume.id), opts)
      end)

    segments = Enum.flat_map(volume_reports, &Map.get(&1, :segments, []))
    groups = duplicate_groups(segments)
    conflicts = Enum.filter(groups, &(&1.status == "conflict"))
    identical_duplicates = Enum.filter(groups, &(&1.status == "duplicate_identical"))
    skipped = Enum.count(volume_reports, &(&1.status == "skipped"))

    status =
      cond do
        conflicts != [] -> "conflict"
        segments == [] and skipped > 0 -> "skipped"
        true -> "ok"
      end

    report = %{
      command: :reverse_merge_report,
      dryRun: true,
      status: status,
      startedAt: DateTime.to_iso8601(started_at),
      completedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      targetVolumeId: target_volume_id,
      targetRoot: target_root(volumes, target_volume_id),
      summary: %{
        volumes: length(volumes),
        audited: Enum.count(volume_reports, &(&1.status == "audited")),
        skipped: skipped,
        segments: length(segments),
        duplicateGroups: length(groups),
        identicalDuplicates: length(identical_duplicates),
        conflicts: length(conflicts)
      },
      volumes: Enum.map(volume_reports, &Map.delete(&1, :segments)),
      duplicates: identical_duplicates,
      conflicts: conflicts
    }

    {:ok,
     %{
       report: report,
       segments: segments,
       target_volume: Enum.find(volumes, &(&1.id == target_volume_id))
     }}
  end

  defp reverse_merge_volume_report(volume, %{online: true} = status, opts) do
    case GlobalCatalog.build(volume, opts) do
      %{cameras: cameras} ->
        segments = catalog_segments(volume, cameras)

        %{
          id: volume.id,
          root: volume.root,
          status: "audited",
          online: true,
          writable: status.writable,
          segments: segments,
          segmentCount: length(segments)
        }

      _other ->
        skipped_volume(volume, "catalog_unavailable")
    end
  end

  defp reverse_merge_volume_report(volume, status, _opts) do
    skipped_volume(volume, skip_reason(status))
  end

  defp catalog_segments(volume, cameras) when is_map(cameras) do
    Enum.flat_map(cameras, fn {camera, hours} ->
      Enum.flat_map(hours, fn {hour_key, placements} ->
        Enum.flat_map(placements, fn placement ->
          hour_path = Path.join(volume.root, placement.hour_path)

          case HourIndex.load(hour_path) do
            {:ok, %{segments: segments}} ->
              Enum.map(segments, fn segment ->
                relative = Path.join([camera, hour_key, segment.filename])
                path = Path.join(hour_path, segment.filename)

                %{
                  key: Path.join([camera, hour_key, segment.filename]),
                  camera: camera,
                  hourKey: hour_key,
                  filename: segment.filename,
                  volumeId: volume.id,
                  path: path,
                  targetRelative: Path.join(["segments", relative]),
                  size: Map.get(segment, :size)
                }
              end)

            :error ->
              []
          end
        end)
      end)
    end)
  end

  defp catalog_segments(_volume, _cameras), do: []

  defp duplicate_groups(segments) do
    segments
    |> Enum.group_by(& &1.key)
    |> Enum.filter(fn {_key, entries} -> length(entries) > 1 end)
    |> Enum.map(fn {key, entries} ->
      entries = Enum.map(entries, &Map.put(&1, :sha256, file_sha256(&1.path)))

      hashes =
        entries
        |> Enum.map(& &1.sha256)
        |> Enum.uniq()

      status =
        if length(hashes) == 1 do
          "duplicate_identical"
        else
          "conflict"
        end

      %{
        key: key,
        status: status,
        targetRelative: entries |> List.first() |> Map.fetch!(:targetRelative),
        entries: Enum.map(entries, &Map.delete(&1, :key))
      }
    end)
    |> Enum.sort_by(& &1.key)
  end

  defp copy_reverse_merge_segments(target_volume, segments) do
    segments
    |> Enum.group_by(& &1.key)
    |> Enum.flat_map(fn {_key, entries} -> copy_reverse_merge_group(target_volume, entries) end)
  end

  defp copy_reverse_merge_group(target_volume, entries) do
    source = Enum.find(entries, &(&1.volumeId == target_volume.id)) || List.first(entries)
    target_path = Path.join(target_volume.root, source.targetRelative)

    cond do
      source.path == target_path ->
        [{:kept, copy_result(source, target_path)}]

      File.exists?(target_path) and same_file?(source.path, target_path) ->
        [{:kept, copy_result(source, target_path)}]

      File.exists?(target_path) ->
        [{:error, copy_result(source, target_path, "target_conflict")}]

      true ->
        case copy_file(source.path, target_path) do
          :ok -> [{:copied, copy_result(source, target_path)}]
          {:error, reason} -> [{:error, copy_result(source, target_path, inspect(reason))}]
        end
    end
  end

  defp copy_file(source_path, target_path) do
    with :ok <- File.mkdir_p(Path.dirname(target_path)),
         :ok <- File.cp(source_path, target_path) do
      :ok
    end
  end

  defp same_file?(left, right), do: file_sha256(left) == file_sha256(right)

  defp copy_result(source, target_path, error \\ nil) do
    %{
      camera: source.camera,
      hourKey: source.hourKey,
      filename: source.filename,
      sourceVolumeId: source.volumeId,
      sourcePath: source.path,
      targetPath: target_path,
      error: error
    }
  end

  defp copied_segments(results), do: results_for_status(results, :copied)
  defp kept_segments(results), do: results_for_status(results, :kept)
  defp copy_error_segments(results), do: results_for_status(results, :error)

  defp results_for_status(results, status) do
    results
    |> Enum.filter(&match?({^status, _}, &1))
    |> Enum.map(fn {_status, result} -> result end)
  end

  defp count_result(results, status), do: results |> results_for_status(status) |> length()

  defp blocking_active_writes(config, opts) do
    if Keyword.get(opts, :allow_active_writes, false) do
      false
    else
      case ActiveWrites.list(config, opts) do
        [] -> false
        writes -> writes
      end
    end
  end

  defp file_sha256(path) do
    path
    |> File.stream!([], 1_048_576)
    |> Enum.reduce(:crypto.hash_init(:sha256), fn chunk, acc ->
      :crypto.hash_update(acc, chunk)
    end)
    |> :crypto.hash_final()
    |> Base.encode16(case: :lower)
  rescue
    _error -> nil
  end

  defp skipped_volume(volume, reason) do
    %{
      id: volume.id,
      root: volume.root,
      status: "skipped",
      online: false,
      writable: false,
      reason: reason,
      segments: [],
      segmentCount: 0
    }
  end

  defp skip_reason(nil), do: "status_unavailable"
  defp skip_reason(%{lastError: error}) when is_binary(error), do: error
  defp skip_reason(%{state: state}) when is_binary(state), do: state
  defp skip_reason(_status), do: "offline"

  defp target_root(volumes, target_volume_id) do
    case Enum.find(volumes, &(&1.id == target_volume_id)) do
      %{root: root} -> root
      _other -> nil
    end
  end

  defp write?(:audit, _opts), do: false
  defp write?(:reverse_merge_report, _opts), do: false
  defp write?(_command, opts), do: not Keyword.get(opts, :dry_run, false)
end
