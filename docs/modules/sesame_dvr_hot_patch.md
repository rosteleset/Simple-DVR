# `SesameDvr.HotPatch`

BEAM hot patch manifest/apply/replay journal.

- Исходник: `lib/sesame_dvr/hot_patch.ex`
- Функций/клауза: 240

## Актуальность

- Описание соответствует source commit `1f863f87` (`2026-06-17 21:40:42 +0400`) - Stop writing live ONVIF jsonl logs.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

BEAM hot patch manifest/apply/replay journal. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 67: `def status`

```elixir
def status do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 71: `def reset_for_test`

```elixir
def reset_for_test do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 78: `def static_asset_path`

```elixir
def static_asset_path(priv_root, filename) when is_binary(priv_root) and is_binary(filename) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `priv_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `filename` - путь к artifact, manifest, journal или executable файлу.

### line 95: `def plan`

```elixir
def plan(input, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 126: `def start`

```elixir
def start(input \\ %{}, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 142: `def run`

```elixir
def run(input, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 151: `defp run_one`

```elixir
defp run_one(input, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 165: `defp run_available_chain`

```elixir
defp run_available_chain(input, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 183: `defp available_patch_chain`

```elixir
defp available_patch_chain(opts) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 201: `defp apply_available_chain`

```elixir
defp apply_available_chain(input, opts, _update_status, chain) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `_update_status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `chain` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 259: `defp hot_patch_chain_limit`

```elixir
defp hot_patch_chain_limit(input, opts) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 264: `defp execute_patch`

```elixir
defp execute_patch(patch, opts, started_mono) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `started_mono` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 298: `defp execute_loaded_patch`

```elixir
defp execute_loaded_patch(patch, opts, started_mono, quiesce_state, applied_static) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `started_mono` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `quiesce_state` - состояние GenServer/license/update/hotpatch процесса.
- `applied_static` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 339: `def prepare`

```elixir
def prepare(%{quiesce: quiesce} = patch, opts \\ []) when is_list(quiesce) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 347: `defp do_prepare`

```elixir
defp do_prepare(patch, quiesce, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `quiesce` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 371: `def load`

```elixir
def load(%{modules: modules} = patch, _opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 392: `def resume`

```elixir
def resume(states, _opts \\ []) when is_list(states) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `states` - состояние GenServer/license/update/hotpatch процесса.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 400: `def rollback`

```elixir
def rollback(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 426: `def compatible_artifact`

```elixir
def compatible_artifact?(%{} = artifact, version_info \\ Version.info()) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 440: `def effective_version_info`

```elixir
def effective_version_info(version_info \\ Version.info()) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version_info` - build/version metadata.

### line 467: `def replay_journal`

```elixir
def replay_journal(opts \\ []) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 480: `defp replay_journal`

```elixir
defp replay_journal(journal, opts) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 506: `defp replay_entries`

```elixir
defp replay_entries(journal, entries, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 563: `defp replay_initial_version_info`

```elixir
defp replay_initial_version_info(journal, opts) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 571: `defp replay_failed_status`

```elixir
defp replay_failed_status(journal, entry, current_version, count, reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `current_version` - build/version metadata.
- `count` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 587: `defp maybe_load`

```elixir
defp maybe_load(%{dryRun: true}, _opts), do: {:ok, []}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 588: `defp maybe_load`

```elixir
defp maybe_load(patch, opts), do: load(patch, opts)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 590: `defp maybe_apply_static`

```elixir
defp maybe_apply_static(%{dryRun: true}, _opts), do: {:ok, []}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 592: `defp maybe_apply_static`

```elixir
defp maybe_apply_static(%{staticFiles: static_files} = patch, opts)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 613: `defp maybe_apply_static`

```elixir
defp maybe_apply_static(_patch, _opts), do: {:ok, []}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 615: `defp apply_static_file`

```elixir
defp apply_static_file(%{} = static_plan, _backup_root, _opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `static_plan` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_backup_root` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 632: `defp replace_static_file`

```elixir
defp replace_static_file(source, target) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 645: `defp rollback_static_files`

```elixir
defp rollback_static_files(applied) when is_list(applied) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `applied` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 653: `defp rollback_static_file`

```elixir
defp rollback_static_file(%{overlayOnly: true}), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 655: `defp rollback_static_file`

```elixir
defp rollback_static_file(%{existed: true, backupPath: backup, targetPath: target})
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 662: `defp rollback_static_file`

```elixir
defp rollback_static_file(%{existed: false, targetPath: target}) when is_binary(target) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 667: `defp rollback_static_file`

```elixir
defp rollback_static_file(_applied), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_applied` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 669: `defp finish_patch`

```elixir
defp finish_patch(patch, loaded, started_mono) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `loaded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `started_mono` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 692: `defp fail_and_resume`

```elixir
defp fail_and_resume({:quiesce_failed, _subsystem, _reason, states} = reason, _patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:quiesce_failed, _subsystem, _reason, states}` - состояние GenServer/license/update/hotpatch процесса.
- `_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 697: `defp fail_and_resume`

```elixir
defp fail_and_resume(reason, _patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 701: `defp load_manifest`

```elixir
defp load_manifest(%{} = input, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 724: `defp load_manifest`

```elixir
defp load_manifest(path, opts) when is_binary(path), do: read_manifest_path(path, opts)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 725: `defp load_manifest`

```elixir
defp load_manifest(_input, _opts), do: {:error, :invalid_hot_patch_manifest}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 727: `defp available_source`

```elixir
defp available_source?(input) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(input) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 736: `defp load_available_manifest`

```elixir
defp load_available_manifest(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 769: `defp read_manifest_path`

```elixir
defp read_manifest_path(path, _opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 777: `defp decode_manifest`

```elixir
defp decode_manifest(body, source) when is_binary(body) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp artifact_dir`

```elixir
defp artifact_dir(_input, _opts, %{artifactDir: dir}) when is_binary(dir), do: {:ok, dir}
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.
- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 787: `defp artifact_dir`

```elixir
defp artifact_dir(input, opts, source) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 796: `defp source_manifest_path`

```elixir
defp source_manifest_path(%{manifestPath: path}, _artifact_dir) when is_binary(path), do: path
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.

### line 798: `defp source_manifest_path`

```elixir
defp source_manifest_path(%{artifactDir: dir}, _artifact_dir) when is_binary(dir), do: Path.join(dir, "manifest.json")
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.

### line 801: `defp source_manifest_path`

```elixir
defp source_manifest_path(source, _artifact_dir) when is_binary(source) and source != "inline", do: source
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.

### line 804: `defp source_manifest_path`

```elixir
defp source_manifest_path(_source, artifact_dir) when is_binary(artifact_dir), do: Path.join(artifact_dir, "manifest.json")
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `artifact_dir` - release artifact/hot patch manifest metadata.

### line 807: `defp source_manifest_path`

```elixir
defp source_manifest_path(_source, _artifact_dir), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.

### line 809: `defp source_label`

```elixir
defp source_label(%{label: label}), do: label
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 810: `defp source_label`

```elixir
defp source_label(source) when is_binary(source), do: source
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 811: `defp source_label`

```elixir
defp source_label(_source), do: "unknown"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 813: `defp stage_available_files`

```elixir
defp stage_available_files(manifest, patch, manifest_url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `manifest` - release artifact/hot patch manifest metadata.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `manifest_url` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 833: `defp write_staged_manifest`

```elixir
defp write_staged_manifest(artifact_dir, manifest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `artifact_dir` - release artifact/hot patch manifest metadata.
- `manifest` - release artifact/hot patch manifest metadata.

### line 843: `defp fetch_staged_beams`

```elixir
defp fetch_staged_beams(files, artifact_dir, manifest_url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `files` - путь к artifact, manifest, journal или executable файлу.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `manifest_url` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 857: `defp fetch_staged_static_files`

```elixir
defp fetch_staged_static_files(files, artifact_dir, manifest_url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `files` - путь к artifact, manifest, journal или executable файлу.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `manifest_url` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 871: `defp staged_beam_relative_path`

```elixir
defp staged_beam_relative_path(entry) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 885: `defp staged_static_relative_path`

```elixir
defp staged_static_relative_path(entry) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 899: `defp unsafe_relative_path`

```elixir
defp unsafe_relative_path?(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(path) do` - путь к artifact, manifest, journal или executable файлу.

### line 905: `defp relative_url`

```elixir
defp relative_url(base_url, rel_path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `rel_path` - путь к artifact, manifest, journal или executable файлу.

### line 911: `defp write_staged_file`

```elixir
defp write_staged_file(artifact_dir, rel_path, bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `artifact_dir` - release artifact/hot patch manifest metadata.
- `rel_path` - путь к artifact, manifest, journal или executable файлу.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 922: `defp hot_patch_staging_dir`

```elixir
defp hot_patch_staging_dir(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 932: `defp hot_patch_root_dir`

```elixir
defp hot_patch_root_dir do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 937: `defp static_backup_root`

```elixir
defp static_backup_root(patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 941: `defp verify_download`

```elixir
defp verify_download(label, bytes, expected_bytes, expected_sha256) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_sha256` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 948: `defp verify_download_size`

```elixir
defp verify_download_size(_label, _bytes, nil), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 950: `defp verify_download_size`

```elixir
defp verify_download_size(label, bytes, expected_bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 963: `defp verify_download_sha256`

```elixir
defp verify_download_sha256(_label, _bytes, nil), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 965: `defp verify_download_sha256`

```elixir
defp verify_download_sha256(label, bytes, expected_sha256) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `label` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected_sha256` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 981: `defp verify_available_manifest_signature`

```elixir
defp verify_available_manifest_signature(patch, manifest_body, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `manifest_body` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1020: `defp verify_detached_signature`

```elixir
defp verify_detached_signature(body, signature, public_key_pem) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `signature` - token/signature/key для проверки license/update integrity.
- `public_key_pem` - token/signature/key для проверки license/update integrity.

### line 1046: `defp openssl_verify_signature`

```elixir
defp openssl_verify_signature(body_path, sig_path, key_path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body_path` - путь к artifact, manifest, journal или executable файлу.
- `sig_path` - путь к artifact, manifest, journal или executable файлу.
- `key_path` - token/signature/key для проверки license/update integrity.

### line 1077: `defp openssl_public_key_ed25519`

```elixir
defp openssl_public_key_ed25519?(openssl, key_path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(openssl, key_path) do` - token/signature/key для проверки license/update integrity.

### line 1086: `defp http_get_binary`

```elixir
defp http_get_binary(url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1100: `defp httpc_get_binary`

```elixir
defp httpc_get_binary(url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1126: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 1134: `defp ssl_options`

```elixir
defp ssl_options("https://" <> _rest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"https://" <> _rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1146: `defp ssl_options`

```elixir
defp ssl_options(_url), do: []
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1148: `defp validate_build`

```elixir
defp validate_build(manifest, opts) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `manifest` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1196: `defp validate_beam_files`

```elixir
defp validate_beam_files(manifest, artifact_dir, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `manifest` - release artifact/hot patch manifest metadata.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1221: `defp validate_beam_file`

```elixir
defp validate_beam_file(%{} = entry, artifact_dir, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1243: `defp validate_beam_file`

```elixir
defp validate_beam_file(_entry, _artifact_dir, _opts), do: {:error, :invalid_beam_file}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1245: `defp validate_static_files`

```elixir
defp validate_static_files(manifest, artifact_dir, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `manifest` - release artifact/hot patch manifest metadata.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1270: `defp validate_static_file`

```elixir
defp validate_static_file(%{} = entry, artifact_dir, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `artifact_dir` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1290: `defp validate_static_file`

```elixir
defp validate_static_file(_entry, _artifact_dir, _opts), do: {:error, :invalid_static_file}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_artifact_dir` - release artifact/hot patch manifest metadata.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1292: `defp validate_patch_not_empty`

```elixir
defp validate_patch_not_empty([], []), do: {:error, :missing_hot_patch_files}
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1293: `defp validate_patch_not_empty`

```elixir
defp validate_patch_not_empty(_modules, _static_files), do: :ok
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `_modules` - BEAM module или compiled module bytes для hot patch.
- `_static_files` - путь к artifact, manifest, journal или executable файлу.

### line 1295: `defp static_release_path`

```elixir
defp static_release_path(entry) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1314: `defp static_release_path_allowed`

```elixir
defp static_release_path_allowed?(path) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(path) do` - путь к artifact, manifest, journal или executable файлу.

### line 1324: `defp static_patch_path`

```elixir
defp static_patch_path(entry, artifact_dir) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `artifact_dir` - release artifact/hot patch manifest metadata.

### line 1350: `defp static_target_path`

```elixir
defp static_target_path(release_path, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `release_path` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1361: `defp validate_static_bytes`

```elixir
defp validate_static_bytes(entry, path, actual_size) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к artifact, manifest, journal или executable файлу.
- `actual_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1371: `defp validate_static_sha256`

```elixir
defp validate_static_sha256(entry, path, bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к artifact, manifest, journal или executable файлу.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1386: `defp validate_bytes`

```elixir
defp validate_bytes(entry, actual_size) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `actual_size` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1396: `defp validate_sha256`

```elixir
defp validate_sha256(entry, bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1411: `defp validate_beam_exports`

```elixir
defp validate_beam_exports(module, path, _opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.
- `path` - путь к artifact, manifest, journal или executable файлу.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1434: `defp beam_path`

```elixir
defp beam_path(entry, artifact_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `artifact_dir` - release artifact/hot patch manifest metadata.

### line 1455: `defp under_dir`

```elixir
defp under_dir?(path, dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(path, dir) do` - путь к artifact, manifest, journal или executable файлу.

### line 1461: `defp module_atom`

```elixir
defp module_atom(value) when is_atom(value), do: {:ok, value}
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1463: `defp module_atom`

```elixir
defp module_atom(value) when is_binary(value) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1476: `defp module_atom`

```elixir
defp module_atom(value), do: {:error, {:invalid_module, value}}
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1478: `defp validate_module_allowed`

```elixir
defp validate_module_allowed(module) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.

### line 1491: `defp denied_prefix`

```elixir
defp denied_prefix?(module) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(module) do` - BEAM module или compiled module bytes для hot patch.

### line 1496: `defp allowed_modules`

```elixir
defp allowed_modules do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- Нет явных параметров.

### line 1501: `defp maybe_put_effective_commit`

```elixir
defp maybe_put_effective_commit(version_info, commit_sha)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `commit_sha` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1508: `defp maybe_put_effective_commit`

```elixir
defp maybe_put_effective_commit(version_info, _commit_sha), do: version_info
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `_commit_sha` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1510: `defp manifest_quiesce`

```elixir
defp manifest_quiesce(manifest, modules) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `manifest` - release artifact/hot patch manifest metadata.
- `modules` - BEAM module или compiled module bytes для hot patch.

### line 1528: `defp quiesce_for_module`

```elixir
defp quiesce_for_module(SesameDvr.Retention.Scheduler), do: [:retention_scheduler]
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `SesameDvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1529: `defp quiesce_for_module`

```elixir
defp quiesce_for_module(SesameDvr.Retention.Cleaner), do: [:retention_scheduler]
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `SesameDvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1531: `defp quiesce_for_module`

```elixir
defp quiesce_for_module(SesameDvr.Storage.CameraIndexMaterializer), do: [:camera_index_materializer]
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `SesameDvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1534: `defp quiesce_for_module`

```elixir
defp quiesce_for_module(SesameDvr.Storage.VolumeIndexMaterializer), do: [:volume_index_materializer]
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `SesameDvr` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1537: `defp quiesce_for_module`

```elixir
defp quiesce_for_module(_module), do: []
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `_module` - BEAM module или compiled module bytes для hot patch.

### line 1539: `defp normalize_quiesce`

```elixir
defp normalize_quiesce(value) when is_atom(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1543: `defp normalize_quiesce`

```elixir
defp normalize_quiesce(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1559: `defp normalize_quiesce`

```elixir
defp normalize_quiesce(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1561: `defp quiesce_subsystem`

```elixir
defp quiesce_subsystem(:retention_scheduler, timeout_ms) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:retention_scheduler` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout_ms` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 1589: `defp quiesce_subsystem`

```elixir
defp quiesce_subsystem(:camera_index_materializer, timeout_ms) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:camera_index_materializer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout_ms` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 1615: `defp quiesce_subsystem`

```elixir
defp quiesce_subsystem(:volume_index_materializer, timeout_ms) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:volume_index_materializer` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `timeout_ms` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 1636: `defp quiesce_subsystem`

```elixir
defp quiesce_subsystem(subsystem, _timeout_ms), do: {:error, {:unknown_quiesce_subsystem, subsystem}}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `subsystem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_timeout_ms` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 1639: `defp resume_subsystem`

```elixir
defp resume_subsystem(%{name: :retention_scheduler, previousEnabled: enabled})
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1645: `defp resume_subsystem`

```elixir
defp resume_subsystem(%{name: :camera_index_materializer, previousEnabled: enabled})
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1651: `defp resume_subsystem`

```elixir
defp resume_subsystem(%{name: :volume_index_materializer, previousEnabled: enabled})
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1657: `defp resume_subsystem`

```elixir
defp resume_subsystem(_state), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_state` - состояние GenServer/license/update/hotpatch процесса.

### line 1659: `defp load_module`

```elixir
defp load_module(%{module: module, beamPath: path} = module_plan) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `module_plan` - BEAM module или compiled module bytes для hot patch.

### line 1681: `defp ensure_deleted_code_not_busy`

```elixir
defp ensure_deleted_code_not_busy(module, old_path, old_bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.
- `old_path` - путь к artifact, manifest, journal или executable файлу.
- `old_bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1692: `defp current_beam`

```elixir
defp current_beam(module) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.

### line 1706: `defp code_delete`

```elixir
defp code_delete(module) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.

### line 1713: `defp rollback_loaded`

```elixir
defp rollback_loaded(loaded) when is_list(loaded) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `loaded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1725: `defp smoke`

```elixir
defp smoke(%{dryRun: true}, _opts), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1727: `defp smoke`

```elixir
defp smoke(%{modules: modules}, _opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1739: `defp smoke_module`

```elixir
defp smoke_module(module) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.

### line 1767: `defp maybe_persist_journal`

```elixir
defp maybe_persist_journal(%{dryRun: true} = patch, _opts), do: {:ok, patch}
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 1769: `defp maybe_persist_journal`

```elixir
defp maybe_persist_journal(patch, opts) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 1780: `defp ensure_durable_patch_artifact`

```elixir
defp ensure_durable_patch_artifact(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1799: `defp durable_manifest`

```elixir
defp durable_manifest(patch, durable_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `durable_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1824: `defp durable_beam_files`

```elixir
defp durable_beam_files(modules, durable_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `modules` - BEAM module или compiled module bytes для hot patch.
- `durable_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1854: `defp durable_beam_relative_path`

```elixir
defp durable_beam_relative_path(module_plan) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module_plan` - BEAM module или compiled module bytes для hot patch.

### line 1864: `defp default_beam_relative_path`

```elixir
defp default_beam_relative_path(module_plan) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `module_plan` - BEAM module или compiled module bytes для hot patch.

### line 1868: `defp durable_static_files`

```elixir
defp durable_static_files(static_files, durable_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `static_files` - путь к artifact, manifest, journal или executable файлу.
- `durable_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1898: `defp durable_static_relative_path`

```elixir
defp durable_static_relative_path(static_plan) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `static_plan` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1908: `defp default_static_relative_path`

```elixir
defp default_static_relative_path(static_plan) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `static_plan` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1912: `defp copy_if_needed`

```elixir
defp copy_if_needed(source, target) when is_binary(source) and is_binary(target) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1920: `defp copy_if_needed`

```elixir
defp copy_if_needed(_source, _target), do: {:error, :missing_hot_patch_source}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_source` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1922: `defp append_journal_patch`

```elixir
defp append_journal_patch(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1931: `defp journal_for_append`

```elixir
defp journal_for_append(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1961: `defp validate_journal_append`

```elixir
defp validate_journal_append(journal, patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1977: `defp append_journal_entry`

```elixir
defp append_journal_entry(journal, patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1988: `defp journal_entry`

```elixir
defp journal_entry(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2025: `defp put_rollback`

```elixir
defp put_rollback(%{dryRun: true}, _loaded, _quiesce, _static), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_loaded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_quiesce` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_static` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2027: `defp put_rollback`

```elixir
defp put_rollback(patch, loaded, quiesce, static) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `loaded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `quiesce` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `static` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2038: `defp put_status`

```elixir
defp put_status(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2045: `defp write_status_file`

```elixir
defp write_status_file(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2057: `defp persisted_status`

```elixir
defp persisted_status do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 2068: `defp persisted_status_matches_physical_build`

```elixir
defp persisted_status_matches_physical_build?(%{status: "applied"} = status) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(%{status: "applied"}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2080: `defp persisted_status_matches_physical_build`

```elixir
defp persisted_status_matches_physical_build?(_status), do: true
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(_status)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2082: `defp persisted_status_base_build_id`

```elixir
defp persisted_status_base_build_id(status) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2089: `defp journal_status`

```elixir
defp journal_status do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 2097: `defp journal_status`

```elixir
defp journal_status(%{} = journal) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2129: `defp applied_static_overlay_path`

```elixir
defp applied_static_overlay_path(release_path) when is_binary(release_path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `release_path` - release artifact/hot patch manifest metadata.

### line 2133: `defp applied_static_overlay_path`

```elixir
defp applied_static_overlay_path(match?) when is_function(match?, 1) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `match?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2144: `defp applied_static_overlay_path_by_suffix`

```elixir
defp applied_static_overlay_path_by_suffix(suffix) when is_binary(suffix) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `suffix` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2148: `defp journal_static_overlay_path`

```elixir
defp journal_static_overlay_path(entry, match?) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `match?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2171: `defp journal_patch_summary`

```elixir
defp journal_patch_summary(entry) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2183: `defp read_journal`

```elixir
defp read_journal do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 2193: `defp read_journal_file`

```elixir
defp read_journal_file do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 2216: `defp write_journal`

```elixir
defp write_journal(journal) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2227: `defp journal_path`

```elixir
defp journal_path do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- Нет явных параметров.

### line 2232: `defp status_path`

```elixir
defp status_path do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 2237: `defp state_dir`

```elixir
defp state_dir do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 2243: `defp release_root`

```elixir
defp release_root(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 2253: `defp release_root_from_priv`

```elixir
defp release_root_from_priv do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- Нет явных параметров.

### line 2267: `defp default_status`

```elixir
defp default_status do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 2278: `defp running_status`

```elixir
defp running_status(stage, nil) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2288: `defp running_status`

```elixir
defp running_status(stage, patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `stage` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2299: `defp failed_status`

```elixir
defp failed_status(base, reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2310: `defp rollback_status`

```elixir
defp rollback_status(patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2333: `defp pop_journal_patch`

```elixir
defp pop_journal_patch(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2354: `defp journal_entry_matches_patch`

```elixir
defp journal_entry_matches_patch?(nil, _patch), do: false
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `?(nil, _patch)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2356: `defp journal_entry_matches_patch`

```elixir
defp journal_entry_matches_patch?(entry, patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `?(entry, patch) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2361: `defp rebuild_journal_after_pop`

```elixir
defp rebuild_journal_after_pop(journal, [] = entries) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2369: `defp rebuild_journal_after_pop`

```elixir
defp rebuild_journal_after_pop(journal, entries) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2379: `defp base_status`

```elixir
defp base_status(patch) when is_map(patch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2401: `defp hot_patch_status_summary`

```elixir
defp hot_patch_status_summary(patch) when is_map(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2413: `defp atomize_known_status`

```elixir
defp atomize_known_status(map) when is_map(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2419: `defp status_key`

```elixir
defp status_key(key) when is_atom(key), do: key
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 2421: `defp status_key`

```elixir
defp status_key(key) when is_binary(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 2450: `defp error_summary`

```elixir
defp error_summary(reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2456: `defp timeout_ms`

```elixir
defp timeout_ms(input, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `input` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 2461: `defp normalize_update_result`

```elixir
defp normalize_update_result(:ok), do: :ok
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `:ok` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2462: `defp normalize_update_result`

```elixir
defp normalize_update_result({:ok, _value}), do: :ok
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `{:ok, _value}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2463: `defp normalize_update_result`

```elixir
defp normalize_update_result({:error, reason}), do: {:error, reason}
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2464: `defp normalize_update_result`

```elixir
defp normalize_update_result(other), do: {:error, other}
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2466: `defp wait_until`

```elixir
defp wait_until(timeout_ms, fun) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `timeout_ms` - таймаут ожидания ответа или launcher процесса в миллисекундах.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2471: `defp wait_until`

```elixir
defp wait_until(deadline, fun, last) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `deadline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2486: `defp safe_call`

```elixir
defp safe_call(fun, fallback) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `fun` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2492: `defp journal_entries`

```elixir
defp journal_entries(journal) when is_map(journal) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `journal` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2499: `defp installed_build_mismatch`

```elixir
defp installed_build_mismatch?(journal, opts) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(journal, opts) do` - keyword/options map с license/update/hot patch flags.

### line 2506: `defp physical_build_id`

```elixir
defp physical_build_id(opts) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 2513: `defp physical_commit_sha`

```elixir
defp physical_commit_sha do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 2521: `defp stringify_map`

```elixir
defp stringify_map(map) when is_map(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2525: `defp stringify_map`

```elixir
defp stringify_map(_other), do: %{}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2527: `defp string_key`

```elixir
defp string_key(key) when is_atom(key), do: Atom.to_string(key)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 2528: `defp string_key`

```elixir
defp string_key(key) when is_binary(key), do: key
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 2529: `defp string_key`

```elixir
defp string_key(key), do: to_string(key)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `key` - token/signature/key для проверки license/update integrity.

### line 2531: `defp compact_string_map`

```elixir
defp compact_string_map(map) when is_map(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2535: `defp reject_empty_values`

```elixir
defp reject_empty_values(map) when is_map(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2539: `defp value`

```elixir
defp value(nil, _key), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 2541: `defp value`

```elixir
defp value(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 2547: `defp value`

```elixir
defp value(map, key) when is_map(map) and is_binary(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 2553: `defp value`

```elixir
defp value(_value, _key), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 2555: `defp camelize_key`

```elixir
defp camelize_key("manifest_path"), do: "manifestPath"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"manifest_path"` - release artifact/hot patch manifest metadata.

### line 2556: `defp camelize_key`

```elixir
defp camelize_key("artifact_dir"), do: "artifactDir"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"artifact_dir"` - release artifact/hot patch manifest metadata.

### line 2557: `defp camelize_key`

```elixir
defp camelize_key("dry_run"), do: "dryRun"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"dry_run"` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2558: `defp camelize_key`

```elixir
defp camelize_key("timeout_ms"), do: "timeoutMs"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"timeout_ms"` - таймаут ожидания ответа или launcher процесса в миллисекундах.

### line 2559: `defp camelize_key`

```elixir
defp camelize_key(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2561: `defp string_value`

```elixir
defp string_value(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2568: `defp string_value`

```elixir
defp string_value(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2569: `defp string_value`

```elixir
defp string_value(value) when is_atom(value), do: value |> Atom.to_string() |> string_value()
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2570: `defp string_value`

```elixir
defp string_value(value) when is_integer(value), do: Integer.to_string(value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2571: `defp string_value`

```elixir
defp string_value(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2573: `defp normalized_string`

```elixir
defp normalized_string(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2580: `defp safe_path_segment`

```elixir
defp safe_path_segment(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2582: `defp safe_path_segment`

```elixir
defp safe_path_segment(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2592: `defp int_value`

```elixir
defp int_value(value) when is_integer(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2594: `defp int_value`

```elixir
defp int_value(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2601: `defp int_value`

```elixir
defp int_value(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2603: `defp truthy`

```elixir
defp truthy?(true), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(true)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2605: `defp truthy`

```elixir
defp truthy?(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2609: `defp truthy`

```elixir
defp truthy?(_value), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2611: `defp sha256`

```elixir
defp sha256(bytes) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `bytes` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2617: `defp module_name`

```elixir
defp module_name(module) when is_atom(module) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `module` - BEAM module или compiled module bytes для hot patch.

### line 2623: `defp default_patch_id`

```elixir
defp default_patch_id(modules) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `modules` - BEAM module или compiled module bytes для hot patch.

### line 2631: `defp response_error`

```elixir
defp response_error(body) when is_binary(body), do: String.slice(body, 0, 500)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2632: `defp response_error`

```elixir
defp response_error(body), do: inspect(body)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 2634: `defp now_iso8601`

```elixir
defp now_iso8601, do: DateTime.utc_now() |> DateTime.to_iso8601()
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.
