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

  @default_timeout_ms 30_000
  @default_http_timeout_ms 15_000
  @default_state_dir "/var/lib/sesame-dvr"
  @artifact_type "beam_hot_patch"

  @default_allowed_modules [
    SesameDvr.Retention.Scheduler,
    SesameDvr.Retention.Cleaner,
    SesameDvr.Failover.BackupCleanup,
    SesameDvr.Storage.CameraIndexMaterializer,
    SesameDvr.Storage.VolumeIndexMaterializer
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
    :persistent_term.get(@status_key, persisted_status() || default_status())
  end

  def reset_for_test do
    :persistent_term.erase(@status_key)
    :persistent_term.erase(@rollback_key)
    :ok
  end

  def plan(input, opts \\ []) do
    with {:ok, manifest, source} <- load_manifest(input, opts),
         {:ok, artifact_dir} <- artifact_dir(input, opts, source),
         {:ok, build} <- validate_build(manifest, opts),
         {:ok, modules} <- validate_beam_files(manifest, artifact_dir, opts) do
      quiesce = manifest_quiesce(manifest, modules)

      {:ok,
       %{
         artifactType: @artifact_type,
         patchId: string_value(value(manifest, :patchId)) || default_patch_id(modules),
         fromBuildId: string_value(value(manifest, :fromBuildId)),
         toBuildId: string_value(value(manifest, :toBuildId)),
         commitSha: string_value(value(manifest, :commitSha)),
         source: source_label(source),
         currentBuildId: build.current_build_id,
         modules: modules,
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

  defp execute_patch(patch, opts, started_mono) do
    case prepare(patch, opts) do
      {:ok, quiesce_state} ->
        patch =
          Map.put(patch, :quiescedSubsystems, Enum.map(quiesce_state, &Map.get(&1, :name)))

        put_status(running_status("loading", patch))

        case maybe_load(patch, opts) do
          {:ok, loaded} ->
            patch = Map.put(patch, :loadedModules, Enum.map(loaded, &Map.get(&1, :moduleName)))
            put_status(running_status("smoke", patch))

            case smoke(patch, opts) do
              :ok ->
                _ = put_rollback(patch, loaded, quiesce_state)
                put_status(running_status("resuming", patch))
                :ok = resume(quiesce_state, opts)
                finish_patch(patch, loaded, started_mono)

              {:error, reason} ->
                rollback_loaded(loaded)
                _ = resume(quiesce_state, opts)

                {:error, reason,
                 put_status(failed_status(running_status("smoke_failed", patch), reason))}
            end

          {:error, reason} ->
            _ = resume(quiesce_state, opts)

            {:error, reason,
             put_status(failed_status(running_status("load_failed", patch), reason))}
        end

      {:error, reason} ->
        {:error, reason,
         put_status(failed_status(running_status("quiesce_failed", patch), reason))}
    end
  end

  def prepare(%{quiesce: quiesce} = patch, opts \\ []) when is_list(quiesce) do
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
      %{loaded: loaded, patch: patch} ->
        put_status(running_status("rollback_quiescing", patch))

        with {:ok, quiesce_state} <-
               prepare(%{patch | quiesce: Map.get(patch, :quiesce, [])}, opts),
             _ <- put_status(running_status("rollback_loading", patch)),
             :ok <- rollback_loaded(Enum.reverse(loaded)),
             :ok <- resume(quiesce_state, opts) do
          status =
            patch
            |> base_status()
            |> Map.merge(%{
              status: "rolled_back",
              running: false,
              stage: "rolled_back",
              rollbackAvailable: false,
              finishedAt: now_iso8601()
            })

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
      %{status: "applied", toBuildId: to_build_id} = patch
      when is_binary(to_build_id) and to_build_id != "" ->
        commit_sha = string_value(Map.get(patch, :commitSha))

        version_info
        |> Map.put_new(:physicalBuildId, value(version_info, :buildId))
        |> Map.put_new(:physicalCommitSha, value(version_info, :commitSha))
        |> Map.put(:buildId, to_build_id)
        |> maybe_put_effective_commit(commit_sha)
        |> Map.put(:hotPatch, base_status(patch))

      _other ->
        version_info
    end
  end

  defp maybe_load(%{dryRun: true}, _opts), do: {:ok, []}
  defp maybe_load(patch, opts), do: load(patch, opts)

  defp finish_patch(patch, loaded, started_mono) do
    duration_ms = System.monotonic_time(:millisecond) - started_mono

    status =
      patch
      |> base_status()
      |> Map.merge(%{
        status: "applied",
        running: false,
        stage: "applied",
        dryRun: Map.get(patch, :dryRun, false),
        loadedModules: Enum.map(loaded, &Map.get(&1, :moduleName)),
        rollbackAvailable: loaded != [],
        durationMs: duration_ms,
        finishedAt: now_iso8601()
      })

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
         {:ok, artifact_dir} <- stage_available_beams(manifest, patch, url, opts) do
      {:ok, manifest, %{label: "available", artifactDir: artifact_dir, manifestUrl: url}}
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

  defp source_label(%{label: label}), do: label
  defp source_label(source) when is_binary(source), do: source
  defp source_label(_source), do: "unknown"

  defp stage_available_beams(manifest, patch, manifest_url, opts) do
    files = value(manifest, :beamFiles) || value(manifest, :beams) || []

    if is_list(files) and files != [] do
      artifact_dir = hot_patch_staging_dir(patch)

      with :ok <- File.mkdir_p(artifact_dir),
           :ok <- write_staged_manifest(artifact_dir, manifest),
           :ok <- fetch_staged_beams(files, artifact_dir, manifest_url, opts) do
        {:ok, artifact_dir}
      end
    else
      {:error, :missing_beam_files}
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
    root =
      Application.get_env(:sesame_dvr, :hot_patch_staging_dir) ||
        Path.join([state_dir(), "update", "hot-patches"])

    patch_id =
      patch
      |> value(:patchId)
      |> string_value()
      |> safe_path_segment()

    Path.join(root, "#{patch_id || "patch"}-#{System.unique_integer([:positive])}")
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
      version_info = Keyword.get_lazy(opts, :version_info, &Version.info/0)
      version_info = effective_version_info(version_info)
      current_build_id = string_value(value(version_info || %{}, :buildId))
      from_build_id = string_value(value(manifest, :fromBuildId))

      cond do
        is_binary(from_build_id) and is_binary(current_build_id) and
            from_build_id != current_build_id ->
          {:error, {:build_mismatch, from_build_id, current_build_id}}

        true ->
          {:ok, %{current_build_id: current_build_id}}
      end
    else
      {:error, _reason} = error -> error
      _other -> {:error, :invalid_artifact_type}
    end
  end

  defp validate_beam_files(manifest, artifact_dir, opts) do
    files = value(manifest, :beamFiles) || value(manifest, :beams) || []

    cond do
      not is_list(files) or files == [] ->
        {:error, :missing_beam_files}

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
         sha256: sha256(bytes),
         bytes: byte_size(bytes),
         quiesce: quiesce_for_module(module)
       }}
    end
  end

  defp validate_beam_file(_entry, _artifact_dir, _opts), do: {:error, :invalid_beam_file}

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

  defp put_rollback(%{dryRun: true}, _loaded, _quiesce), do: :ok

  defp put_rollback(patch, loaded, quiesce) do
    :persistent_term.put(@rollback_key, %{patch: patch, loaded: loaded, quiesce: quiesce})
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
         {:ok, %{} = decoded} <- Jason.decode(body) do
      atomize_known_status(decoded)
    else
      _other -> nil
    end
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

  defp base_status(patch) when is_map(patch) do
    %{
      artifactType: @artifact_type,
      patchId: Map.get(patch, :patchId),
      fromBuildId: Map.get(patch, :fromBuildId),
      toBuildId: Map.get(patch, :toBuildId),
      commitSha: Map.get(patch, :commitSha),
      currentBuildId: Map.get(patch, :currentBuildId),
      modules:
        patch |> Map.get(:modules, []) |> Enum.map(&Map.take(&1, [:moduleName, :bytes, :sha256])),
      quiesce: Map.get(patch, :quiesce, []),
      dryRun: Map.get(patch, :dryRun, false),
      startedAt: Map.get(patch, :startedAt)
    }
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
