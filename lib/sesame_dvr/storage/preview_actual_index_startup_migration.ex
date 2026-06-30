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
      with :ok <- PreviewActualIndex.flush(flush_timeout(opts)) do
        {:ok, report}
      else
        error ->
          {:error, %{report | errors: [%{reason: inspect(error), step: "flush"}]}}
      end
    else
      {:error, report}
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

  defp log_success(%{candidates: 0}), do: :ok

  defp log_success(report) do
    Logger.info(
      "PreviewActualIndex startup migration completed candidates=#{report.candidates} " <>
        "migrated=#{report.migrated} hours=#{report.hours} duration_ms=#{report.duration_ms}"
    )
  end

  defp log_failure(report) do
    Logger.error(
      "PreviewActualIndex startup migration failed candidates=#{report.candidates} " <>
        "migrated=#{report.migrated} errors=#{length(report.errors)} duration_ms=#{report.duration_ms}"
    )
  end
end
