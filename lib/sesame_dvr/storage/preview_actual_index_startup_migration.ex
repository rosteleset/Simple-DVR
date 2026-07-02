defmodule SesameDvr.Storage.PreviewActualIndexStartupMigration do
  @moduledoc false

  use GenServer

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
  @legacy_pidx_version 1
  @legacy_pidx_kind_camera 2
  @legacy_pidx_header_size 4_096
  @legacy_pidx_data_offset @legacy_pidx_header_size * 2
  @legacy_pidx_header_magic "SESAME_PIDX_HDR1"
  @current_camera_pidx_magic "SESAME_PIDX_CM02"
  @legacy_pidx_record_magic "PIDXREC1"
  @legacy_pidx_record_header_size 28
  @backup_dir Path.join([".sesame-dvr", "pidx-legacy-migration-backups"])
  @status_timeout 100
  @default_migration_concurrency 12
  @enabled_env "SESAME_DVR_PIDX_STARTUP_MIGRATION"

  def child_spec(opts) do
    %{
      id: __MODULE__,
      start: {__MODULE__, :start_link, [opts]},
      type: :worker,
      restart: :permanent
    }
  end

  def start_link(opts) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def status(timeout \\ @status_timeout) do
    case Process.whereis(__MODULE__) do
      nil ->
        if enabled?() do
          %{status: :not_started, phase: :not_started}
        else
          %{status: :disabled, phase: :disabled}
        end

      _pid ->
        GenServer.call(__MODULE__, :status, timeout)
    end
  catch
    :exit, _reason -> %{status: :unknown, phase: :unavailable}
  end

  @impl true
  def init(opts) do
    unless enabled?(opts) do
      Logger.info(
        "PreviewActualIndex startup migration disabled env=#{@enabled_env} value=#{inspect(System.get_env(@enabled_env))}"
      )

      :ignore
    else
      init_enabled(opts)
    end
  end

  defp init_enabled(opts) do
    state = %{
      status: :scheduled,
      phase: :scheduled,
      opts: opts,
      worker_pid: nil,
      worker_ref: nil,
      started_at_ms: nil,
      finished_at_ms: nil,
      updated_at_ms: System.monotonic_time(:millisecond),
      candidates: 0,
      migrated: 0,
      hours: 0,
      errors: 0,
      current_volume: nil,
      current_camera: nil,
      current_path: nil,
      scanned_volumes: 0,
      scanned_legacy_paths: 0,
      report: nil,
      worker_error: nil
    }

    send(self(), :run)
    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, public_status(state), state}
  end

  @impl true
  def handle_info(:run, %{worker_pid: nil} = state) do
    owner = self()
    config = Keyword.get_lazy(state.opts, :config, &Store.get/0)
    opts = state.opts

    {pid, ref} =
      spawn_monitor(fn ->
        progress = fn event -> send(owner, {__MODULE__, :progress, event}) end
        result = run_once(config, Keyword.put(opts, :progress, progress))
        send(owner, {__MODULE__, :done, self(), result})
      end)

    Logger.info("PreviewActualIndex startup migration worker started pid=#{inspect(pid)}")

    {:noreply,
     %{
       state
       | status: :running,
         phase: :starting,
         worker_pid: pid,
         worker_ref: ref,
         started_at_ms: System.monotonic_time(:millisecond),
         updated_at_ms: System.monotonic_time(:millisecond)
     }}
  end

  def handle_info({__MODULE__, :progress, event}, state) do
    {:noreply, apply_progress(state, event)}
  end

  def handle_info({__MODULE__, :done, pid, {:ok, report}}, %{worker_pid: pid} = state) do
    log_success(report)
    PreviewActualIndex.startup_migration_completed()

    {:noreply,
     %{
       state
       | status: :ok,
         phase: :done,
         worker_pid: nil,
         worker_ref: nil,
         finished_at_ms: System.monotonic_time(:millisecond),
         updated_at_ms: System.monotonic_time(:millisecond),
         candidates: Map.get(report, :candidates, state.candidates),
         migrated: Map.get(report, :migrated, state.migrated),
         hours: Map.get(report, :hours, state.hours),
         errors: length(Map.get(report, :errors, [])),
         report: report
     }}
  end

  def handle_info({__MODULE__, :done, pid, {:error, report}}, %{worker_pid: pid} = state) do
    log_failure(report)

    {:noreply,
     %{
       state
       | status: :error,
         phase: :failed,
         worker_pid: nil,
         worker_ref: nil,
         finished_at_ms: System.monotonic_time(:millisecond),
         updated_at_ms: System.monotonic_time(:millisecond),
         candidates: Map.get(report, :candidates, state.candidates),
         migrated: Map.get(report, :migrated, state.migrated),
         hours: Map.get(report, :hours, state.hours),
         errors: length(Map.get(report, :errors, [])),
         report: report
     }}
  end

  def handle_info(
        {:DOWN, ref, :process, pid, reason},
        %{worker_ref: ref, worker_pid: pid} = state
      ) do
    if reason not in [:normal, :noproc] do
      Logger.error(
        "PreviewActualIndex startup migration worker crashed reason=#{inspect(reason)}"
      )
    end

    {:noreply,
     %{
       state
       | status: if(reason in [:normal, :noproc], do: state.status, else: :error),
         phase: if(reason in [:normal, :noproc], do: state.phase, else: :crashed),
         worker_pid: nil,
         worker_ref: nil,
         finished_at_ms: System.monotonic_time(:millisecond),
         updated_at_ms: System.monotonic_time(:millisecond),
         worker_error:
           if(reason in [:normal, :noproc], do: state.worker_error, else: inspect(reason))
     }}
  end

  def handle_info(_message, state), do: {:noreply, state}

  def run_once(%Config{} = config, opts \\ []) do
    unless enabled?(opts) do
      Logger.info("PreviewActualIndex startup migration disabled; skipping candidate scan")
      disabled_report()
    else
      do_run_once(config, opts)
    end
  end

  defp do_run_once(%Config{} = config, opts) do
    started_at_ms = System.monotonic_time(:millisecond)
    progress = Keyword.get(opts, :progress, &ignore_progress/1)

    emit_progress(progress, %{phase: :candidate_scan, event: :started})
    Logger.info("PreviewActualIndex startup migration candidate scan started")

    candidates = legacy_camera_index_candidates(config, progress)

    emit_progress(progress, %{
      phase: :candidate_scan,
      event: :completed,
      candidates: length(candidates),
      duration_ms: System.monotonic_time(:millisecond) - started_at_ms
    })

    if candidates != [] do
      Logger.info(
        "PreviewActualIndex startup migration found #{length(candidates)} legacy camera index(es)"
      )
    end

    {migrated, errors} =
      candidates
      |> migrate_candidates(opts)
      |> Enum.split_with(&match?({:ok, _}, &1))

    report = %{
      candidates: length(candidates),
      migrated: length(migrated),
      partial: migrated_partial_count(migrated),
      hours: migrated_hour_count(migrated),
      read_failures: migrated_read_failure_count(migrated),
      read_failure_paths: migrated_read_failure_paths(migrated),
      candidate_quarantine: migrated_quarantine_report(migrated),
      errors: Enum.map(errors, fn {:error, error} -> error end),
      duration_ms: System.monotonic_time(:millisecond) - started_at_ms
    }

    if report.errors == [] do
      finalize_successful_migration(report, opts)
    else
      {:error, report}
    end
  end

  defp disabled_report do
    {:ok,
     %{
       status: "disabled",
       candidates: 0,
       migrated: 0,
       partial: 0,
       hours: 0,
       read_failures: 0,
       read_failure_paths: [],
       candidate_quarantine: finalize_quarantine_report(empty_quarantine_report()),
       errors: [],
       duration_ms: 0
     }}
  end

  defp finalize_successful_migration(report, opts) do
    progress = Keyword.get(opts, :progress, &ignore_progress/1)

    emit_progress(progress, %{phase: :flush, event: :started})
    Logger.info("PreviewActualIndex startup migration flush started")

    with :ok <- PreviewActualIndex.flush(timeout: flush_timeout(opts), startup_migration: true) do
      emit_progress(progress, %{phase: :flush, event: :completed})

      quarantine =
        Map.get(
          report,
          :candidate_quarantine,
          finalize_quarantine_report(empty_quarantine_report())
        )

      if quarantine.errors != [] do
        Logger.warning(
          "PreviewActualIndex startup migration candidate quarantine had " <>
            "#{length(quarantine.errors)} error(s)"
        )
      end

      emit_progress(progress, %{
        phase: :quarantine,
        event: :completed,
        quarantined: quarantine.files,
        errors: length(quarantine.errors)
      })

      {:ok, Map.put(report, :quarantine, quarantine)}
    else
      error ->
        emit_progress(progress, %{phase: :flush, event: :failed, error: inspect(error)})
        {:error, %{report | errors: [%{reason: inspect(error), step: "flush"}]}}
    end
  end

  defp migrate_candidates(candidates, opts) do
    max_concurrency = migration_concurrency(opts)

    Logger.info(
      "PreviewActualIndex startup migration candidate migrate started " <>
        "candidates=#{length(candidates)} concurrency=#{max_concurrency}"
    )

    candidates
    |> Task.async_stream(&migrate_candidate(&1, opts),
      max_concurrency: max_concurrency,
      ordered: false,
      timeout: :infinity
    )
    |> Enum.map(fn
      {:ok, result} ->
        result

      {:exit, reason} ->
        {:error, %{reason: inspect(reason)}}
    end)
  end

  defp migration_concurrency(opts) do
    value =
      case normalize_positive_int(Keyword.get(opts, :migration_concurrency)) do
        nil ->
          normalize_positive_int(System.get_env("SESAME_DVR_PIDX_STARTUP_MIGRATION_CONCURRENCY")) ||
            @default_migration_concurrency

        value ->
          value
      end

    max(value, 1)
  end

  defp legacy_camera_index_candidates(%Config{} = config, progress) do
    config
    |> ArchiveStorage.volumes()
    |> Enum.filter(&volume_enabled?/1)
    |> Enum.flat_map(&legacy_camera_index_candidates_for_volume(&1, progress))
    |> Enum.sort_by(fn candidate ->
      {candidate.volume.id, candidate.camera, candidate.path}
    end)
  end

  defp legacy_camera_index_candidates_for_volume(%Volume{} = volume, progress) do
    segments_root = ArchiveStorage.segments_root(volume)
    started_at_ms = System.monotonic_time(:millisecond)

    emit_progress(progress, %{
      phase: :candidate_scan,
      event: :volume_started,
      volume_id: volume.id,
      root: volume.root,
      segments_root: segments_root
    })

    Logger.info(
      "PreviewActualIndex startup migration candidate scan volume started " <>
        "volume_id=#{volume.id} segments_root=#{segments_root}"
    )

    paths =
      @legacy_camera_index_patterns
      |> Enum.flat_map(fn basename ->
        pattern = Path.join([segments_root, "*", basename])

        matches =
          pattern
          |> Path.wildcard(match_dot: true)
          |> Enum.filter(&legacy_camera_index_file?/1)

        emit_progress(progress, %{
          phase: :candidate_scan,
          event: :pattern_completed,
          volume_id: volume.id,
          pattern: pattern,
          legacy_paths: length(matches)
        })

        matches
      end)
      |> Enum.uniq()
      |> Enum.sort()

    candidates =
      paths
      |> Enum.flat_map(&candidate_from_path(volume, segments_root, &1, progress))
      |> group_camera_candidates()

    Logger.info(
      "PreviewActualIndex startup migration candidate scan volume completed " <>
        "volume_id=#{volume.id} legacy_paths=#{length(paths)} candidates=#{length(candidates)} " <>
        "duration_ms=#{System.monotonic_time(:millisecond) - started_at_ms}"
    )

    emit_progress(progress, %{
      phase: :candidate_scan,
      event: :volume_completed,
      volume_id: volume.id,
      legacy_paths: length(paths),
      candidates: length(candidates),
      duration_ms: System.monotonic_time(:millisecond) - started_at_ms
    })

    candidates
  end

  defp group_camera_candidates(candidates) do
    candidates
    |> Enum.group_by(fn candidate ->
      {candidate.volume.id, candidate.volume.root, candidate.camera}
    end)
    |> Enum.map(fn {_key, grouped} ->
      grouped = Enum.sort_by(grouped, &{&1.writer_id, &1.path})
      first = hd(grouped)
      writer_ids = grouped |> Enum.map(& &1.writer_id) |> Enum.uniq()
      paths = grouped |> Enum.map(& &1.path) |> Enum.uniq() |> Enum.sort()

      residual_paths =
        grouped
        |> Enum.flat_map(&Map.get(&1, :residual_paths, []))
        |> Enum.uniq()
        |> Enum.sort()

      %{
        volume: first.volume,
        camera: first.camera,
        writer_id: Enum.join(writer_ids, ","),
        writer_ids: writer_ids,
        path: first.path,
        paths: paths,
        legacy_indexes: grouped,
        residual_paths: residual_paths
      }
    end)
  end

  defp candidate_from_path(%Volume{} = volume, segments_root, path, progress) do
    with true <- File.regular?(path),
         true <- legacy_camera_index_file?(path),
         {:ok, writer_id} <- writer_id_from_legacy_camera_index_path(path),
         {:ok, camera} <- camera_from_legacy_camera_index_path(segments_root, path) do
      candidate = %{volume: volume, camera: camera, writer_id: writer_id, path: path}

      emit_progress(progress, %{
        phase: :candidate_scan,
        event: :candidate_started,
        volume_id: volume.id,
        camera: camera,
        path: path
      })

      Logger.info(
        "PreviewActualIndex startup migration candidate started " <>
          "volume_id=#{volume.id} camera=#{camera} path=#{path}"
      )

      [
        Map.put(
          candidate,
          :residual_paths,
          residual_legacy_index_paths_from_camera_index(candidate, progress)
        )
      ]
    else
      _other -> []
    end
  end

  defp legacy_camera_index_file?(path) when is_binary(path) do
    cond do
      String.ends_with?(path, ".term") ->
        true

      String.ends_with?(path, ".pidx") ->
        case File.open(path, [:read, :binary]) do
          {:ok, file} ->
            try do
              case IO.binread(file, 16) do
                @current_camera_pidx_magic -> false
                _other -> true
              end
            after
              File.close(file)
            end

          {:error, _reason} ->
            false
        end

      true ->
        false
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
         residual_paths: paths
       }) do
    paths
    |> Enum.filter(&legacy_quarantine_candidate?/1)
    |> Enum.map(&{volume, &1})
  end

  defp residual_legacy_index_paths(%{volume: %Volume{} = volume} = candidate) do
    candidate
    |> residual_legacy_index_paths_from_camera_index()
    |> Enum.filter(&legacy_quarantine_candidate?/1)
    |> Enum.map(&{volume, &1})
  end

  defp legacy_quarantine_candidate?(path) when is_binary(path) do
    cond do
      String.ends_with?(path, ".term") ->
        true

      String.contains?(Path.basename(path), ".pidx.legacy-v1-") ->
        true

      String.contains?(Path.basename(path), ".preview_camera_index") ->
        legacy_camera_index_file?(path)

      true ->
        true
    end
  end

  defp residual_legacy_index_paths_from_camera_index(candidate, progress \\ &ignore_progress/1)

  defp residual_legacy_index_paths_from_camera_index(
         %{
           volume: %Volume{} = volume,
           camera: camera,
           writer_id: writer_id,
           path: path
         },
         progress
       ) do
    camera_root = Path.join(ArchiveStorage.segments_root(volume), camera)
    camera_paths = legacy_camera_index_paths(camera_root, writer_id)

    hour_paths =
      case load_legacy_camera_hours(path, writer_id) do
        {:ok, hours} ->
          emit_progress(progress, %{
            phase: :candidate_scan,
            event: :legacy_camera_hours_loaded,
            volume_id: volume.id,
            camera: camera,
            path: path,
            hours: map_size(hours)
          })

          Logger.info(
            "PreviewActualIndex startup migration legacy camera hours loaded " <>
              "volume_id=#{volume.id} camera=#{camera} hours=#{map_size(hours)} path=#{path}"
          )

          hours
          |> Map.values()
          |> Enum.flat_map(&legacy_hour_index_paths_from_summary(volume, camera, writer_id, &1))

        :error ->
          emit_progress(progress, %{
            phase: :candidate_scan,
            event: :legacy_camera_hours_failed,
            volume_id: volume.id,
            camera: camera,
            path: path
          })

          Logger.warning(
            "PreviewActualIndex startup migration failed to load legacy camera hours " <>
              "volume_id=#{volume.id} camera=#{camera} path=#{path}"
          )

          []
      end

    (camera_paths ++ hour_paths)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp legacy_camera_index_paths(camera_root, writer_id) do
    writer_id
    |> legacy_camera_index_filenames()
    |> Enum.map(&Path.join(camera_root, &1))
  end

  defp legacy_hour_index_paths_from_summary(%Volume{} = volume, camera, writer_id, summary) do
    preview_dir = absolute_preview_dir(volume, camera, summary)

    writer_id
    |> legacy_hour_index_filenames_for_summary(summary)
    |> Enum.map(&Path.join(preview_dir, &1))
  end

  defp absolute_preview_dir(%Volume{} = volume, _camera, %{preview_dir: preview_dir})
       when is_binary(preview_dir) and preview_dir != "" do
    if Path.type(preview_dir) == :absolute do
      preview_dir
    else
      Path.join(volume.root, preview_dir)
    end
  end

  defp absolute_preview_dir(%Volume{} = volume, camera, %{hour_key: hour_key}) do
    Path.join([ArchiveStorage.segments_root(volume), camera | String.split(hour_key, "/")]) <>
      "/.previews"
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

  defp legacy_hour_index_filenames_for_summary(writer_id, summary) do
    index_file =
      case Map.get(summary, :index_file) do
        value when is_binary(value) and value != "" ->
          value

        _other ->
          legacy_index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
      end

    [
      index_file,
      pidx_pair_for_term(index_file),
      legacy_index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id),
      legacy_index_filename(".preview_index.term", ".preview_index.", ".term", writer_id)
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp pidx_pair_for_term(filename) when is_binary(filename) do
    if String.ends_with?(filename, ".term") do
      String.trim_trailing(filename, ".term") <> ".pidx"
    else
      nil
    end
  end

  defp legacy_index_filename(default, _prefix, _suffix, ""), do: default

  defp legacy_index_filename(_default, prefix, suffix, writer_id),
    do: prefix <> writer_id <> suffix

  defp load_legacy_camera_hours(path, writer_id) do
    with {:ok, body} <- File.read(path) do
      case load_legacy_camera_pidx_hours(body, writer_id) do
        {:ok, _hours} = ok -> ok
        :error -> load_legacy_camera_term_hours(body, writer_id)
      end
    else
      _error -> :error
    end
  end

  defp load_legacy_camera_term_hours(body, writer_id) do
    term = :erlang.binary_to_term(body)
    hours_term = legacy_map_get(term, :hours) || term
    legacy_camera_hours_from_term(hours_term, writer_id)
  rescue
    _error -> :error
  end

  defp load_legacy_camera_pidx_hours(body, writer_id) do
    with {:ok, committed_offset} <- legacy_pidx_committed_offset(body, @legacy_pidx_kind_camera),
         {:ok, records} <-
           legacy_pidx_record_terms(body, committed_offset, @legacy_pidx_kind_camera) do
      hours =
        Enum.reduce(records, %{}, fn record, acc ->
          apply_legacy_camera_record(acc, record, writer_id)
        end)

      {:ok, hours}
    else
      _error -> :error
    end
  end

  defp legacy_pidx_committed_offset(body, kind)
       when byte_size(body) >= @legacy_pidx_data_offset do
    first = decode_legacy_pidx_header(binary_part(body, 0, @legacy_pidx_header_size), kind)

    second =
      decode_legacy_pidx_header(
        binary_part(body, @legacy_pidx_header_size, @legacy_pidx_header_size),
        kind
      )

    case {first, second} do
      {{:ok, committed_offset}, _alternate} -> {:ok, committed_offset}
      {:error, {:ok, committed_offset}} -> {:ok, committed_offset}
      {:error, :error} -> :error
    end
  end

  defp legacy_pidx_committed_offset(_body, _kind), do: :error

  defp decode_legacy_pidx_header(header, expected_kind) do
    with true <- byte_size(header) >= @legacy_pidx_header_size,
         <<magic::binary-size(16), version::unsigned-big-integer-size(16), kind, slot,
           _generation::unsigned-big-integer-size(64), _reserved::binary-size(16),
           committed_offset::unsigned-big-integer-size(64), crc::unsigned-big-integer-size(32),
           _rest::binary>> <- header,
         true <- magic == @legacy_pidx_header_magic,
         true <- version == @legacy_pidx_version,
         true <- kind == expected_kind,
         true <- slot <= 1,
         true <- committed_offset >= @legacy_pidx_data_offset,
         true <- :erlang.crc32(binary_part(header, 0, 52)) == crc do
      {:ok, committed_offset}
    else
      _error -> :error
    end
  end

  defp legacy_pidx_record_terms(body, committed_offset, kind) do
    limit = min(committed_offset, byte_size(body))
    do_legacy_pidx_record_terms(body, @legacy_pidx_data_offset, limit, kind, [])
  end

  defp do_legacy_pidx_record_terms(body, offset, limit, kind, acc)
       when offset + @legacy_pidx_record_header_size <= limit do
    case binary_part(body, offset, @legacy_pidx_record_header_size) do
      <<@legacy_pidx_record_magic, @legacy_pidx_version::unsigned-big-integer-size(16), ^kind,
        _reserved::binary-size(9), payload_len::unsigned-big-integer-size(32),
        payload_crc::unsigned-big-integer-size(32)>> ->
        payload_offset = offset + @legacy_pidx_record_header_size
        next_offset = payload_offset + payload_len

        cond do
          next_offset > limit ->
            {:ok, Enum.reverse(acc)}

          true ->
            payload = binary_part(body, payload_offset, payload_len)

            if :erlang.crc32(payload) == payload_crc do
              do_legacy_pidx_record_terms(
                body,
                next_offset,
                limit,
                kind,
                [:erlang.binary_to_term(payload) | acc]
              )
            else
              {:ok, Enum.reverse(acc)}
            end
        end

      _other ->
        {:ok, Enum.reverse(acc)}
    end
  rescue
    _error -> :error
  end

  defp do_legacy_pidx_record_terms(_body, _offset, _limit, _kind, acc),
    do: {:ok, Enum.reverse(acc)}

  defp legacy_camera_hours_from_term(%{} = hours_term, writer_id) do
    hours =
      Enum.reduce(hours_term, %{}, fn {hour_key, value}, acc ->
        with hour_key when is_binary(hour_key) <- legacy_string_value(hour_key),
             {:ok, summary} <- legacy_hour_summary_from_value(value, writer_id) do
          Map.put(acc, hour_key, summary)
        else
          _error -> acc
        end
      end)

    {:ok, hours}
  end

  defp legacy_camera_hours_from_term(_term, _writer_id), do: :error

  defp apply_legacy_camera_record(hours, record, writer_id) when is_map(record) do
    case legacy_map_get(record, :type) do
      :snapshot ->
        case legacy_map_get(record, :index) |> legacy_map_get(:hours) do
          %{} = hours_term ->
            case legacy_camera_hours_from_term(hours_term, writer_id) do
              {:ok, loaded} -> loaded
              :error -> hours
            end

          _other ->
            hours
        end

      kind when kind in [:upsert_hour, :upsert_preview] ->
        hour_key = legacy_string(record, :hour_key)

        summary =
          if kind == :upsert_hour do
            record
            |> legacy_map_get(:summary)
            |> legacy_hour_summary_from_value(writer_id)
          else
            :error
          end

        case {hour_key, summary} do
          {hour_key, {:ok, summary}} when is_binary(hour_key) ->
            Map.put(hours, hour_key, summary)

          _other ->
            hours
        end

      :delete_hours ->
        record
        |> legacy_map_get(:hour_keys)
        |> List.wrap()
        |> Enum.reduce(hours, fn hour_key, acc ->
          case legacy_string_value(hour_key) do
            hour_key when is_binary(hour_key) -> Map.delete(acc, hour_key)
            _other -> acc
          end
        end)

      _other ->
        hours
    end
  end

  defp apply_legacy_camera_record(hours, _record, _writer_id), do: hours

  defp legacy_hour_summary_from_value([summary | _rest], writer_id),
    do: legacy_hour_summary_from_value(summary, writer_id)

  defp legacy_hour_summary_from_value(%{} = term, writer_id) do
    with hour_key when is_binary(hour_key) <- legacy_string(term, :hour_key) do
      {:ok,
       %{
         hour_key: hour_key,
         preview_dir: legacy_string(term, :preview_dir) || "",
         index_file:
           legacy_string(term, :index_file) ||
             legacy_index_filename(".preview_index.pidx", ".preview_index.", ".pidx", writer_id)
       }}
    else
      _error -> :error
    end
  end

  defp legacy_hour_summary_from_value(_term, _writer_id), do: :error

  defp legacy_map_get(nil, _key), do: nil

  defp legacy_map_get(%{} = map, key) when is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key)))
  end

  defp legacy_map_get(_term, _key), do: nil

  defp legacy_string(%{} = map, key) when is_atom(key),
    do: legacy_string_value(legacy_map_get(map, key))

  defp legacy_string(_term, _key), do: nil

  defp legacy_string_value(value) when is_binary(value), do: value
  defp legacy_string_value(value) when is_atom(value), do: Atom.to_string(value)
  defp legacy_string_value(_value), do: nil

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
    progress = Keyword.get(opts, :progress, &ignore_progress/1)

    emit_progress(progress, %{
      phase: :migrate,
      event: :candidate_started,
      volume_id: volume.id,
      camera: camera,
      path: candidate.path
    })

    Logger.info(
      "PreviewActualIndex startup migration migrate candidate started " <>
        "volume_id=#{volume.id} camera=#{camera} path=#{candidate.path}"
    )

    writer_ids = candidate_writer_ids(candidate)

    case migrate_candidate_writer_ids(volume, camera, writer_ids, opts) do
      {:ok, native_results} ->
        hours = Enum.reduce(native_results, 0, &(&2 + native_get(&1, :hours, 0)))
        migrated_days = Enum.reduce(native_results, 0, &(&2 + native_get(&1, :migratedDays, 0)))
        legacy_paths = Enum.flat_map(native_results, &native_get(&1, :legacyPaths, []))
        read_failures = Enum.reduce(native_results, 0, &(&2 + native_get(&1, :readFailures, 0)))
        read_failure_paths = Enum.flat_map(native_results, &native_get(&1, :readFailurePaths, []))
        partial? = Enum.any?(native_results, &native_status?(&1, "partial"))

        quarantine =
          candidate_for_quarantine(candidate, legacy_paths, partial?)
          |> quarantine_candidate_residual_indexes(opts)

        if quarantine.errors != [] do
          Logger.warning(
            "PreviewActualIndex startup migration candidate residual quarantine failed " <>
              "volume_id=#{volume.id} camera=#{camera} errors=#{length(quarantine.errors)}"
          )

          throw({:candidate_quarantine_failed, quarantine.errors})
        end

        if partial? do
          Logger.warning(
            "PreviewActualIndex startup migration migrate candidate partially completed " <>
              "volume_id=#{volume.id} camera=#{camera} writers=#{length(writer_ids)} " <>
              "hours=#{hours} days=#{migrated_days} read_failures=#{read_failures} " <>
              "first_read_failure=#{inspect(List.first(read_failure_paths))}"
          )
        end

        emit_progress(progress, %{
          phase: :migrate,
          event: :candidate_completed,
          volume_id: volume.id,
          camera: camera,
          hours: hours,
          migrated_days: migrated_days,
          read_failures: read_failures,
          quarantined: quarantine.files
        })

        Logger.info(
          "PreviewActualIndex startup migration migrate candidate completed " <>
            "volume_id=#{volume.id} camera=#{camera} writers=#{length(writer_ids)} " <>
            "hours=#{hours} days=#{migrated_days} read_failures=#{read_failures} " <>
            "status=#{if(partial?, do: "partial", else: "ok")} quarantined=#{quarantine.files}"
        )

        {:ok,
         %{
           status: if(partial?, do: "partial", else: "ok"),
           volume_id: volume.id,
           root: volume.root,
           camera: camera,
           writer_id: writer_id,
           writer_ids: writer_ids,
           path: candidate.path,
           paths: Map.get(candidate, :paths, [candidate.path]),
           hours: hours,
           days: migrated_days,
           read_failures: read_failures,
           read_failure_paths: read_failure_paths,
           quarantined: quarantine.files,
           quarantine: quarantine
         }}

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

  defp quarantine_candidate_residual_indexes(candidate, opts) do
    candidate
    |> List.wrap()
    |> quarantine_residual_legacy_indexes(opts)
  end

  defp migrate_candidate_writer_ids(volume, camera, writer_ids, opts) do
    writer_ids
    |> Enum.reduce_while({:ok, []}, fn writer_id, {:ok, results} ->
      preview_opts =
        opts
        |> Keyword.take([:pidx_actual_ttl_ms, :pidx_disk_mirror_ttl_ms])
        |> Keyword.put(:writer_id, writer_id)

      case PreviewActualIndex.migrate_legacy_camera(volume, camera, preview_opts) do
        {:ok, result} -> {:cont, {:ok, [result | results]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, results} -> {:ok, Enum.reverse(results)}
      {:error, reason} -> {:error, reason}
    end
  end

  defp candidate_writer_ids(%{writer_ids: writer_ids})
       when is_list(writer_ids) and writer_ids != [] do
    writer_ids
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp candidate_writer_ids(%{writer_id: writer_id}), do: [writer_id]

  defp candidate_with_native_legacy_paths(candidate, paths) do
    case paths do
      paths when is_list(paths) and paths != [] ->
        residual_paths =
          (Map.get(candidate, :residual_paths, []) ++ paths)
          |> Enum.uniq()
          |> Enum.sort()

        Map.put(candidate, :residual_paths, residual_paths)

      _other ->
        candidate
    end
  end

  defp candidate_for_quarantine(candidate, legacy_paths, true = _partial?) do
    Map.put(candidate, :residual_paths, Enum.uniq(legacy_paths || []))
  end

  defp candidate_for_quarantine(candidate, legacy_paths, false = _partial?) do
    candidate_with_native_legacy_paths(candidate, legacy_paths)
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

  defp migrated_partial_count(migrated) do
    Enum.count(migrated, fn {:ok, result} -> Map.get(result, :status) == "partial" end)
  end

  defp migrated_read_failure_count(migrated) do
    Enum.reduce(migrated, 0, fn {:ok, result}, acc ->
      acc + Map.get(result, :read_failures, 0)
    end)
  end

  defp migrated_read_failure_paths(migrated) do
    migrated
    |> Enum.flat_map(fn {:ok, result} -> Map.get(result, :read_failure_paths, []) end)
    |> Enum.take(500)
  end

  defp migrated_quarantine_report(migrated) do
    migrated
    |> Enum.map(fn {:ok, result} -> Map.get(result, :quarantine, empty_quarantine_report()) end)
    |> Enum.reduce(empty_quarantine_report(), &merge_quarantine_report(&2, &1))
    |> finalize_quarantine_report()
  end

  defp merge_quarantine_report(left, right) do
    %{
      bytes: Map.get(left, :bytes, 0) + Map.get(right, :bytes, 0),
      errors: Map.get(left, :errors, []) ++ Map.get(right, :errors, []),
      files: Map.get(left, :files, 0) + Map.get(right, :files, 0),
      roots: merge_quarantine_roots(Map.get(left, :roots, []), Map.get(right, :roots, []))
    }
  end

  defp merge_quarantine_roots(%MapSet{} = left, %MapSet{} = right), do: MapSet.union(left, right)
  defp merge_quarantine_roots(%MapSet{} = left, right), do: MapSet.union(left, MapSet.new(right))
  defp merge_quarantine_roots(left, %MapSet{} = right), do: MapSet.union(MapSet.new(left), right)
  defp merge_quarantine_roots(left, right), do: MapSet.union(MapSet.new(left), MapSet.new(right))

  defp volume_enabled?(%Volume{} = volume), do: Map.get(volume, :enabled, true) != false

  defp native_get(map, key, default)

  defp native_get(%{} = map, key, default) when is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key), default))
  end

  defp native_get(_map, _key, default), do: default

  defp native_status?(%{} = map, expected), do: native_get(map, :status, nil) == expected
  defp native_status?(_map, _expected), do: false

  defp normalize_positive_int(value) when is_integer(value) and value > 0, do: value

  defp normalize_positive_int(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed > 0 -> parsed
      _other -> nil
    end
  end

  defp normalize_positive_int(_value), do: nil

  defp flush_timeout(opts), do: Keyword.get(opts, :flush_timeout, 30_000)

  defp enabled?(opts \\ []) do
    case Keyword.fetch(opts, :enabled) do
      {:ok, value} ->
        truthy?(value)

      :error ->
        System.get_env(@enabled_env)
        |> truthy_env?()
    end
  end

  defp truthy_env?(nil), do: true
  defp truthy_env?(""), do: true
  defp truthy_env?(value), do: truthy?(value)

  defp truthy?(value) when value in [false, 0, "0"], do: false

  defp truthy?(value) when is_binary(value) do
    normalized =
      value
      |> String.trim()
      |> String.downcase()

    case normalized do
      value when value in ["0", "false", "no", "off", "disabled"] -> false
      _other -> true
    end
  end

  defp truthy?(_value), do: true

  defp public_status(state) do
    now_ms = System.monotonic_time(:millisecond)

    state
    |> Map.take([
      :status,
      :phase,
      :candidates,
      :migrated,
      :hours,
      :errors,
      :current_volume,
      :current_camera,
      :current_path,
      :scanned_volumes,
      :scanned_legacy_paths,
      :worker_error
    ])
    |> Map.put(:running, is_pid(state.worker_pid))
    |> Map.put(:elapsedMs, elapsed_ms(state.started_at_ms, state.finished_at_ms || now_ms))
    |> Map.put(:idleMs, elapsed_ms(state.updated_at_ms, now_ms))
  end

  defp apply_progress(state, %{phase: phase} = event) do
    now_ms = System.monotonic_time(:millisecond)

    state
    |> Map.put(:phase, phase)
    |> Map.put(:updated_at_ms, now_ms)
    |> maybe_put_progress_count(event, :candidates)
    |> maybe_put_progress_count(event, :migrated)
    |> maybe_put_progress_count(event, :hours)
    |> maybe_put_progress_count(event, :errors)
    |> put_current_progress(event)
    |> apply_progress_event(event)
  end

  defp apply_progress(state, _event),
    do: %{state | updated_at_ms: System.monotonic_time(:millisecond)}

  defp apply_progress_event(state, %{event: :volume_completed, legacy_paths: legacy_paths}) do
    state
    |> Map.update!(:scanned_volumes, &(&1 + 1))
    |> Map.update!(:scanned_legacy_paths, &(&1 + legacy_paths))
  end

  defp apply_progress_event(state, %{event: :candidate_completed}) do
    Map.update!(state, :migrated, &(&1 + 1))
  end

  defp apply_progress_event(state, _event), do: state

  defp maybe_put_progress_count(state, event, key) do
    case Map.fetch(event, key) do
      {:ok, value} when is_integer(value) -> Map.put(state, key, value)
      _other -> state
    end
  end

  defp put_current_progress(state, event) do
    state
    |> maybe_put(:current_volume, Map.get(event, :volume_id))
    |> maybe_put(:current_camera, Map.get(event, :camera))
    |> maybe_put(:current_path, Map.get(event, :path))
  end

  defp maybe_put(map, _key, nil), do: map
  defp maybe_put(map, key, value), do: Map.put(map, key, value)

  defp elapsed_ms(nil, _finished_ms), do: 0
  defp elapsed_ms(started_ms, finished_ms), do: max(finished_ms - started_ms, 0)

  defp emit_progress(progress, event) when is_function(progress, 1), do: progress.(event)
  defp emit_progress(_progress, _event), do: :ok

  defp ignore_progress(_event), do: :ok

  defp timestamp do
    DateTime.utc_now()
    |> Calendar.strftime("%Y%m%dT%H%M%SZ")
  end

  defp log_success(%{candidates: 0}), do: :ok

  defp log_success(report) do
    quarantine = Map.get(report, :quarantine, empty_quarantine_report())

    Logger.info(
      "PreviewActualIndex startup migration completed candidates=#{report.candidates} " <>
        "migrated=#{report.migrated} partial=#{Map.get(report, :partial, 0)} " <>
        "hours=#{report.hours} read_failures=#{Map.get(report, :read_failures, 0)} " <>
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
