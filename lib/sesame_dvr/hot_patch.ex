defmodule SesameDvr.HotPatch do
  @moduledoc false

  alias SesameDvr.Retention.Scheduler, as: RetentionScheduler
  alias SesameDvr.Storage.CameraIndexMaterializer
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Storage.VolumeIndexMaterializer
  alias SesameDvr.UpdateChecker
  alias SesameDvr.Version

  @status_key {__MODULE__, :status}
  @rollback_key {__MODULE__, :rollback}
  @journal_key {__MODULE__, :journal}

  @default_timeout_ms 30_000
  @default_http_timeout_ms 15_000
  @default_state_dir "/var/lib/sesame-dvr"
  @artifact_type "beam_hot_patch"
  @static_priv_roots ["admin", "dashboard", "i18n", "player"]

  @default_allowed_modules [
    SesameDvr.Retention.Scheduler,
    SesameDvr.Retention.Cleaner,
    SesameDvr.Failover.BackupCleanup,
    SesameDvr.Storage.CameraIndexMaterializer,
    SesameDvr.Storage.VolumeIndexMaterializer,
    SesameDvr.Onvif.EventStore,
    SesameDvr.Onvif.MotionEventRangeStore,
    SesameDvr.IngestProfiler,
    SesameDvr.BeamProfiler,
    SesameDvr.SystemMetrics,
    SesameDvr.SystemMetricsHistory,
    SesameDvr.DiskFlowMetrics,
    SesameDvr.Storage.RawFileIO,
    SesameDvr.Storage.CameraIndexCache,
    SesameDvr.Storage.VolumeIndexCache,
    SesameDvr.Storage.HourIndexCache,
    SesameDvr.Storage.PreviewIndexCache,
    SesameDvr.Storage.RecordingStatusCache,
    SesameDvr.Storage.TimelapseSegmentsCache,
    SesameDvr.Web.PlayerController
  ]

  @deny_modules [
    SesameDvr.Application,
    SesameDvr.Config.Store,
    SesameDvr.Ingest.ArchiveCatalogQueue,
    SesameDvr.Ingest.ArchiveCommitQueue,
    SesameDvr.Ingest.ArchiveIndexQueue,
    SesameDvr.Ingest.ArchiveTargetBroker,
    SesameDvr.Ingest.FFmpegNifProducer,
    SesameDvr.Retention.DeleteQueue,
    SesameDvr.Retention.IndexMutationQueue,
    SesameDvr.Camera.Manager,
    SesameDvr.Camera.FFmpegRunner,
    SesameDvr.Native.FFmpegIngest
  ]

  @deny_prefixes [
    "Elixir.SesameDvr.Native.",
    "Elixir.SesameDvr.Ingest.FFmpeg",
    "Elixir.SesameDvr.Web.Router",
    "Elixir.SesameDvr.Web.",
    "Elixir.SesameDvr.Config.",
    "Elixir.SesameDvr.Camera."
  ]

  @required_exports %{
    SesameDvr.Retention.Scheduler => [{:metrics, 0}, {:metrics, 1}, {:update_runtime, 1}],
    SesameDvr.Storage.CameraIndexMaterializer => [
      {:stats, 0},
      {:stats, 1},
      {:update_runtime, 1}
    ],
    SesameDvr.Storage.VolumeIndexMaterializer => [
      {:stats, 0},
      {:stats, 1},
      {:update_runtime, 1}
    ]
  }

  def status do
    :persistent_term.get(@status_key, persisted_status() || journal_status() || default_status())
  end

  def reset_for_test do
    :persistent_term.erase(@status_key)
    :persistent_term.erase(@rollback_key)
    :persistent_term.erase(@journal_key)
    :ok
  end

  def static_asset_path(priv_root, filename) when is_binary(priv_root) and is_binary(filename) do
    fallback = Application.app_dir(:sesame_dvr, Path.join(["priv", priv_root, filename]))
    root = release_root([])
    expanded = Path.expand(fallback)

    overlay =
      if under_dir?(expanded, root) do
        expanded
        |> Path.relative_to(root)
        |> applied_static_overlay_path()
      else
        applied_static_overlay_path_by_suffix(Path.join(["priv", priv_root, filename]))
      end

    overlay || fallback
  end

  def plan(input, opts \\ []) do
    with {:ok, manifest, source} <- load_manifest(input, opts),
         {:ok, artifact_dir} <- artifact_dir(input, opts, source),
         {:ok, build} <- validate_build(manifest, opts),
         {:ok, modules} <- validate_beam_files(manifest, artifact_dir, opts),
         {:ok, static_files} <- validate_static_files(manifest, artifact_dir, opts),
         :ok <- validate_patch_not_empty(modules, static_files) do
      quiesce = manifest_quiesce(manifest, modules)

      {:ok,
       %{
         artifactType: @artifact_type,
         patchId: string_value(value(manifest, :patchId)) || default_patch_id(modules),
         fromBuildId: string_value(value(manifest, :fromBuildId)),
         toBuildId: string_value(value(manifest, :toBuildId)),
         commitSha: string_value(value(manifest, :commitSha)),
         source: source_label(source),
         artifactDir: artifact_dir,
         manifestPath: source_manifest_path(source, artifact_dir),
         manifest: manifest,
         currentBuildId: build.current_build_id,
         installedBuildId: build.installed_build_id,
         installedCommitSha: build.installed_commit_sha,
         modules: modules,
         staticFiles: static_files,
         quiesce: quiesce,
         dryRun: truthy?(value(input, :dryRun) || Keyword.get(opts, :dry_run))
       }}
    end
  end

  def start(input \\ %{}, opts \\ []) do
    current = status()

    if Map.get(current, :running) == true do
      {:error, :already_running, current}
    else
      patch_status = running_status("queued", nil)
      put_status(patch_status)

      case Task.start(fn -> _ = run(input, opts) end) do
        {:ok, _pid} -> {:ok, patch_status}
        {:error, reason} -> {:error, reason, put_status(failed_status(patch_status, reason))}
      end
    end
  end

  def run(input, opts \\ []) do
    if available_source?(input) and Keyword.get(opts, :single_patch) != true and
         Keyword.get(opts, :replay) != true do
      run_available_chain(input, opts)
    else
      run_one(input, opts)
    end
  end

  defp run_one(input, opts) do
    started_at = now_iso8601()
    started_mono = System.monotonic_time(:millisecond)

    with {:ok, patch} <- plan(input, opts) do
      patch = Map.put(patch, :startedAt, started_at)
      put_status(running_status("planned", patch))
      execute_patch(patch, opts, started_mono)
    else
      {:error, reason} ->
        fail_and_resume(reason, nil)
    end
  end

  defp run_available_chain(input, opts) do
    {update_status, chain} = available_patch_chain(opts)

    cond do
      chain == [] ->
        run_one(input, Keyword.put(opts, :single_patch, true))

      length(chain) > hot_patch_chain_limit(input, opts) ->
        reason =
          {:hot_patch_chain_limit_exceeded, length(chain), hot_patch_chain_limit(input, opts)}

        {:error, reason, put_status(failed_status(status(), reason))}

      true ->
        apply_available_chain(input, opts, update_status, chain)
    end
  end

  defp available_patch_chain(opts) do
    update_status = Keyword.get(opts, :update_status) || UpdateChecker.status()

    chain =
      case value(update_status, :hotPatchChain) do
        patches when is_list(patches) and patches != [] ->
          patches

        _other ->
          case value(update_status, :hotPatch) do
            %{} = patch -> [patch]
            _other -> []
          end
      end

    {update_status, chain}
  end

  defp apply_available_chain(input, opts, _update_status, chain) do
    chain
    |> Enum.reduce_while({:ok, []}, fn patch, {:ok, applied} ->
      step_opts =
        opts
        |> Keyword.put(:single_patch, true)
        |> Keyword.put(:update_status, %{hotPatch: patch})

      case run_one(input, step_opts) do
        {:ok, status} ->
          {:cont, {:ok, [status | applied]}}

        {:error, reason, status} ->
          if applied == [] do
            {:halt, {:error, reason, status}}
          else
            {:halt, {:chain_error, reason, patch, Enum.reverse(applied)}}
          end
      end
    end)
    |> case do
      {:ok, applied} ->
        applied = Enum.reverse(applied)

        status =
          status()
          |> Map.merge(%{
            status: "applied",
            running: false,
            stage: "applied_chain",
            chainAppliedPatchCount: length(applied),
            chainAppliedPatchIds: Enum.map(applied, &Map.get(&1, :patchId)),
            finishedAt: now_iso8601()
          })

        {:ok, put_status(status)}

      {:error, _reason, _status} = error ->
        error

      {:chain_error, reason, patch, applied} ->
        status =
          (journal_status() || status())
          |> Map.merge(%{
            status: "applied",
            running: false,
            stage: "chain_failed",
            chainAppliedPatchCount: length(applied),
            chainAppliedPatchIds: Enum.map(applied, &Map.get(&1, :patchId)),
            failedPatchId: string_value(value(patch, :patchId)),
            chainError: error_summary({:chain_failed, value(patch, :patchId), reason}),
            finishedAt: now_iso8601()
          })

        {:error, reason, put_status(status)}
    end
  end

  defp hot_patch_chain_limit(input, opts) do
    value = value(input, :maxPatches) || Keyword.get(opts, :max_chain_patches) || 16
    max(int_value(value) || 16, 1)
  end

  defp execute_patch(patch, opts, started_mono) do
    case prepare(patch, opts) do
      {:ok, quiesce_state} ->
        patch =
          Map.put(patch, :quiescedSubsystems, Enum.map(quiesce_state, &Map.get(&1, :name)))

        put_status(running_status("applying_static", patch))

        case maybe_apply_static(patch, opts) do
          {:ok, applied_static} ->
            patch =
              Map.put(
                patch,
                :appliedStaticFiles,
                Enum.map(applied_static, &Map.get(&1, :path))
              )

            put_status(running_status("loading", patch))

            execute_loaded_patch(patch, opts, started_mono, quiesce_state, applied_static)

          {:error, reason} ->
            _ = resume(quiesce_state, opts)

            {:error, reason,
             put_status(failed_status(running_status("static_failed", patch), reason))}
        end

      {:error, reason} ->
        {:error, reason,
         put_status(failed_status(running_status("quiesce_failed", patch), reason))}
    end
  end

  defp execute_loaded_patch(patch, opts, started_mono, quiesce_state, applied_static) do
    case maybe_load(patch, opts) do
      {:ok, loaded} ->
        patch = Map.put(patch, :loadedModules, Enum.map(loaded, &Map.get(&1, :moduleName)))
        put_status(running_status("smoke", patch))

        case smoke(patch, opts) do
          :ok ->
            case maybe_persist_journal(patch, opts) do
              {:ok, patch} ->
                _ = put_rollback(patch, loaded, quiesce_state, applied_static)
                put_status(running_status("resuming", patch))
                :ok = resume(quiesce_state, opts)
                finish_patch(patch, loaded, started_mono)

              {:error, reason} ->
                rollback_loaded(loaded)
                rollback_static_files(applied_static)
                _ = resume(quiesce_state, opts)

                {:error, reason,
                 put_status(failed_status(running_status("journal_failed", patch), reason))}
            end

          {:error, reason} ->
            rollback_loaded(loaded)
            rollback_static_files(applied_static)
            _ = resume(quiesce_state, opts)

            {:error, reason,
             put_status(failed_status(running_status("smoke_failed", patch), reason))}
        end

      {:error, reason} ->
        rollback_static_files(applied_static)
        _ = resume(quiesce_state, opts)

        {:error, reason, put_status(failed_status(running_status("load_failed", patch), reason))}
    end
  end

  def prepare(%{quiesce: quiesce} = patch, opts \\ []) when is_list(quiesce) do
    if Keyword.get(opts, :replay) == true do
      {:ok, []}
    else
      do_prepare(patch, quiesce, opts)
    end
  end

  defp do_prepare(patch, quiesce, opts) do
    timeout_ms = timeout_ms(patch, opts)

    put_status(running_status("quiescing", patch))

    Enum.reduce_while(quiesce, {:ok, []}, fn subsystem, {:ok, acc} ->
      case quiesce_subsystem(subsystem, timeout_ms) do
        {:ok, state} ->
          {:cont, {:ok, [state | acc]}}

        {:error, reason} ->
          {:halt, {:error, {:quiesce_failed, subsystem, reason, Enum.reverse(acc)}}}
      end
    end)
    |> case do
      {:ok, states} ->
        {:ok, Enum.reverse(states)}

      {:error, {:quiesce_failed, _subsystem, _reason, states} = reason} ->
        _ = resume(states, opts)
        {:error, reason}
    end
  end

  def load(%{modules: modules} = patch, _opts \\ []) do
    Enum.reduce_while(modules, {:ok, []}, fn module_plan, {:ok, loaded} ->
      case load_module(module_plan) do
        {:ok, module_state} ->
          {:cont, {:ok, [module_state | loaded]}}

        {:error, reason} ->
          rollback_loaded(loaded)
          {:halt, {:error, {:load_failed, Map.get(module_plan, :moduleName), reason}}}
      end
    end)
    |> case do
      {:ok, loaded} ->
        {:ok, Enum.reverse(loaded)}

      {:error, _reason} = error ->
        put_status(failed_status(running_status("load_failed", patch), elem(error, 1)))
        error
    end
  end

  def resume(states, _opts \\ []) when is_list(states) do
    states
    |> Enum.reverse()
    |> Enum.each(&resume_subsystem/1)

    :ok
  end

  def rollback(opts \\ []) do
    case :persistent_term.get(@rollback_key, nil) do
      %{loaded: loaded, patch: patch} = rollback ->
        put_status(running_status("rollback_quiescing", patch))

        with {:ok, quiesce_state} <-
               prepare(%{patch | quiesce: Map.get(patch, :quiesce, [])}, opts),
             _ <- put_status(running_status("rollback_loading", patch)),
             :ok <- rollback_loaded(Enum.reverse(loaded)),
             :ok <- rollback_static_files(Map.get(rollback, :static, [])),
             :ok <- resume(quiesce_state, opts) do
          status = rollback_status(patch)

          :persistent_term.erase(@rollback_key)
          {:ok, put_status(status)}
        else
          {:error, reason} ->
            {:error, reason,
             put_status(failed_status(running_status("rollback_failed", patch), reason))}
        end

      _other ->
        {:error, :not_available, status()}
    end
  end

  def compatible_artifact?(%{} = artifact, version_info \\ Version.info()) do
    version_info = effective_version_info(version_info)

    with true <- value(artifact, :artifactType) == @artifact_type,
         from_build when is_binary(from_build) and from_build != "" <-
           value(artifact, :fromBuildId),
         current_build when is_binary(current_build) and current_build != "" <-
           value(version_info || %{}, :buildId) do
      from_build == current_build
    else
      _other -> false
    end
  end

  def effective_version_info(version_info \\ Version.info()) do
    version_info = version_info || %{}

    case status() do
      %{status: "applied"} = patch ->
        effective_build_id =
          string_value(Map.get(patch, :effectiveBuildId) || Map.get(patch, :toBuildId))

        commit_sha =
          string_value(Map.get(patch, :effectiveCommitSha) || Map.get(patch, :commitSha))

        if is_binary(effective_build_id) and effective_build_id != "" do
          version_info
          |> Map.put_new(:physicalBuildId, value(version_info, :buildId))
          |> Map.put_new(:physicalCommitSha, value(version_info, :commitSha))
          |> Map.put(:buildId, effective_build_id)
          |> maybe_put_effective_commit(commit_sha)
          |> Map.put(:hotPatch, hot_patch_status_summary(patch))
        else
          version_info
        end

      _other ->
        version_info
    end
  end

  def replay_journal(opts \\ []) do
    case read_journal() do
      {:ok, %{} = journal} ->
        replay_journal(journal, opts)

      :missing ->
        {:ok, %{appliedCount: 0}}

      {:error, reason} ->
        {:error, reason, put_status(failed_status(status(), reason))}
    end
  end

  defp replay_journal(journal, opts) do
    entries = journal_entries(journal)

    cond do
      entries == [] ->
        {:ok, %{appliedCount: 0}}

      installed_build_mismatch?(journal, opts) ->
        status =
          default_status()
          |> Map.merge(%{
            status: "idle",
            running: false,
            stage: "journal_skipped",
            journalSkippedReason: "installed_build_mismatch",
            installedBuildId: string_value(value(journal, :installedBuildId)),
            physicalBuildId: physical_build_id(opts)
          })

        {:ok, Map.take(put_status(status), [:stage, :journalSkippedReason])}

      true ->
        replay_entries(journal, entries, opts)
    end
  end

  defp replay_entries(journal, entries, opts) do
    version_info = replay_initial_version_info(journal, opts)

    entries
    |> Enum.reduce_while({:ok, version_info, 0}, fn entry, {:ok, current_version, count} ->
      input = %{
        "manifestPath" => value(entry, :manifestPath),
        "artifactDir" => value(entry, :artifactDir)
      }

      replay_opts =
        opts
        |> Keyword.put(:version_info, current_version)
        |> Keyword.put(:replay, true)
        |> Keyword.put(:skip_journal, true)
        |> Keyword.put(:ignore_effective_status, true)

      case run(input, replay_opts) do
        {:ok, _status} ->
          next_version =
            current_version
            |> Map.put(:buildId, string_value(value(entry, :toBuildId)))
            |> maybe_put_effective_commit(string_value(value(entry, :commitSha)))

          {:cont, {:ok, next_version, count + 1}}

        {:error, reason, _status} ->
          failed = replay_failed_status(journal, entry, current_version, count, reason)
          {:halt, {:error, reason, put_status(failed)}}
      end
    end)
    |> case do
      {:ok, version_info, count} ->
        status =
          journal_status(journal)
          |> Map.merge(%{
            status: "applied",
            running: false,
            stage: "replayed",
            appliedPatchCount: count,
            effectiveBuildId: string_value(value(version_info, :buildId)),
            effectiveCommitSha: string_value(value(version_info, :commitSha)),
            finishedAt: now_iso8601()
          })

        {:ok,
         %{
           appliedCount: count,
           effectiveBuildId: Map.get(status, :effectiveBuildId),
           status: put_status(status)
         }}

      {:error, _reason, _status} = error ->
        error
    end
  end

  defp replay_initial_version_info(journal, opts) do
    version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0) || %{}

    version_info
    |> Map.put(:buildId, string_value(value(journal, :installedBuildId)))
    |> maybe_put_effective_commit(string_value(value(journal, :installedCommitSha)))
  end

  defp replay_failed_status(journal, entry, current_version, count, reason) do
    %{
      status: "applied",
      running: false,
      stage: "replay_failed",
      replayError: error_summary({:replay_failed, value(entry, :patchId), reason}),
      installedBuildId: string_value(value(journal, :installedBuildId)),
      installedCommitSha: string_value(value(journal, :installedCommitSha)),
      effectiveBuildId: string_value(value(current_version, :buildId)),
      effectiveCommitSha: string_value(value(current_version, :commitSha)),
      appliedPatchCount: count,
      failedPatchId: string_value(value(entry, :patchId)),
      finishedAt: now_iso8601()
    }
  end

  defp maybe_load(%{dryRun: true}, _opts), do: {:ok, []}
  defp maybe_load(patch, opts), do: load(patch, opts)

  defp maybe_apply_static(%{dryRun: true}, _opts), do: {:ok, []}

  defp maybe_apply_static(%{staticFiles: static_files} = patch, opts)
       when is_list(static_files) do
    backup_root = static_backup_root(patch)

    static_files
    |> Enum.reduce_while({:ok, []}, fn static_plan, {:ok, applied} ->
      case apply_static_file(static_plan, backup_root, opts) do
        {:ok, applied_static} ->
          {:cont, {:ok, [applied_static | applied]}}

        {:error, reason} ->
          rollback_static_files(applied)
          {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, applied} -> {:ok, Enum.reverse(applied)}
      {:error, _reason} = error -> error
    end
  end

  defp maybe_apply_static(_patch, _opts), do: {:ok, []}

  defp apply_static_file(%{} = static_plan, _backup_root, _opts) do
    release_path = Map.fetch!(static_plan, :path)
    source = Map.fetch!(static_plan, :staticPath)
    target = Map.fetch!(static_plan, :targetPath)
    existed = File.exists?(target)

    with true <-
           RawFileIO.regular?(source, source: :hot_patch_static_overlay_regular) ||
             {:error, {:static_overlay_missing, release_path}} do
      {:ok,
       static_plan
       |> Map.take([:path, :targetPath, :staticPath, :sha256, :bytes])
       |> Map.merge(%{
         overlayOnly: true,
         existed: existed
       })}
    end
  end

  defp replace_static_file(source, target) do
    tmp = "#{target}.hot_patch.#{System.unique_integer([:positive])}.tmp"

    with :ok <- File.cp(source, tmp),
         :ok <- File.rename(tmp, target) do
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp)
        error
    end
  end

  defp rollback_static_files(applied) when is_list(applied) do
    applied
    |> Enum.reverse()
    |> Enum.each(&rollback_static_file/1)

    :ok
  end

  defp rollback_static_file(%{overlayOnly: true}), do: :ok

  defp rollback_static_file(%{existed: true, backupPath: backup, targetPath: target})
       when is_binary(backup) and is_binary(target) do
    _ = File.mkdir_p(Path.dirname(target))
    _ = replace_static_file(backup, target)
    :ok
  end

  defp rollback_static_file(%{existed: false, targetPath: target}) when is_binary(target) do
    _ = File.rm(target)
    :ok
  end

  defp rollback_static_file(_applied), do: :ok

  defp finish_patch(patch, loaded, started_mono) do
    duration_ms = System.monotonic_time(:millisecond) - started_mono
    journal_meta = if Map.get(patch, :dryRun, false), do: %{}, else: journal_status() || %{}

    status =
      patch
      |> base_status()
      |> Map.merge(%{
        status: "applied",
        running: false,
        stage: "applied",
        dryRun: Map.get(patch, :dryRun, false),
        loadedModules: Enum.map(loaded, &Map.get(&1, :moduleName)),
        appliedStaticFiles: Map.get(patch, :appliedStaticFiles, []),
        rollbackAvailable: loaded != [] or Map.get(patch, :appliedStaticFiles, []) != [],
        durationMs: duration_ms,
        finishedAt: now_iso8601()
      })
      |> then(&Map.merge(journal_meta, &1))

    {:ok, put_status(status)}
  end

  defp fail_and_resume({:quiesce_failed, _subsystem, _reason, states} = reason, _patch) do
    _ = resume(states, [])
    {:error, reason, put_status(failed_status(status(), reason))}
  end

  defp fail_and_resume(reason, _patch) do
    {:error, reason, put_status(failed_status(status(), reason))}
  end

  defp load_manifest(%{} = input, opts) do
    cond do
      available_source?(input) ->
        load_available_manifest(opts)

      is_map(value(input, :manifest)) ->
        {:ok, value(input, :manifest), "inline"}

      is_binary(value(input, :manifest)) ->
        decode_manifest(value(input, :manifest), "inline")

      is_binary(value(input, :manifestPath)) ->
        path = value(input, :manifestPath)
        read_manifest_path(path, opts)

      value(input, :artifactType) == @artifact_type ->
        {:ok, input, "inline"}

      true ->
        {:error, :missing_hot_patch_manifest}
    end
  end

  defp load_manifest(path, opts) when is_binary(path), do: read_manifest_path(path, opts)
  defp load_manifest(_input, _opts), do: {:error, :invalid_hot_patch_manifest}

  defp available_source?(input) do
    source =
      input
      |> value(:source)
      |> normalized_string()

    source in ["available", "update_checker", "license"]
  end

  defp load_available_manifest(opts) do
    status = Keyword.get(opts, :update_status) || UpdateChecker.status()
    patch = value(status, :hotPatch)

    with %{} <- patch,
         url when is_binary(url) <- value(patch, :manifestJsonUrl),
         {:ok, body} <- http_get_binary(url, opts),
         :ok <-
           verify_download(
             "manifest",
             body,
             value(patch, :manifestBytes),
             value(patch, :manifestSha256)
           ),
         :ok <- verify_available_manifest_signature(patch, body, opts),
         {:ok, %{} = manifest, _source} <- decode_manifest(body, url),
         {:ok, artifact_dir} <- stage_available_files(manifest, patch, url, opts) do
      {:ok, manifest,
       %{
         label: "available",
         artifactDir: artifact_dir,
         manifestPath: Path.join(artifact_dir, "manifest.json"),
         manifestUrl: url
       }}
    else
      nil -> {:error, :no_available_hot_patch}
      false -> {:error, :no_available_hot_patch}
      "" -> {:error, :available_hot_patch_missing_manifest_url}
      {:error, _reason} = error -> error
      _other -> {:error, :no_available_hot_patch}
    end
  end

  defp read_manifest_path(path, _opts) do
    with {:ok, body} <- File.read(path) do
      decode_manifest(body, path)
    else
      {:error, reason} -> {:error, {:manifest_read_failed, path, reason}}
    end
  end

  defp decode_manifest(body, source) when is_binary(body) do
    case Jason.decode(body) do
      {:ok, %{} = manifest} -> {:ok, manifest, source}
      {:ok, _other} -> {:error, :invalid_hot_patch_manifest}
      {:error, error} -> {:error, {:invalid_hot_patch_manifest_json, Exception.message(error)}}
    end
  end

  defp artifact_dir(_input, _opts, %{artifactDir: dir}) when is_binary(dir), do: {:ok, dir}

  defp artifact_dir(input, opts, source) do
    dir =
      value(input, :artifactDir) ||
        Keyword.get(opts, :artifact_dir) ||
        if is_binary(source) and source != "inline", do: Path.dirname(source), else: nil

    {:ok, dir && Path.expand(dir)}
  end

  defp source_manifest_path(%{manifestPath: path}, _artifact_dir) when is_binary(path), do: path

  defp source_manifest_path(%{artifactDir: dir}, _artifact_dir) when is_binary(dir),
    do: Path.join(dir, "manifest.json")

  defp source_manifest_path(source, _artifact_dir) when is_binary(source) and source != "inline",
    do: source

  defp source_manifest_path(_source, artifact_dir) when is_binary(artifact_dir),
    do: Path.join(artifact_dir, "manifest.json")

  defp source_manifest_path(_source, _artifact_dir), do: nil

  defp source_label(%{label: label}), do: label
  defp source_label(source) when is_binary(source), do: source
  defp source_label(_source), do: "unknown"

  defp stage_available_files(manifest, patch, manifest_url, opts) do
    beam_files = value(manifest, :beamFiles) || value(manifest, :beams) || []
    static_files = value(manifest, :staticFiles) || []
    beam_files = if is_list(beam_files), do: beam_files, else: []
    static_files = if is_list(static_files), do: static_files, else: []

    if beam_files != [] or static_files != [] do
      artifact_dir = hot_patch_staging_dir(patch)

      with :ok <- File.mkdir_p(artifact_dir),
           :ok <- write_staged_manifest(artifact_dir, manifest),
           :ok <- fetch_staged_beams(beam_files, artifact_dir, manifest_url, opts),
           :ok <- fetch_staged_static_files(static_files, artifact_dir, manifest_url, opts) do
        {:ok, artifact_dir}
      end
    else
      {:error, :missing_hot_patch_files}
    end
  end

  defp write_staged_manifest(artifact_dir, manifest) do
    case Jason.encode(manifest) do
      {:ok, json} ->
        RawFileIO.write(Path.join(artifact_dir, "manifest.json"), json <> "\n", class: :control)

      {:error, error} ->
        {:error, {:manifest_encode_failed, Exception.message(error)}}
    end
  end

  defp fetch_staged_beams(files, artifact_dir, manifest_url, opts) do
    Enum.reduce_while(files, :ok, fn entry, :ok ->
      with {:ok, rel_path} <- staged_beam_relative_path(entry),
           {:ok, beam_url} <- relative_url(manifest_url, rel_path),
           {:ok, bytes} <- http_get_binary(beam_url, opts),
           :ok <- verify_download(rel_path, bytes, value(entry, :bytes), value(entry, :sha256)),
           :ok <- write_staged_file(artifact_dir, rel_path, bytes) do
        {:cont, :ok}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp fetch_staged_static_files(files, artifact_dir, manifest_url, opts) do
    Enum.reduce_while(files, :ok, fn entry, :ok ->
      with {:ok, rel_path} <- staged_static_relative_path(entry),
           {:ok, static_url} <- relative_url(manifest_url, rel_path),
           {:ok, bytes} <- http_get_binary(static_url, opts),
           :ok <- verify_download(rel_path, bytes, value(entry, :bytes), value(entry, :sha256)),
           :ok <- write_staged_file(artifact_dir, rel_path, bytes) do
        {:cont, :ok}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp staged_beam_relative_path(entry) do
    case string_value(value(entry, :path) || value(entry, :beamPath)) do
      path when is_binary(path) ->
        if unsafe_relative_path?(path) do
          {:error, {:unsafe_hot_patch_beam_path, path}}
        else
          {:ok, path}
        end

      _other ->
        {:error, {:missing_beam_path, value(entry, :module)}}
    end
  end

  defp staged_static_relative_path(entry) do
    case string_value(value(entry, :patchPath) || value(entry, :path)) do
      path when is_binary(path) ->
        if unsafe_relative_path?(path) do
          {:error, {:unsafe_hot_patch_static_path, path}}
        else
          {:ok, path}
        end

      _other ->
        {:error, {:missing_static_patch_path, value(entry, :path)}}
    end
  end

  defp unsafe_relative_path?(path) do
    Path.type(path) == :absolute or
      path in ["", "."] or
      ".." in Path.split(path)
  end

  defp relative_url(base_url, rel_path) do
    {:ok, URI.merge(base_url, rel_path) |> URI.to_string()}
  rescue
    error -> {:error, {:invalid_hot_patch_url, base_url, rel_path, Exception.message(error)}}
  end

  defp write_staged_file(artifact_dir, rel_path, bytes) do
    path = Path.expand(rel_path, artifact_dir)

    with true <-
           under_dir?(path, artifact_dir) || {:error, {:beam_path_outside_artifact_dir, rel_path}},
         :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- RawFileIO.write(path, bytes, class: :control) do
      :ok
    end
  end

  defp hot_patch_staging_dir(patch) do
    patch_id =
      patch
      |> value(:patchId)
      |> string_value()
      |> safe_path_segment()

    Path.join(hot_patch_root_dir(), patch_id || "patch")
  end

  defp hot_patch_root_dir do
    Application.get_env(:sesame_dvr, :hot_patch_staging_dir) ||
      Path.join([state_dir(), "update", "hot-patches"])
  end

  defp static_backup_root(patch) do
    Path.join(hot_patch_staging_dir(patch), "rollback-static")
  end

  defp verify_download(label, bytes, expected_bytes, expected_sha256) do
    with :ok <- verify_download_size(label, bytes, expected_bytes),
         :ok <- verify_download_sha256(label, bytes, expected_sha256) do
      :ok
    end
  end

  defp verify_download_size(_label, _bytes, nil), do: :ok

  defp verify_download_size(label, bytes, expected_bytes) do
    case int_value(expected_bytes) do
      nil ->
        :ok

      expected when expected == byte_size(bytes) ->
        :ok

      expected ->
        {:error, {:hot_patch_download_size_mismatch, label, expected, byte_size(bytes)}}
    end
  end

  defp verify_download_sha256(_label, _bytes, nil), do: :ok

  defp verify_download_sha256(label, bytes, expected_sha256) do
    case string_value(expected_sha256) do
      nil ->
        :ok

      expected ->
        actual = sha256(bytes)

        if String.downcase(expected) == actual do
          :ok
        else
          {:error, {:hot_patch_download_sha256_mismatch, label, expected, actual}}
        end
    end
  end

  defp verify_available_manifest_signature(patch, manifest_body, opts) do
    required? =
      truthy?(value(patch, :signatureRequired)) || Keyword.get(opts, :require_signature) == true

    signature_url =
      string_value(value(patch, :manifestSignatureUrl) || value(patch, :signatureUrl))

    public_key_url =
      string_value(value(patch, :releaseSigningPublicKeyUrl) || value(patch, :publicKeyUrl))

    cond do
      is_nil(signature_url) and is_nil(public_key_url) and not required? ->
        :ok

      is_nil(signature_url) or is_nil(public_key_url) ->
        {:error, :hot_patch_manifest_signature_missing}

      true ->
        with {:ok, signature} <- http_get_binary(signature_url, opts),
             :ok <-
               verify_download(
                 "manifest signature",
                 signature,
                 value(patch, :manifestSignatureBytes) || value(patch, :signatureBytes),
                 value(patch, :manifestSignatureSha256) || value(patch, :signatureSha256)
               ),
             {:ok, public_key} <- http_get_binary(public_key_url, opts),
             :ok <-
               verify_download(
                 "release signing public key",
                 public_key,
                 value(patch, :releaseSigningPublicKeyBytes) || value(patch, :publicKeyBytes),
                 value(patch, :releaseSigningPublicKeySha256) || value(patch, :publicKeySha256)
               ) do
          verify_detached_signature(manifest_body, signature, public_key)
        end
    end
  end

  defp verify_detached_signature(body, signature, public_key_pem) do
    dir =
      Path.join(
        System.tmp_dir!(),
        "sesame_hot_patch_signature_#{System.unique_integer([:positive])}"
      )

    body_path = Path.join(dir, "manifest.json")
    sig_path = Path.join(dir, "manifest.json.sig")
    key_path = Path.join(dir, "release-signing-public.pem")

    try do
      with :ok <- File.mkdir_p(dir),
           :ok <- File.write(body_path, body),
           :ok <- File.write(sig_path, signature),
           :ok <- File.write(key_path, public_key_pem),
           :ok <- openssl_verify_signature(body_path, sig_path, key_path) do
        :ok
      else
        {:error, reason} -> {:error, reason}
      end
    after
      File.rm_rf(dir)
    end
  end

  defp openssl_verify_signature(body_path, sig_path, key_path) do
    case System.find_executable("openssl") do
      nil ->
        {:error, :openssl_unavailable}

      openssl ->
        args =
          if openssl_public_key_ed25519?(openssl, key_path) do
            [
              "pkeyutl",
              "-verify",
              "-rawin",
              "-pubin",
              "-inkey",
              key_path,
              "-sigfile",
              sig_path,
              "-in",
              body_path
            ]
          else
            ["dgst", "-sha256", "-verify", key_path, "-signature", sig_path, body_path]
          end

        case System.cmd(openssl, args, stderr_to_stdout: true) do
          {_output, 0} -> :ok
          {output, status} -> {:error, {:hot_patch_manifest_signature_invalid, status, output}}
        end
    end
  end

  defp openssl_public_key_ed25519?(openssl, key_path) do
    case System.cmd(openssl, ["pkey", "-pubin", "-in", key_path, "-text", "-noout"],
           stderr_to_stdout: true
         ) do
      {output, 0} -> output |> String.upcase() |> String.contains?("ED25519")
      _other -> false
    end
  end

  defp http_get_binary(url, opts) do
    case Keyword.get(opts, :http_get) do
      client when is_function(client, 1) ->
        case client.(url) do
          {:ok, body} when is_binary(body) -> {:ok, body}
          {:error, reason} -> {:error, reason}
          _other -> {:error, :invalid_http_response}
        end

      _other ->
        httpc_get_binary(url, opts)
    end
  end

  defp httpc_get_binary(url, opts) do
    with :ok <- ensure_http_started() do
      timeout = Keyword.get(opts, :http_timeout_ms, @default_http_timeout_ms)

      request = {String.to_charlist(url), []}

      http_options =
        [
          timeout: timeout,
          connect_timeout: timeout,
          autoredirect: false
        ] ++ ssl_options(url)

      case :httpc.request(:get, request, http_options, body_format: :binary) do
        {:ok, {{_version, status, _reason}, _headers, body}} when status in 200..299 ->
          {:ok, body}

        {:ok, {{_version, status, _reason}, _headers, body}} ->
          {:error, {:http_status, status, response_error(body)}}

        {:error, reason} ->
          {:error, {:http_error, reason}}
      end
    end
  end

  defp ensure_http_started do
    case Application.ensure_all_started(:inets) do
      {:ok, _apps} -> :ok
      {:error, {:already_started, _app}} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp ssl_options("https://" <> _rest) do
    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4
      ]
    ]
  rescue
    _error -> [ssl: [verify: :verify_none]]
  end

  defp ssl_options(_url), do: []

  defp validate_build(manifest, opts) do
    with true <-
           value(manifest, :artifactType) == @artifact_type || {:error, :invalid_artifact_type} do
      raw_version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)

      version_info =
        if Keyword.get(opts, :ignore_effective_status) == true do
          raw_version_info
        else
          effective_version_info(raw_version_info)
        end

      current_build_id = string_value(value(version_info || %{}, :buildId))
      from_build_id = string_value(value(manifest, :fromBuildId))

      installed_build_id =
        string_value(
          value(version_info || %{}, :physicalBuildId) ||
            value(raw_version_info || %{}, :physicalBuildId) ||
            value(raw_version_info || %{}, :buildId)
        )

      installed_commit_sha =
        string_value(
          value(version_info || %{}, :physicalCommitSha) ||
            value(raw_version_info || %{}, :physicalCommitSha) ||
            value(raw_version_info || %{}, :commitSha)
        )

      cond do
        is_binary(from_build_id) and is_binary(current_build_id) and
            from_build_id != current_build_id ->
          {:error, {:build_mismatch, from_build_id, current_build_id}}

        true ->
          {:ok,
           %{
             current_build_id: current_build_id,
             installed_build_id: installed_build_id,
             installed_commit_sha: installed_commit_sha
           }}
      end
    else
      {:error, _reason} = error -> error
      _other -> {:error, :invalid_artifact_type}
    end
  end

  defp validate_beam_files(manifest, artifact_dir, opts) do
    files = value(manifest, :beamFiles) || value(manifest, :beams) || []

    cond do
      not is_list(files) ->
        {:error, :invalid_beam_files}

      files == [] ->
        {:ok, []}

      true ->
        files
        |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
          case validate_beam_file(entry, artifact_dir, opts) do
            {:ok, module_plan} -> {:cont, {:ok, [module_plan | acc]}}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)
        |> case do
          {:ok, modules} -> {:ok, Enum.reverse(modules)}
          {:error, _reason} = error -> error
        end
    end
  end

  defp validate_beam_file(%{} = entry, artifact_dir, opts) do
    with {:ok, module} <- module_atom(value(entry, :module)),
         :ok <- validate_module_allowed(module),
         {:ok, path} <- beam_path(entry, artifact_dir),
         {:ok, stat} <- File.stat(path),
         :ok <- validate_bytes(entry, stat.size),
         {:ok, bytes} <- File.read(path),
         :ok <- validate_sha256(entry, bytes),
         :ok <- validate_beam_exports(module, path, opts) do
      {:ok,
       %{
         module: module,
         moduleName: module_name(module),
         beamPath: path,
         manifestPath: string_value(value(entry, :path) || value(entry, :beamPath)),
         sha256: sha256(bytes),
         bytes: byte_size(bytes),
         quiesce: quiesce_for_module(module)
       }}
    end
  end

  defp validate_beam_file(_entry, _artifact_dir, _opts), do: {:error, :invalid_beam_file}

  defp validate_static_files(manifest, artifact_dir, opts) do
    files = value(manifest, :staticFiles) || []

    cond do
      not is_list(files) ->
        {:error, :invalid_static_files}

      files == [] ->
        {:ok, []}

      true ->
        files
        |> Enum.reduce_while({:ok, []}, fn entry, {:ok, acc} ->
          case validate_static_file(entry, artifact_dir, opts) do
            {:ok, static_plan} -> {:cont, {:ok, [static_plan | acc]}}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)
        |> case do
          {:ok, static_files} -> {:ok, Enum.reverse(static_files)}
          {:error, _reason} = error -> error
        end
    end
  end

  defp validate_static_file(%{} = entry, artifact_dir, opts) do
    with {:ok, release_path} <- static_release_path(entry),
         {:ok, patch_path} <- static_patch_path(entry, artifact_dir),
         {:ok, stat} <- File.stat(patch_path),
         :ok <- validate_static_bytes(entry, release_path, stat.size),
         {:ok, bytes} <- File.read(patch_path),
         :ok <- validate_static_sha256(entry, release_path, bytes),
         {:ok, target_path} <- static_target_path(release_path, opts) do
      {:ok,
       %{
         path: release_path,
         patchPath: string_value(value(entry, :patchPath) || value(entry, :path)),
         staticPath: patch_path,
         targetPath: target_path,
         sha256: sha256(bytes),
         bytes: byte_size(bytes)
       }}
    end
  end

  defp validate_static_file(_entry, _artifact_dir, _opts), do: {:error, :invalid_static_file}

  defp validate_patch_not_empty([], []), do: {:error, :missing_hot_patch_files}
  defp validate_patch_not_empty(_modules, _static_files), do: :ok

  defp static_release_path(entry) do
    case string_value(value(entry, :path) || value(entry, :targetPath)) do
      path when is_binary(path) ->
        cond do
          unsafe_relative_path?(path) ->
            {:error, {:unsafe_static_release_path, path}}

          static_release_path_allowed?(path) ->
            {:ok, path}

          true ->
            {:error, {:static_release_path_not_allowed, path}}
        end

      _other ->
        {:error, :missing_static_release_path}
    end
  end

  defp static_release_path_allowed?(path) do
    parts = Path.split(path)

    length(parts) >= 5 and
      Enum.at(parts, 0) == "lib" and
      Enum.at(parts, 2) == "priv" and
      Enum.at(parts, 3) in @static_priv_roots and
      Path.extname(path) not in [".so", ".dylib"]
  end

  defp static_patch_path(entry, artifact_dir) do
    case string_value(value(entry, :patchPath) || value(entry, :path)) do
      path when is_binary(path) ->
        expanded =
          if Path.type(path) == :absolute do
            Path.expand(path)
          else
            Path.expand(path, artifact_dir || File.cwd!())
          end

        cond do
          unsafe_relative_path?(path) ->
            {:error, {:unsafe_static_patch_path, path}}

          is_binary(artifact_dir) and not under_dir?(expanded, artifact_dir) ->
            {:error, {:static_path_outside_artifact_dir, path}}

          true ->
            {:ok, expanded}
        end

      _other ->
        {:error, {:missing_static_patch_path, value(entry, :path)}}
    end
  end

  defp static_target_path(release_path, opts) do
    root = release_root(opts)
    target = Path.expand(release_path, root)

    if under_dir?(target, root) do
      {:ok, target}
    else
      {:error, {:static_target_outside_release_root, release_path}}
    end
  end

  defp validate_static_bytes(entry, path, actual_size) do
    expected = int_value(value(entry, :bytes))

    if is_integer(expected) and expected != actual_size do
      {:error, {:static_size_mismatch, path, expected, actual_size}}
    else
      :ok
    end
  end

  defp validate_static_sha256(entry, path, bytes) do
    expected = string_value(value(entry, :sha256))

    cond do
      not is_binary(expected) or expected == "" ->
        {:error, {:missing_static_sha256, path}}

      String.downcase(expected) == sha256(bytes) ->
        :ok

      true ->
        {:error, {:static_sha256_mismatch, path}}
    end
  end

  defp validate_bytes(entry, actual_size) do
    expected = int_value(value(entry, :bytes))

    if is_integer(expected) and expected != actual_size do
      {:error, {:beam_size_mismatch, value(entry, :module), expected, actual_size}}
    else
      :ok
    end
  end

  defp validate_sha256(entry, bytes) do
    expected = string_value(value(entry, :sha256))

    cond do
      not is_binary(expected) or expected == "" ->
        {:error, {:missing_beam_sha256, value(entry, :module)}}

      String.downcase(expected) == sha256(bytes) ->
        :ok

      true ->
        {:error, {:beam_sha256_mismatch, value(entry, :module)}}
    end
  end

  defp validate_beam_exports(module, path, _opts) do
    with {:ok, {^module, chunks}} <- :beam_lib.chunks(String.to_charlist(path), [:exports]),
         exports when is_list(exports) <- Keyword.get(chunks, :exports) do
      required = Map.get(@required_exports, module, [])
      missing = Enum.reject(required, &(&1 in exports))

      if missing == [] do
        :ok
      else
        {:error, {:missing_required_exports, module_name(module), missing}}
      end
    else
      {:ok, {other_module, _chunks}} ->
        {:error, {:beam_module_mismatch, module_name(module), module_name(other_module)}}

      {:error, reason} ->
        {:error, {:beam_export_read_failed, path, reason}}

      _other ->
        {:error, {:beam_export_read_failed, path, :invalid_exports}}
    end
  end

  defp beam_path(entry, artifact_dir) do
    case string_value(value(entry, :path) || value(entry, :beamPath)) do
      path when is_binary(path) ->
        expanded =
          if Path.type(path) == :absolute do
            Path.expand(path)
          else
            Path.expand(path, artifact_dir || File.cwd!())
          end

        if is_binary(artifact_dir) and not under_dir?(expanded, artifact_dir) do
          {:error, {:beam_path_outside_artifact_dir, path}}
        else
          {:ok, expanded}
        end

      _other ->
        {:error, {:missing_beam_path, value(entry, :module)}}
    end
  end

  defp under_dir?(path, dir) do
    path = Path.expand(path)
    dir = Path.expand(dir)
    path == dir or String.starts_with?(path, dir <> "/")
  end

  defp module_atom(value) when is_atom(value), do: {:ok, value}

  defp module_atom(value) when is_binary(value) do
    module_name =
      if String.starts_with?(value, "Elixir.") do
        value
      else
        "Elixir." <> value
      end

    {:ok, String.to_existing_atom(module_name)}
  rescue
    ArgumentError -> {:error, {:unknown_module, value}}
  end

  defp module_atom(value), do: {:error, {:invalid_module, value}}

  defp validate_module_allowed(module) do
    cond do
      module in @deny_modules or denied_prefix?(module) ->
        {:error, {:module_denied, module_name(module)}}

      module in allowed_modules() ->
        :ok

      true ->
        {:error, {:module_not_allowed, module_name(module)}}
    end
  end

  defp denied_prefix?(module) do
    name = Atom.to_string(module)
    Enum.any?(@deny_prefixes, &String.starts_with?(name, &1))
  end

  defp allowed_modules do
    configured = Application.get_env(:sesame_dvr, :hot_patch_allowed_modules, [])
    @default_allowed_modules ++ List.wrap(configured)
  end

  defp maybe_put_effective_commit(version_info, commit_sha)
       when is_binary(commit_sha) and commit_sha != "" do
    version_info
    |> Map.put(:commitSha, commit_sha)
    |> Map.put(:commit, String.slice(commit_sha, 0, 12))
  end

  defp maybe_put_effective_commit(version_info, _commit_sha), do: version_info

  defp manifest_quiesce(manifest, modules) do
    explicit =
      manifest
      |> value(:requiresQuiesce)
      |> List.wrap()
      |> Enum.map(&normalize_quiesce/1)
      |> Enum.reject(&is_nil/1)

    inferred =
      modules
      |> Enum.flat_map(&Map.get(&1, :quiesce, []))
      |> Enum.reject(&is_nil/1)

    (explicit ++ inferred)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp quiesce_for_module(SesameDvr.Retention.Scheduler), do: [:retention_scheduler]
  defp quiesce_for_module(SesameDvr.Retention.Cleaner), do: [:retention_scheduler]

  defp quiesce_for_module(SesameDvr.Storage.CameraIndexMaterializer),
    do: [:camera_index_materializer]

  defp quiesce_for_module(SesameDvr.Storage.VolumeIndexMaterializer),
    do: [:volume_index_materializer]

  defp quiesce_for_module(_module), do: []

  defp normalize_quiesce(value) when is_atom(value) do
    value |> Atom.to_string() |> normalize_quiesce()
  end

  defp normalize_quiesce(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      value when value in ["retention", "retention_scheduler", "scheduler"] ->
        :retention_scheduler

      value when value in ["camera", "camera_index", "camera_index_materializer"] ->
        :camera_index_materializer

      value when value in ["volume", "volume_index", "volume_index_materializer"] ->
        :volume_index_materializer

      _other ->
        nil
    end
  end

  defp normalize_quiesce(_value), do: nil

  defp quiesce_subsystem(:retention_scheduler, timeout_ms) do
    before = safe_call(fn -> RetentionScheduler.metrics(500) end, %{status: "unavailable"})
    previous_enabled = Map.get(before, :enabled)

    result =
      if Map.get(before, :status) == "unavailable" do
        :ok
      else
        RetentionScheduler.update_runtime(%{enabled: false}, timeout_ms)
      end

    with :ok <- normalize_update_result(result),
         :ok <-
           wait_until(timeout_ms, fn ->
             metrics =
               safe_call(fn -> RetentionScheduler.metrics(500) end, %{status: "unavailable"})

             Map.get(metrics, :status) != "running"
           end) do
      {:ok,
       %{
         name: :retention_scheduler,
         previousEnabled: previous_enabled,
         before: before
       }}
    end
  end

  defp quiesce_subsystem(:camera_index_materializer, timeout_ms) do
    before = CameraIndexMaterializer.stats(500)
    previous_enabled = Map.get(before, :enabled)

    result =
      if Map.get(before, :running) == false do
        :ok
      else
        CameraIndexMaterializer.update_runtime(%{enabled: false}, timeout_ms)
      end

    with :ok <- normalize_update_result(result),
         :ok <-
           wait_until(timeout_ms, fn ->
             stats = CameraIndexMaterializer.stats(500)
             (Map.get(stats, :activeWorkers) || 0) == 0
           end) do
      {:ok,
       %{
         name: :camera_index_materializer,
         previousEnabled: previous_enabled,
         before: before
       }}
    end
  end

  defp quiesce_subsystem(:volume_index_materializer, timeout_ms) do
    before = VolumeIndexMaterializer.stats(500)
    previous_enabled = Map.get(before, :enabled)

    result =
      if Map.get(before, :running) == false do
        :ok
      else
        VolumeIndexMaterializer.update_runtime(%{enabled: false}, timeout_ms)
      end

    with :ok <- normalize_update_result(result) do
      {:ok,
       %{
         name: :volume_index_materializer,
         previousEnabled: previous_enabled,
         before: before
       }}
    end
  end

  defp quiesce_subsystem(subsystem, _timeout_ms),
    do: {:error, {:unknown_quiesce_subsystem, subsystem}}

  defp resume_subsystem(%{name: :retention_scheduler, previousEnabled: enabled})
       when is_boolean(enabled) do
    _ = RetentionScheduler.update_runtime(%{enabled: enabled}, 5_000)
    :ok
  end

  defp resume_subsystem(%{name: :camera_index_materializer, previousEnabled: enabled})
       when is_boolean(enabled) do
    _ = CameraIndexMaterializer.update_runtime(%{enabled: enabled}, 5_000)
    :ok
  end

  defp resume_subsystem(%{name: :volume_index_materializer, previousEnabled: enabled})
       when is_boolean(enabled) do
    _ = VolumeIndexMaterializer.update_runtime(%{enabled: enabled}, 5_000)
    :ok
  end

  defp resume_subsystem(_state), do: :ok

  defp load_module(%{module: module, beamPath: path} = module_plan) do
    with {:ok, old_bytes, old_path} <- current_beam(module),
         true <- :code.soft_purge(module) || {:error, :old_code_busy},
         :ok <- code_delete(module),
         :ok <- ensure_deleted_code_not_busy(module, old_path, old_bytes),
         {:ok, new_bytes} <- File.read(path),
         {:module, ^module} <- :code.load_binary(module, String.to_charlist(path), new_bytes) do
      {:ok,
       module_plan
       |> Map.take([:module, :moduleName])
       |> Map.merge(%{
         oldBytes: old_bytes,
         oldPath: old_path,
         newPath: path
       })}
    else
      {:error, _reason} = error -> error
      false -> {:error, :old_code_busy}
      other -> {:error, {:load_binary_failed, other}}
    end
  end

  defp ensure_deleted_code_not_busy(module, old_path, old_bytes) do
    if :code.soft_purge(module) do
      :ok
    else
      _ =
        :code.load_binary(module, String.to_charlist(old_path || module_name(module)), old_bytes)

      {:error, :soft_purge_failed}
    end
  end

  defp current_beam(module) do
    case :code.which(module) do
      path when is_list(path) ->
        path = List.to_string(path)

        with {:ok, bytes} <- File.read(path) do
          {:ok, bytes, path}
        end

      _other ->
        {:error, {:current_beam_unavailable, module_name(module)}}
    end
  end

  defp code_delete(module) do
    case :code.delete(module) do
      true -> :ok
      false -> {:error, :code_delete_failed}
    end
  end

  defp rollback_loaded(loaded) when is_list(loaded) do
    Enum.each(loaded, fn %{module: module, oldPath: old_path, oldBytes: old_bytes} ->
      _ = :code.soft_purge(module)
      _ = :code.delete(module)

      _ =
        :code.load_binary(module, String.to_charlist(old_path || module_name(module)), old_bytes)
    end)

    :ok
  end

  defp smoke(%{dryRun: true}, _opts), do: :ok

  defp smoke(%{modules: modules}, _opts) do
    modules
    |> Enum.map(&Map.get(&1, :module))
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn module, :ok ->
      case smoke_module(module) do
        :ok -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, {:smoke_failed, module_name(module), reason}}}
      end
    end)
  end

  defp smoke_module(module) do
    cond do
      function_exported?(module, :hot_patch_smoke, 0) ->
        case apply(module, :hot_patch_smoke, []) do
          :ok -> :ok
          {:ok, _value} -> :ok
          other -> {:error, other}
        end

      module == RetentionScheduler ->
        _ = RetentionScheduler.metrics(500)
        :ok

      module == CameraIndexMaterializer ->
        _ = CameraIndexMaterializer.stats(500)
        :ok

      module == VolumeIndexMaterializer ->
        _ = VolumeIndexMaterializer.stats(500)
        :ok

      true ->
        :ok
    end
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp maybe_persist_journal(%{dryRun: true} = patch, _opts), do: {:ok, patch}

  defp maybe_persist_journal(patch, opts) do
    if Keyword.get(opts, :skip_journal) == true do
      {:ok, patch}
    else
      with {:ok, patch} <- ensure_durable_patch_artifact(patch),
           :ok <- append_journal_patch(patch) do
        {:ok, patch}
      end
    end
  end

  defp ensure_durable_patch_artifact(patch) do
    durable_dir = hot_patch_staging_dir(patch)
    manifest_path = Path.join(durable_dir, "manifest.json")

    with :ok <- File.mkdir_p(durable_dir),
         {:ok, manifest} <- durable_manifest(patch, durable_dir),
         {:ok, json} <- Jason.encode(manifest),
         :ok <- RawFileIO.write(manifest_path, json <> "\n", class: :control) do
      {:ok,
       patch
       |> Map.put(:artifactDir, durable_dir)
       |> Map.put(:manifestPath, manifest_path)
       |> Map.put(:manifest, manifest)}
    else
      {:error, _reason} = error -> error
      error -> {:error, {:hot_patch_artifact_persist_failed, error}}
    end
  end

  defp durable_manifest(patch, durable_dir) do
    modules = Map.get(patch, :modules, [])
    static_files = Map.get(patch, :staticFiles, [])

    with {:ok, beam_files} <- durable_beam_files(modules, durable_dir),
         {:ok, static_files} <- durable_static_files(static_files, durable_dir) do
      manifest =
        patch
        |> Map.get(:manifest, %{})
        |> stringify_map()
        |> Map.merge(%{
          "artifactType" => @artifact_type,
          "patchId" => Map.get(patch, :patchId),
          "fromBuildId" => Map.get(patch, :fromBuildId),
          "toBuildId" => Map.get(patch, :toBuildId),
          "commitSha" => Map.get(patch, :commitSha),
          "requiresQuiesce" => Map.get(patch, :quiesce, []),
          "beamFiles" => beam_files,
          "staticFiles" => static_files
        })

      {:ok, compact_string_map(manifest)}
    end
  end

  defp durable_beam_files(modules, durable_dir) do
    modules
    |> Enum.reduce_while({:ok, []}, fn module_plan, {:ok, acc} ->
      rel_path = durable_beam_relative_path(module_plan)
      target = Path.expand(rel_path, durable_dir)

      with true <-
             under_dir?(target, durable_dir) ||
               {:error, {:beam_path_outside_artifact_dir, rel_path}},
           :ok <- File.mkdir_p(Path.dirname(target)),
           :ok <- copy_if_needed(Map.get(module_plan, :beamPath), target) do
        entry = %{
          "module" => Map.get(module_plan, :moduleName),
          "path" => rel_path,
          "sha256" => Map.get(module_plan, :sha256),
          "bytes" => Map.get(module_plan, :bytes)
        }

        {:cont, {:ok, [entry | acc]}}
      else
        {:error, reason} -> {:halt, {:error, reason}}
        error -> {:halt, {:error, {:beam_stage_failed, rel_path, error}}}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, _reason} = error -> error
    end
  end

  defp durable_beam_relative_path(module_plan) do
    case Map.get(module_plan, :manifestPath) do
      path when is_binary(path) ->
        if unsafe_relative_path?(path), do: default_beam_relative_path(module_plan), else: path

      _other ->
        default_beam_relative_path(module_plan)
    end
  end

  defp default_beam_relative_path(module_plan) do
    "beams/#{Path.basename(Map.get(module_plan, :beamPath) || Map.get(module_plan, :moduleName))}"
  end

  defp durable_static_files(static_files, durable_dir) do
    static_files
    |> Enum.reduce_while({:ok, []}, fn static_plan, {:ok, acc} ->
      rel_path = durable_static_relative_path(static_plan)
      target = Path.expand(rel_path, durable_dir)

      with true <-
             under_dir?(target, durable_dir) ||
               {:error, {:static_path_outside_artifact_dir, rel_path}},
           :ok <- File.mkdir_p(Path.dirname(target)),
           :ok <- copy_if_needed(Map.get(static_plan, :staticPath), target) do
        entry = %{
          "path" => Map.get(static_plan, :path),
          "patchPath" => rel_path,
          "sha256" => Map.get(static_plan, :sha256),
          "bytes" => Map.get(static_plan, :bytes)
        }

        {:cont, {:ok, [entry | acc]}}
      else
        {:error, reason} -> {:halt, {:error, reason}}
        error -> {:halt, {:error, {:static_stage_failed, rel_path, error}}}
      end
    end)
    |> case do
      {:ok, entries} -> {:ok, Enum.reverse(entries)}
      {:error, _reason} = error -> error
    end
  end

  defp durable_static_relative_path(static_plan) do
    case Map.get(static_plan, :patchPath) do
      path when is_binary(path) ->
        if unsafe_relative_path?(path), do: default_static_relative_path(static_plan), else: path

      _other ->
        default_static_relative_path(static_plan)
    end
  end

  defp default_static_relative_path(static_plan) do
    "static/#{Map.get(static_plan, :path)}"
  end

  defp copy_if_needed(source, target) when is_binary(source) and is_binary(target) do
    if Path.expand(source) == Path.expand(target) do
      :ok
    else
      File.cp(source, target)
    end
  end

  defp copy_if_needed(_source, _target), do: {:error, :missing_hot_patch_source}

  defp append_journal_patch(patch) do
    with {:ok, journal} <- journal_for_append(patch),
         :ok <- validate_journal_append(journal, patch),
         journal <- append_journal_entry(journal, patch),
         :ok <- write_journal(journal) do
      :ok
    end
  end

  defp journal_for_append(patch) do
    case read_journal() do
      {:ok, journal} ->
        {:ok, journal}

      :missing ->
        installed_build_id = Map.get(patch, :installedBuildId) || Map.get(patch, :fromBuildId)
        current_build_id = Map.get(patch, :currentBuildId) || Map.get(patch, :fromBuildId)

        if string_value(installed_build_id) not in [nil, "", string_value(current_build_id)] do
          {:error,
           {:missing_hot_patch_journal_for_effective_build, string_value(installed_build_id),
            string_value(current_build_id)}}
        else
          {:ok,
           %{
             "schema" => "sesame-dvr-hot-patch-journal-v1",
             "installedBuildId" => installed_build_id,
             "installedCommitSha" => Map.get(patch, :installedCommitSha) || physical_commit_sha(),
             "effectiveBuildId" => current_build_id,
             "effectiveCommitSha" => Map.get(patch, :installedCommitSha) || physical_commit_sha(),
             "appliedPatches" => []
           }}
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp validate_journal_append(journal, patch) do
    expected_from = string_value(value(journal, :effectiveBuildId))
    from_build = string_value(Map.get(patch, :fromBuildId))

    cond do
      expected_from == "" or from_build == "" ->
        :ok

      expected_from == from_build ->
        :ok

      true ->
        {:error, {:hot_patch_journal_chain_mismatch, expected_from, from_build}}
    end
  end

  defp append_journal_entry(journal, patch) do
    entry = journal_entry(patch)
    entries = journal_entries(journal) ++ [entry]

    journal
    |> Map.put("effectiveBuildId", Map.get(patch, :toBuildId))
    |> Map.put("effectiveCommitSha", Map.get(patch, :commitSha))
    |> Map.put("updatedAt", now_iso8601())
    |> Map.put("appliedPatches", entries)
  end

  defp journal_entry(patch) do
    %{
      "patchId" => Map.get(patch, :patchId),
      "fromBuildId" => Map.get(patch, :fromBuildId),
      "toBuildId" => Map.get(patch, :toBuildId),
      "commitSha" => Map.get(patch, :commitSha),
      "artifactDir" => Map.get(patch, :artifactDir),
      "manifestPath" => Map.get(patch, :manifestPath),
      "modules" =>
        patch
        |> Map.get(:modules, [])
        |> Enum.map(fn module_plan ->
          %{
            "module" => Map.get(module_plan, :moduleName),
            "path" => durable_beam_relative_path(module_plan),
            "sha256" => Map.get(module_plan, :sha256),
            "bytes" => Map.get(module_plan, :bytes)
          }
          |> compact_string_map()
        end),
      "staticFiles" =>
        patch
        |> Map.get(:staticFiles, [])
        |> Enum.map(fn static_plan ->
          %{
            "path" => Map.get(static_plan, :path),
            "patchPath" => durable_static_relative_path(static_plan),
            "sha256" => Map.get(static_plan, :sha256),
            "bytes" => Map.get(static_plan, :bytes)
          }
          |> compact_string_map()
        end),
      "appliedAt" => now_iso8601()
    }
    |> compact_string_map()
  end

  defp put_rollback(%{dryRun: true}, _loaded, _quiesce, _static), do: :ok

  defp put_rollback(patch, loaded, quiesce, static) do
    :persistent_term.put(@rollback_key, %{
      patch: patch,
      loaded: loaded,
      quiesce: quiesce,
      static: static
    })

    :ok
  end

  defp put_status(status) do
    status = Map.put(status, :updatedAt, now_iso8601())
    :persistent_term.put(@status_key, status)
    write_status_file(status)
    status
  end

  defp write_status_file(status) do
    path = status_path()

    with :ok <- File.mkdir_p(Path.dirname(path)),
         {:ok, json} <- Jason.encode(status),
         :ok <- RawFileIO.write(path, json <> "\n", class: :control) do
      :ok
    else
      _other -> :ok
    end
  end

  defp persisted_status do
    with {:ok, body} <- RawFileIO.read(status_path()),
         {:ok, %{} = decoded} <- Jason.decode(body),
         %{} = status <- atomize_known_status(decoded),
         true <- persisted_status_matches_physical_build?(status) do
      status
    else
      _other -> nil
    end
  end

  defp persisted_status_matches_physical_build?(%{status: "applied"} = status) do
    physical_build = physical_build_id([])

    persisted_base_build =
      status
      |> persisted_status_base_build_id()
      |> string_value()

    physical_build == "" or
      (persisted_base_build != "" and persisted_base_build == physical_build)
  end

  defp persisted_status_matches_physical_build?(_status), do: true

  defp persisted_status_base_build_id(status) do
    Map.get(status, :installedBuildId) ||
      Map.get(status, :physicalBuildId) ||
      Map.get(status, :currentBuildId) ||
      Map.get(status, :fromBuildId)
  end

  defp journal_status do
    with {:ok, %{} = journal} <- read_journal() do
      journal_status(journal)
    else
      _other -> nil
    end
  end

  defp journal_status(%{} = journal) do
    entries = journal_entries(journal)

    if entries == [] do
      nil
    else
      last = List.last(entries) || %{}

      %{
        status: "applied",
        running: false,
        stage: "applied",
        artifactType: @artifact_type,
        patchId: string_value(value(last, :patchId)),
        fromBuildId: string_value(value(last, :fromBuildId)),
        toBuildId: string_value(value(journal, :effectiveBuildId) || value(last, :toBuildId)),
        commitSha: string_value(value(journal, :effectiveCommitSha) || value(last, :commitSha)),
        installedBuildId: string_value(value(journal, :installedBuildId)),
        installedCommitSha: string_value(value(journal, :installedCommitSha)),
        effectiveBuildId:
          string_value(value(journal, :effectiveBuildId) || value(last, :toBuildId)),
        effectiveCommitSha:
          string_value(value(journal, :effectiveCommitSha) || value(last, :commitSha)),
        appliedPatchCount: length(entries),
        appliedPatches: Enum.map(entries, &journal_patch_summary/1),
        rollbackAvailable: :persistent_term.get(@rollback_key, nil) != nil,
        updatedAt: string_value(value(journal, :updatedAt))
      }
      |> reject_empty_values()
    end
  end

  defp applied_static_overlay_path(release_path) when is_binary(release_path) do
    applied_static_overlay_path(fn path -> path == release_path end)
  end

  defp applied_static_overlay_path(match?) when is_function(match?, 1) do
    with {:ok, %{} = journal} <- read_journal(),
         false <- installed_build_mismatch?(journal, []) do
      journal
      |> journal_entries()
      |> Enum.reverse()
      |> Enum.find_value(&journal_static_overlay_path(&1, match?))
    else
      _other -> nil
    end
  end

  defp applied_static_overlay_path_by_suffix(suffix) when is_binary(suffix) do
    applied_static_overlay_path(fn path -> String.ends_with?(path, suffix) end)
  end

  defp journal_static_overlay_path(entry, match?) do
    artifact_dir = string_value(value(entry, :artifactDir))
    files = value(entry, :staticFiles)

    if is_binary(artifact_dir) and is_list(files) do
      Enum.find_value(files, fn file ->
        release_path = string_value(value(file, :path))

        if is_binary(release_path) and match?.(release_path) do
          patch_path = string_value(value(file, :patchPath) || value(file, :path))

          if is_binary(patch_path) do
            path = Path.expand(patch_path, artifact_dir)

            if under_dir?(path, artifact_dir) and
                 RawFileIO.regular?(path, source: :hot_patch_artifact_regular) do
              path
            end
          end
        end
      end)
    end
  end

  defp journal_patch_summary(entry) do
    %{
      patchId: string_value(value(entry, :patchId)),
      fromBuildId: string_value(value(entry, :fromBuildId)),
      toBuildId: string_value(value(entry, :toBuildId)),
      commitSha: string_value(value(entry, :commitSha)),
      staticFiles: value(entry, :staticFiles),
      appliedAt: string_value(value(entry, :appliedAt))
    }
    |> reject_empty_values()
  end

  defp read_journal do
    case :persistent_term.get(@journal_key, :unset) do
      :unset ->
        read_journal_file()

      journal ->
        {:ok, journal}
    end
  end

  defp read_journal_file do
    case RawFileIO.read(journal_path()) do
      {:ok, body} ->
        case Jason.decode(body) do
          {:ok, %{} = journal} ->
            :persistent_term.put(@journal_key, journal)
            {:ok, journal}

          {:ok, _other} ->
            {:error, :invalid_hot_patch_journal}

          {:error, error} ->
            {:error, {:invalid_hot_patch_journal_json, Exception.message(error)}}
        end

      {:error, :enoent} ->
        :missing

      {:error, reason} ->
        {:error, {:hot_patch_journal_read_failed, reason}}
    end
  end

  defp write_journal(journal) do
    path = journal_path()

    with :ok <- File.mkdir_p(Path.dirname(path)),
         {:ok, json} <- Jason.encode(journal),
         :ok <- RawFileIO.write(path, json <> "\n", class: :control) do
      :persistent_term.put(@journal_key, journal)
      :ok
    end
  end

  defp journal_path do
    Application.get_env(:sesame_dvr, :hot_patch_journal_path) ||
      Path.join(hot_patch_root_dir(), "journal.json")
  end

  defp status_path do
    Application.get_env(:sesame_dvr, :hot_patch_status_path) ||
      Path.join([state_dir(), "update", "hot_patch_status.json"])
  end

  defp state_dir do
    System.get_env("SESAME_DVR_STATE_DIR") ||
      Application.get_env(:sesame_dvr, :state_dir) ||
      @default_state_dir
  end

  defp release_root(opts) do
    case Keyword.get(opts, :release_root) || Application.get_env(:sesame_dvr, :release_root) do
      root when is_binary(root) ->
        Path.expand(root)

      _other ->
        release_root_from_priv()
    end
  end

  defp release_root_from_priv do
    case :code.priv_dir(:sesame_dvr) do
      path when is_list(path) ->
        path
        |> List.to_string()
        |> Path.expand()
        |> Path.join("../../..")
        |> Path.expand()

      _other ->
        File.cwd!()
    end
  end

  defp default_status do
    %{
      status: "idle",
      running: false,
      stage: "idle",
      patchId: nil,
      rollbackAvailable: :persistent_term.get(@rollback_key, nil) != nil,
      allowedModules: allowed_modules() |> Enum.uniq() |> Enum.map(&module_name/1)
    }
  end

  defp running_status(stage, nil) do
    %{
      status: "running",
      running: true,
      stage: stage,
      startedAt: now_iso8601(),
      rollbackAvailable: :persistent_term.get(@rollback_key, nil) != nil
    }
  end

  defp running_status(stage, patch) do
    patch
    |> base_status()
    |> Map.merge(%{
      status: "running",
      running: true,
      stage: stage,
      rollbackAvailable: :persistent_term.get(@rollback_key, nil) != nil
    })
  end

  defp failed_status(base, reason) do
    base
    |> Map.merge(%{
      status: "failed",
      running: false,
      stage: "failed",
      error: error_summary(reason),
      finishedAt: now_iso8601()
    })
  end

  defp rollback_status(patch) do
    case pop_journal_patch(patch) do
      {:ok, %{} = previous_status} ->
        previous_status
        |> Map.merge(%{
          stage: "rolled_back",
          rollbackAvailable: false,
          finishedAt: now_iso8601()
        })

      _other ->
        patch
        |> base_status()
        |> Map.merge(%{
          status: "rolled_back",
          running: false,
          stage: "rolled_back",
          rollbackAvailable: false,
          finishedAt: now_iso8601()
        })
    end
  end

  defp pop_journal_patch(patch) do
    with {:ok, journal} <- read_journal() do
      entries = journal_entries(journal)
      last = List.last(entries)

      if journal_entry_matches_patch?(last, patch) do
        updated_entries = Enum.drop(entries, -1)
        updated_journal = rebuild_journal_after_pop(journal, updated_entries)

        with :ok <- write_journal(updated_journal) do
          {:ok, if(updated_entries == [], do: nil, else: journal_status(updated_journal))}
        end
      else
        {:ok, journal_status(journal)}
      end
    else
      :missing -> {:ok, nil}
      {:error, _reason} = error -> error
    end
  end

  defp journal_entry_matches_patch?(nil, _patch), do: false

  defp journal_entry_matches_patch?(entry, patch) do
    string_value(value(entry, :patchId)) == string_value(Map.get(patch, :patchId)) and
      string_value(value(entry, :toBuildId)) == string_value(Map.get(patch, :toBuildId))
  end

  defp rebuild_journal_after_pop(journal, [] = entries) do
    journal
    |> Map.put("effectiveBuildId", value(journal, :installedBuildId))
    |> Map.put("effectiveCommitSha", value(journal, :installedCommitSha))
    |> Map.put("updatedAt", now_iso8601())
    |> Map.put("appliedPatches", entries)
  end

  defp rebuild_journal_after_pop(journal, entries) do
    last = List.last(entries)

    journal
    |> Map.put("effectiveBuildId", value(last, :toBuildId))
    |> Map.put("effectiveCommitSha", value(last, :commitSha))
    |> Map.put("updatedAt", now_iso8601())
    |> Map.put("appliedPatches", entries)
  end

  defp base_status(patch) when is_map(patch) do
    %{
      artifactType: @artifact_type,
      patchId: Map.get(patch, :patchId),
      fromBuildId: Map.get(patch, :fromBuildId),
      toBuildId: Map.get(patch, :toBuildId),
      commitSha: Map.get(patch, :commitSha),
      currentBuildId: Map.get(patch, :currentBuildId),
      installedBuildId: Map.get(patch, :installedBuildId),
      installedCommitSha: Map.get(patch, :installedCommitSha),
      modules:
        patch |> Map.get(:modules, []) |> Enum.map(&Map.take(&1, [:moduleName, :bytes, :sha256])),
      staticFiles:
        patch
        |> Map.get(:staticFiles, [])
        |> Enum.map(&Map.take(&1, [:path, :bytes, :sha256])),
      quiesce: Map.get(patch, :quiesce, []),
      dryRun: Map.get(patch, :dryRun, false),
      startedAt: Map.get(patch, :startedAt)
    }
  end

  defp hot_patch_status_summary(patch) when is_map(patch) do
    patch
    |> base_status()
    |> Map.merge(%{
      installedBuildId: Map.get(patch, :installedBuildId),
      effectiveBuildId: Map.get(patch, :effectiveBuildId) || Map.get(patch, :toBuildId),
      appliedPatchCount: Map.get(patch, :appliedPatchCount),
      appliedPatches: Map.get(patch, :appliedPatches)
    })
    |> reject_empty_values()
  end

  defp atomize_known_status(map) when is_map(map) do
    map
    |> Enum.map(fn {key, value} -> {status_key(key), value} end)
    |> Map.new()
  end

  defp status_key(key) when is_atom(key), do: key

  defp status_key(key) when is_binary(key) do
    case key do
      "status" -> :status
      "running" -> :running
      "stage" -> :stage
      "patchId" -> :patchId
      "rollbackAvailable" -> :rollbackAvailable
      "artifactType" -> :artifactType
      "fromBuildId" -> :fromBuildId
      "toBuildId" -> :toBuildId
      "commitSha" -> :commitSha
      "currentBuildId" -> :currentBuildId
      "installedBuildId" -> :installedBuildId
      "installedCommitSha" -> :installedCommitSha
      "effectiveBuildId" -> :effectiveBuildId
      "effectiveCommitSha" -> :effectiveCommitSha
      "appliedPatchCount" -> :appliedPatchCount
      "appliedPatches" -> :appliedPatches
      "staticFiles" -> :staticFiles
      "appliedStaticFiles" -> :appliedStaticFiles
      "replayError" -> :replayError
      "failedPatchId" -> :failedPatchId
      "chainAppliedPatchCount" -> :chainAppliedPatchCount
      "chainAppliedPatchIds" -> :chainAppliedPatchIds
      "chainError" -> :chainError
      _other -> key
    end
  end

  defp error_summary(reason) do
    %{
      reason: inspect(reason)
    }
  end

  defp timeout_ms(input, opts) do
    value = value(input, :timeoutMs) || Keyword.get(opts, :timeout_ms) || @default_timeout_ms
    max(int_value(value) || @default_timeout_ms, 1_000)
  end

  defp normalize_update_result(:ok), do: :ok
  defp normalize_update_result({:ok, _value}), do: :ok
  defp normalize_update_result({:error, reason}), do: {:error, reason}
  defp normalize_update_result(other), do: {:error, other}

  defp wait_until(timeout_ms, fun) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    wait_until(deadline, fun, nil)
  end

  defp wait_until(deadline, fun, last) do
    if fun.() do
      :ok
    else
      now = System.monotonic_time(:millisecond)

      if now >= deadline do
        {:error, {:timeout, last}}
      else
        Process.sleep(100)
        wait_until(deadline, fun, last)
      end
    end
  end

  defp safe_call(fun, fallback) do
    fun.()
  catch
    _kind, _reason -> fallback
  end

  defp journal_entries(journal) when is_map(journal) do
    case value(journal, :appliedPatches) do
      entries when is_list(entries) -> entries
      _other -> []
    end
  end

  defp installed_build_mismatch?(journal, opts) do
    installed_build = string_value(value(journal, :installedBuildId))
    physical_build = physical_build_id(opts)

    installed_build != "" and physical_build != "" and installed_build != physical_build
  end

  defp physical_build_id(opts) do
    opts
    |> Keyword.get_lazy(:version_info, &Version.info/0)
    |> value(:buildId)
    |> string_value()
  end

  defp physical_commit_sha do
    Version.info()
    |> value(:commitSha)
    |> string_value()
  rescue
    _error -> nil
  end

  defp stringify_map(map) when is_map(map) do
    Map.new(map, fn {key, value} -> {string_key(key), value} end)
  end

  defp stringify_map(_other), do: %{}

  defp string_key(key) when is_atom(key), do: Atom.to_string(key)
  defp string_key(key) when is_binary(key), do: key
  defp string_key(key), do: to_string(key)

  defp compact_string_map(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> value in [nil, "", [], %{}] end)
  end

  defp reject_empty_values(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> value in [nil, "", [], %{}] end)
  end

  defp value(nil, _key), do: nil

  defp value(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) ||
      Map.get(map, Atom.to_string(key)) ||
      Map.get(map, camelize_key(Atom.to_string(key)))
  end

  defp value(map, key) when is_map(map) and is_binary(key) do
    Map.get(map, key) || Map.get(map, String.to_atom(key))
  rescue
    ArgumentError -> Map.get(map, key)
  end

  defp value(_value, _key), do: nil

  defp camelize_key("manifest_path"), do: "manifestPath"
  defp camelize_key("artifact_dir"), do: "artifactDir"
  defp camelize_key("dry_run"), do: "dryRun"
  defp camelize_key("timeout_ms"), do: "timeoutMs"
  defp camelize_key(value), do: value

  defp string_value(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp string_value(nil), do: nil
  defp string_value(value) when is_atom(value), do: value |> Atom.to_string() |> string_value()
  defp string_value(value) when is_integer(value), do: Integer.to_string(value)
  defp string_value(_value), do: nil

  defp normalized_string(value) do
    case string_value(value) do
      nil -> nil
      value -> value |> String.downcase() |> String.trim()
    end
  end

  defp safe_path_segment(nil), do: nil

  defp safe_path_segment(value) do
    value
    |> String.replace(~r/[^A-Za-z0-9_.-]+/, "-")
    |> String.trim("-")
    |> case do
      "" -> nil
      segment -> segment
    end
  end

  defp int_value(value) when is_integer(value), do: value

  defp int_value(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp int_value(_value), do: nil

  defp truthy?(true), do: true

  defp truthy?(value) when is_binary(value) do
    String.downcase(String.trim(value)) in ["1", "true", "yes", "on"]
  end

  defp truthy?(_value), do: false

  defp sha256(bytes) do
    :sha256
    |> :crypto.hash(bytes)
    |> Base.encode16(case: :lower)
  end

  defp module_name(module) when is_atom(module) do
    module
    |> Atom.to_string()
    |> String.replace_prefix("Elixir.", "")
  end

  defp default_patch_id(modules) do
    modules
    |> Enum.map(&Map.get(&1, :sha256))
    |> Enum.join(":")
    |> sha256()
    |> String.slice(0, 16)
  end

  defp response_error(body) when is_binary(body), do: String.slice(body, 0, 500)
  defp response_error(body), do: inspect(body)

  defp now_iso8601, do: DateTime.utc_now() |> DateTime.to_iso8601()
end
