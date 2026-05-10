defmodule SesameDvr.Storage.Migration do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Storage.ActiveWrites
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeStatus

  @commands [
    :audit,
    :rebuild_catalog,
    :rebuild_hour_indexes,
    :reverse_merge_report,
    :reverse_merge
  ]

  def run(config, command, opts \\ [])

  def run(%Config{} = config, command, opts) when command in @commands do
    case command do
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
