defmodule SesameDvr.Storage.Migration do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.GlobalCatalog
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.VolumeStatus

  @commands [:audit, :rebuild_catalog, :rebuild_hour_indexes, :reverse_merge_report]

  def run(config, command, opts \\ [])

  def run(%Config{} = config, command, opts) when command in @commands do
    if command == :reverse_merge_report do
      reverse_merge_report(config, opts)
    else
      run_catalog_command(config, command, opts)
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

    {:ok,
     %{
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
