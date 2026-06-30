defmodule SesameDvr.Storage.PreviewActualIndexStartupMigration do
  @moduledoc false

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.PreviewActualIndex

  @camera_index_prefix ".preview_camera_index"
  @legacy_camera_index_patterns [
    ".preview_camera_index.term",
    ".preview_camera_index.pidx",
    ".preview_camera_index.*.term",
    ".preview_camera_index.*.pidx"
  ]
  @backup_dir Path.join([".sesame-dvr", "pidx-legacy-migration-backups"])

  def child_spec(opts) do
    %{
      id: __MODULE__,
      start: {__MODULE__, :start_link, [opts]},
      type: :worker,
      restart: :transient
    }
  end

  def start_link(opts) do
    config = Keyword.get_lazy(opts, :config, &Store.get/0)

    case run_once(config, opts) do
      {:ok, report} ->
        log_success(report)
        :ignore

      {:error, report} ->
        log_failure(report)
        {:error, {:preview_actual_index_startup_migration_failed, report}}
    end
  end

  def run_once(%Config{} = config, opts \\ []) do
    started_at_ms = System.monotonic_time(:millisecond)
    candidates = legacy_camera_index_candidates(config)

    if candidates != [] do
      Logger.info(
        "PreviewActualIndex startup migration found #{length(candidates)} legacy camera index(es)"
      )
    end

    {migrated, errors} =
      candidates
      |> Enum.map(&migrate_candidate(&1, opts))
      |> Enum.split_with(&match?({:ok, _}, &1))

    report = %{
      candidates: length(candidates),
      migrated: length(migrated),
      hours: migrated_hour_count(migrated),
      errors: Enum.map(errors, fn {:error, error} -> error end),
      duration_ms: System.monotonic_time(:millisecond) - started_at_ms
    }

    if report.errors == [] do
      finalize_successful_migration(report, candidates, opts)
    else
      {:error, report}
    end
  end

  defp finalize_successful_migration(report, candidates, opts) do
    with :ok <- PreviewActualIndex.flush(flush_timeout(opts)) do
      quarantine = quarantine_residual_legacy_indexes(candidates, opts)

      if quarantine.errors != [] do
        Logger.warning(
          "PreviewActualIndex startup migration residual quarantine had " <>
            "#{length(quarantine.errors)} error(s)"
        )
      end

      {:ok, Map.put(report, :quarantine, quarantine)}
    else
      error ->
        {:error, %{report | errors: [%{reason: inspect(error), step: "flush"}]}}
    end
  end

  defp legacy_camera_index_candidates(%Config{} = config) do
    config
    |> ArchiveStorage.volumes()
    |> Enum.filter(&volume_enabled?/1)
    |> Enum.flat_map(&legacy_camera_index_candidates_for_volume/1)
    |> Enum.uniq_by(fn candidate ->
      {candidate.volume.id, candidate.volume.root, candidate.camera, candidate.writer_id}
    end)
    |> Enum.sort_by(fn candidate ->
      {candidate.volume.id, candidate.camera, candidate.writer_id}
    end)
  end

  defp legacy_camera_index_candidates_for_volume(%Volume{} = volume) do
    segments_root = ArchiveStorage.segments_root(volume)

    @legacy_camera_index_patterns
    |> Enum.flat_map(fn basename ->
      Path.wildcard(Path.join([segments_root, "*", basename]), match_dot: true)
    end)
    |> Enum.uniq()
    |> Enum.sort()
    |> Enum.flat_map(&candidate_from_path(volume, segments_root, &1))
  end

  defp candidate_from_path(%Volume{} = volume, segments_root, path) do
    with true <- File.regular?(path),
         {:ok, writer_id} <- writer_id_from_legacy_camera_index_path(path),
         {:ok, camera} <- camera_from_legacy_camera_index_path(segments_root, path) do
      [%{volume: volume, camera: camera, writer_id: writer_id, path: path}]
    else
      _other -> []
    end
  end

  defp camera_from_legacy_camera_index_path(segments_root, path) do
    camera_root = Path.dirname(path)

    case Path.relative_to(camera_root, segments_root) do
      "." -> :error
      "" -> :error
      camera -> {:ok, camera}
    end
  end

  defp writer_id_from_legacy_camera_index_path(path) do
    basename = Path.basename(path)

    Enum.find_value([".term", ".pidx"], :error, fn suffix ->
      if String.ends_with?(basename, suffix) do
        stem = String.trim_trailing(basename, suffix)

        case stem do
          @camera_index_prefix ->
            {:ok, ""}

          @camera_index_prefix <> "." <> writer_id when writer_id != "" ->
            {:ok, writer_id}

          _other ->
            false
        end
      else
        false
      end
    end)
  end

  defp quarantine_residual_legacy_indexes([], _opts) do
    finalize_quarantine_report(empty_quarantine_report())
  end

  defp quarantine_residual_legacy_indexes(candidates, opts) do
    timestamp = Keyword.get_lazy(opts, :backup_timestamp, &timestamp/0)

    candidates
    |> Enum.flat_map(&residual_legacy_index_paths/1)
    |> Enum.uniq_by(fn {volume, path} -> {volume.root, path} end)
    |> Enum.sort_by(fn {volume, path} -> {volume.root, path} end)
    |> Enum.reduce(empty_quarantine_report(), fn {volume, path}, report ->
      case quarantine_file(volume, path, timestamp, opts) do
        {:ok, record} ->
          report = put_quarantine_record(report, record)

          case append_manifest(record) do
            :ok ->
              report

            {:error, error} ->
              Map.update!(report, :errors, &[error | &1])
          end

        :skip ->
          report

        {:error, error} ->
          Map.update!(report, :errors, &[error | &1])
      end
    end)
    |> finalize_quarantine_report()
  end

  defp residual_legacy_index_paths(%{
         volume: %Volume{} = volume,
         camera: camera,
         writer_id: writer_id
       }) do
    camera_root = Path.join(ArchiveStorage.segments_root(volume), camera)

    (legacy_camera_index_paths(camera_root, writer_id) ++
       legacy_hour_index_paths(camera_root, writer_id))
    |> Enum.map(&{volume, &1})
  end

  defp legacy_camera_index_paths(camera_root, writer_id) do
    writer_id
    |> legacy_camera_index_filenames()
    |> Enum.map(&Path.join(camera_root, &1))
    |> Enum.filter(&File.regular?/1)
  end

  defp legacy_hour_index_paths(camera_root, writer_id) do
    writer_id
    |> legacy_hour_index_filenames()
    |> Enum.flat_map(fn filename ->
      Path.wildcard(Path.join([camera_root, "**", ".previews", filename]), match_dot: true)
    end)
    |> Enum.filter(&File.regular?/1)
  end

  defp legacy_camera_index_filenames(writer_id) do
    [
      legacy_index_filename(
        ".preview_camera_index.term",
        ".preview_camera_index.",
        ".term",
        writer_id
      ),
      legacy_index_filename(
        ".preview_camera_index.pidx",
        ".preview_camera_index.",
        ".pidx",
        writer_id
      )
    ]
    |> Enum.uniq()
  end

  defp legacy_hour_index_filenames(writer_id) do
    [
      legacy_index_filename(".preview_index.term", ".preview_index.", ".term", writer_id),
      legacy_index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
    ]
    |> Enum.uniq()
  end

  defp legacy_index_filename(default, _prefix, _suffix, ""), do: default

  defp legacy_index_filename(_default, prefix, suffix, writer_id),
    do: prefix <> writer_id <> suffix

  defp quarantine_file(%Volume{} = volume, path, timestamp, opts) do
    if File.regular?(path) do
      do_quarantine_file(volume, path, timestamp, opts)
    else
      :skip
    end
  end

  defp do_quarantine_file(%Volume{} = volume, path, timestamp, opts) do
    backup_root = backup_root(volume, timestamp, opts)
    relative = Path.relative_to(path, volume.root)
    target = Path.join(backup_root, relative)

    with {:ok, stat} <- File.stat(path),
         {:ok, sha256} <- sha256_file(path),
         :ok <- File.mkdir_p(Path.dirname(target)),
         :ok <- File.rename(path, target) do
      {:ok,
       %{
         "backupPath" => target,
         "backupRoot" => backup_root,
         "bytes" => stat.size,
         "originalPath" => path,
         "quarantinedAt" => timestamp,
         "reason" => "pidx_legacy_startup_migration_residual",
         "sha256" => sha256,
         "volumeId" => volume.id,
         "volumeRoot" => volume.root
       }}
    else
      {:error, reason} ->
        {:error,
         %{
           path: path,
           backup_path: target,
           reason: inspect(reason),
           step: "quarantine"
         }}
    end
  end

  defp append_manifest(%{"backupRoot" => backup_root} = record) do
    manifest_path = Path.join(backup_root, "manifest.jsonl")

    case File.write(manifest_path, Jason.encode!(record) <> "\n", [:append]) do
      :ok ->
        :ok

      {:error, reason} ->
        {:error,
         %{
           path: manifest_path,
           reason: inspect(reason),
           step: "quarantine_manifest"
         }}
    end
  end

  defp backup_root(%Volume{} = volume, timestamp, opts) do
    case Keyword.get(opts, :backup_root) do
      nil -> Path.join([volume.root, @backup_dir, timestamp])
      root -> Path.join([root, timestamp, volume.id])
    end
  end

  defp sha256_file(path) do
    hash =
      path
      |> File.stream!([], 64 * 1024)
      |> Enum.reduce(:crypto.hash_init(:sha256), fn chunk, acc ->
        :crypto.hash_update(acc, chunk)
      end)
      |> :crypto.hash_final()
      |> Base.encode16(case: :lower)

    {:ok, hash}
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp empty_quarantine_report do
    %{bytes: 0, errors: [], files: 0, roots: MapSet.new()}
  end

  defp put_quarantine_record(report, record) do
    report
    |> Map.update!(:files, &(&1 + 1))
    |> Map.update!(:bytes, &(&1 + record["bytes"]))
    |> Map.update!(:roots, &MapSet.put(&1, record["backupRoot"]))
  end

  defp finalize_quarantine_report(report) do
    report
    |> Map.update!(:roots, fn roots ->
      roots
      |> MapSet.to_list()
      |> Enum.sort()
    end)
    |> Map.update!(:errors, &Enum.reverse/1)
  end

  defp migrate_candidate(
         %{volume: volume, camera: camera, writer_id: writer_id} = candidate,
         opts
       ) do
    preview_opts =
      opts
      |> Keyword.take([:pidx_actual_ttl_ms, :pidx_disk_mirror_ttl_ms])
      |> Keyword.put(:writer_id, writer_id)

    case PreviewActualIndex.camera_snapshot(volume, camera, preview_opts) do
      {:ok, index} ->
        {:ok,
         %{
           volume_id: volume.id,
           root: volume.root,
           camera: camera,
           writer_id: writer_id,
           path: candidate.path,
           hours: map_size(native_get(index, :hours, %{}))
         }}

      :error ->
        {:error, error_report(candidate, :missing)}

      {:error, reason} ->
        {:error, error_report(candidate, reason)}
    end
  rescue
    error ->
      {:error, error_report(candidate, Exception.message(error))}
  catch
    kind, reason ->
      {:error, error_report(candidate, {kind, reason})}
  end

  defp error_report(%{volume: volume, camera: camera, writer_id: writer_id, path: path}, reason) do
    %{
      volume_id: volume.id,
      root: volume.root,
      camera: camera,
      writer_id: writer_id,
      path: path,
      reason: inspect(reason)
    }
  end

  defp migrated_hour_count(migrated) do
    Enum.reduce(migrated, 0, fn {:ok, result}, acc -> acc + Map.get(result, :hours, 0) end)
  end

  defp volume_enabled?(%Volume{} = volume), do: Map.get(volume, :enabled, true) != false

  defp native_get(map, key, default)

  defp native_get(%{} = map, key, default) when is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key), default))
  end

  defp native_get(_map, _key, default), do: default

  defp flush_timeout(opts), do: Keyword.get(opts, :flush_timeout, 30_000)

  defp timestamp do
    DateTime.utc_now()
    |> Calendar.strftime("%Y%m%dT%H%M%SZ")
  end

  defp log_success(%{candidates: 0}), do: :ok

  defp log_success(report) do
    quarantine = Map.get(report, :quarantine, empty_quarantine_report())

    Logger.info(
      "PreviewActualIndex startup migration completed candidates=#{report.candidates} " <>
        "migrated=#{report.migrated} hours=#{report.hours} " <>
        "quarantined=#{quarantine.files} duration_ms=#{report.duration_ms}"
    )
  end

  defp log_failure(report) do
    Logger.error(
      "PreviewActualIndex startup migration failed candidates=#{report.candidates} " <>
        "migrated=#{report.migrated} errors=#{length(report.errors)} duration_ms=#{report.duration_ms}"
    )
  end
end
