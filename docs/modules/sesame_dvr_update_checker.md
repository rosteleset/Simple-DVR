# `SesameDvr.UpdateChecker`

Проверяет доступные release/hot-patch updates.

- Исходник: `lib/sesame_dvr/update_checker.ex`
- Функций/клауза: 103

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Проверяет доступные release/hot-patch updates. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 11: `def status`

```elixir
def status(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 71: `defp index_url`

```elixir
defp index_url(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 78: `defp fetch_index`

```elixir
defp fetch_index(_url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 97: `defp normalize_index`

```elixir
defp normalize_index(%{} = index), do: {:ok, index}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 98: `defp normalize_index`

```elixir
defp normalize_index(_other), do: {:error, :invalid_index}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 100: `defp decode_index`

```elixir
defp decode_index(json) when is_binary(json) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `json` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `defp decode_index`

```elixir
defp decode_index(_other), do: {:error, :invalid_index}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 110: `defp select_artifact`

```elixir
defp select_artifact(index, host, allowed_update_channels) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `host` - host fingerprint input/output.
- `allowed_update_channels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 145: `defp select_hot_patch_chain`

```elixir
defp select_hot_patch_chain(index, host, version_info, allowed_update_channels) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `index` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `host` - host fingerprint input/output.
- `version_info` - build/version metadata.
- `allowed_update_channels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 159: `defp do_select_hot_patch_chain`

```elixir
defp do_select_hot_patch_chain(_patches, _host, "", _channels, _visited, acc), do: Enum.reverse(acc)
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `_patches` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_host` - host fingerprint input/output.
- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_channels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_visited` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 162: `defp do_select_hot_patch_chain`

```elixir
defp do_select_hot_patch_chain(patches, host, current_build_id, channels, visited, acc) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patches` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `host` - host fingerprint input/output.
- `current_build_id` - build/version metadata.
- `channels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `visited` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `acc` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 199: `defp hot_patch_preferred`

```elixir
defp hot_patch_preferred?(left, right, allowed_update_channels) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `?(left, right, allowed_update_channels) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 215: `defp hot_patch_sort_key`

```elixir
defp hot_patch_sort_key(patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 224: `defp hot_patch_matches_host`

```elixir
defp hot_patch_matches_host?(%{} = patch, host) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 232: `defp hot_patch_matches_host`

```elixir
defp hot_patch_matches_host?(_patch, _host), do: false
```

**Роль.** строит host fingerprint.

**Параметры.**

- `?(_patch, _host)` - host fingerprint input/output.

### line 234: `defp hot_patch_summary`

```elixir
defp hot_patch_summary(nil), do: nil
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 236: `defp hot_patch_summary`

```elixir
defp hot_patch_summary(%{} = patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 271: `defp hot_patch_manifest_url`

```elixir
defp hot_patch_manifest_url(%{} = patch) do
```

**Роль.** обслуживает hot patch manifest/apply/replay.

**Параметры.**

- `patch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 277: `defp artifact_matches_host`

```elixir
defp artifact_matches_host?(%{} = artifact, host) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 284: `defp artifact_matches_host`

```elixir
defp artifact_matches_host?(_artifact, _host), do: false
```

**Роль.** строит host fingerprint.

**Параметры.**

- `?(_artifact, _host)` - release artifact/hot patch manifest metadata.

### line 286: `defp artifact_update_channel_allowed`

```elixir
defp artifact_update_channel_allowed?(%{} = artifact, allowed_update_channels) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 290: `defp artifact_update_channel_allowed`

```elixir
defp artifact_update_channel_allowed?(_artifact, _allowed_update_channels), do: false
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `?(_artifact, _allowed_update_channels)` - release artifact/hot patch manifest metadata.

### line 292: `defp artifact_update_channel_rank`

```elixir
defp artifact_update_channel_rank(%{} = artifact, allowed_update_channels) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `artifact` - release artifact/hot patch manifest metadata.
- `allowed_update_channels` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 301: `defp artifact_update_channel`

```elixir
defp artifact_update_channel(%{} = artifact) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `artifact` - release artifact/hot patch manifest metadata.

### line 310: `defp version_equal`

```elixir
defp version_equal?(left, right), do: string_value(left) == string_value(right)
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(left, right)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 312: `defp current_summary`

```elixir
defp current_summary(version_info, license_status) when is_map(version_info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `license_status` - license payload, decoded claims или serialized license data.

### line 332: `defp current_summary`

```elixir
defp current_summary(_version_info, license_status), do: current_summary(%{}, license_status)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_version_info` - build/version metadata.
- `license_status` - license payload, decoded claims или serialized license data.

### line 334: `defp artifact_summary`

```elixir
defp artifact_summary(%{} = artifact, contract) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `artifact` - release artifact/hot patch manifest metadata.
- `contract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 355: `defp fetch_artifact_contract`

```elixir
defp fetch_artifact_contract(%{} = artifact, opts) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `artifact` - release artifact/hot patch manifest metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 379: `defp fetch_artifact_contract`

```elixir
defp fetch_artifact_contract(_artifact, _opts), do: nil
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_artifact` - release artifact/hot patch manifest metadata.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 381: `defp fetch_artifact_contract_url`

```elixir
defp fetch_artifact_contract_url(url, opts) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 392: `defp normalize_optional_contract`

```elixir
defp normalize_optional_contract(%{} = contract), do: contract
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `contract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 393: `defp normalize_optional_contract`

```elixir
defp normalize_optional_contract(_other), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 395: `defp decode_optional_contract`

```elixir
defp decode_optional_contract(json) when is_binary(json) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `json` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 402: `defp decode_optional_contract`

```elixir
defp decode_optional_contract(_other), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 404: `defp fetch_artifact_contract`

```elixir
defp fetch_artifact_contract?(opts) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `?(opts) do` - keyword/options map с license/update/hot patch flags.

### line 420: `defp index_provided`

```elixir
defp index_provided?(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(opts) do` - keyword/options map с license/update/hot patch flags.

### line 427: `defp current_anchor_summary`

```elixir
defp current_anchor_summary(version_info, license_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `license_status` - license payload, decoded claims или serialized license data.

### line 446: `defp artifact_anchor_summary`

```elixir
defp artifact_anchor_summary(artifact, contract) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `artifact` - release artifact/hot patch manifest metadata.
- `contract` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 466: `defp runtime_anchor`

```elixir
defp runtime_anchor(%{} = document) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 475: `defp runtime_anchor`

```elixir
defp runtime_anchor(_document), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 477: `defp update_available`

```elixir
defp update_available?(version_info, latest, license_status) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `?(version_info, latest, license_status) do` - license payload, decoded claims или serialized license data.

### line 482: `defp build_update_available`

```elixir
defp build_update_available?(version_info, latest) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 495: `defp available_reason`

```elixir
defp available_reason(version_info, latest, license_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `latest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `license_status` - license payload, decoded claims или serialized license data.

### line 503: `defp availability_status`

```elixir
defp availability_status(version_info, latest, license_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `latest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `license_status` - license payload, decoded claims или serialized license data.

### line 521: `defp anchor_repair_available`

```elixir
defp anchor_repair_available?(version_info, latest, license_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(version_info, latest, license_status) do` - license payload, decoded claims или serialized license data.

### line 527: `defp same_build`

```elixir
defp same_build?(version_info, latest) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 536: `defp build_id_update_available`

```elixir
defp build_id_update_available?(version_info, latest) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 545: `defp same_source_commit`

```elixir
defp same_source_commit?(version_info, latest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 555: `defp source_commit_known`

```elixir
defp source_commit_known?(version_info, latest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 561: `defp source_commits`

```elixir
defp source_commits(version_info, latest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `version_info` - build/version metadata.
- `latest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 576: `defp fallback_blank`

```elixir
defp fallback_blank(value, fallback) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `fallback` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 580: `defp commits_match`

```elixir
defp commits_match?(left, right) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(left, right) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 599: `defp target_anchor_required`

```elixir
defp target_anchor_required?(version_info, latest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(version_info, latest) do` - build/version metadata.

### line 604: `defp current_anchor_ready`

```elixir
defp current_anchor_ready?(license_status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(license_status) do` - license payload, decoded claims или serialized license data.

### line 613: `defp anchor_functions_ready`

```elixir
defp anchor_functions_ready?(%{} = anchor) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 633: `defp anchor_functions_ready`

```elixir
defp anchor_functions_ready?(_anchor), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_anchor)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 635: `defp anchor_required`

```elixir
defp anchor_required?(%{} = anchor) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 643: `defp anchor_required`

```elixir
defp anchor_required?(_anchor), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_anchor)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 645: `defp host_target`

```elixir
defp host_target(opts) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 662: `defp license_status`

```elixir
defp license_status(opts) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 677: `defp allowed_update_channels`

```elixir
defp allowed_update_channels(license_status) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `license_status` - license payload, decoded claims или serialized license data.

### line 694: `defp env_update_channels`

```elixir
defp env_update_channels do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- Нет явных параметров.

### line 701: `defp app_update_channels`

```elixir
defp app_update_channels do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- Нет явных параметров.

### line 709: `defp license_update_channels`

```elixir
defp license_update_channels(license_status) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `license_status` - license payload, decoded claims или serialized license data.

### line 721: `defp nested_update_channels`

```elixir
defp nested_update_channels(value, keys) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `keys` - token/signature/key для проверки license/update integrity.

### line 733: `defp normalize_update_channels`

```elixir
defp normalize_update_channels(values) when is_list(values), do: values
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 734: `defp normalize_update_channels`

```elixir
defp normalize_update_channels(value) when is_binary(value), do: split_update_channels(value)
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 735: `defp normalize_update_channels`

```elixir
defp normalize_update_channels(_value), do: nil
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 737: `defp split_update_channels`

```elixir
defp split_update_channels(value) when is_binary(value) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 744: `defp read_os_release`

```elixir
defp read_os_release do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- Нет явных параметров.

### line 751: `def parse_os_release`

```elixir
def parse_os_release(content) when is_binary(content) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `content` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 765: `defp unquote_os_release_value`

```elixir
defp unquote_os_release_value(value) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 772: `defp host_arch`

```elixir
defp host_arch do
```

**Роль.** строит host fingerprint.

**Параметры.**

- Нет явных параметров.

### line 781: `defp normalize_arch`

```elixir
defp normalize_arch(arch) when arch in ["x86_64", "amd64"], do: "amd64"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `arch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 782: `defp normalize_arch`

```elixir
defp normalize_arch(arch) when arch in ["aarch64", "arm64"], do: "arm64"
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `arch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 783: `defp normalize_arch`

```elixir
defp normalize_arch(arch), do: arch
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `arch` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 785: `defp http_get_json`

```elixir
defp http_get_json(url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 795: `defp decode_http_get_result`

```elixir
defp decode_http_get_result({:ok, %{} = decoded}), do: {:ok, decoded}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, %{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 796: `defp decode_http_get_result`

```elixir
defp decode_http_get_result({:ok, body}) when is_binary(body), do: decode_index(body)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, body}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 797: `defp decode_http_get_result`

```elixir
defp decode_http_get_result({:error, reason}), do: {:error, reason}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 798: `defp decode_http_get_result`

```elixir
defp decode_http_get_result(_other), do: {:error, :invalid_http_response}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_other` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 800: `defp httpc_get_json`

```elixir
defp httpc_get_json(url, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 826: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 834: `defp ssl_options`

```elixir
defp ssl_options("https://" <> _rest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"https://" <> _rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 849: `defp ssl_options`

```elixir
defp ssl_options(_url), do: []
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 851: `defp response_error`

```elixir
defp response_error(body) when is_binary(body) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 858: `defp error_summary`

```elixir
defp error_summary({:http_status, status, detail}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:http_status, status, detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 862: `defp error_summary`

```elixir
defp error_summary({:http_error, reason}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:http_error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 866: `defp error_summary`

```elixir
defp error_summary({:invalid_index_json, message}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:invalid_index_json, message}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 870: `defp error_summary`

```elixir
defp error_summary(reason) when is_atom(reason), do: %{code: Atom.to_string(reason)}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 871: `defp error_summary`

```elixir
defp error_summary(reason), do: %{code: "update_check_failed", reason: inspect(reason)}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 873: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) and is_atom(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 877: `defp map_value`

```elixir
defp map_value(map, key) when is_map(map) and is_binary(key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 883: `defp map_value`

```elixir
defp map_value(_map, _key), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 885: `defp compact_map`

```elixir
defp compact_map(map) when is_map(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 889: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 897: `defp string_value`

```elixir
defp string_value(value) when is_binary(value), do: String.trim(value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 898: `defp string_value`

```elixir
defp string_value(value) when is_integer(value), do: Integer.to_string(value)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 899: `defp string_value`

```elixir
defp string_value(_value), do: ""
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 901: `defp empty_to_nil`

```elixir
defp empty_to_nil(""), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 902: `defp empty_to_nil`

```elixir
defp empty_to_nil(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 904: `defp blank`

```elixir
defp blank?(value), do: string_value(value) == ""
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
