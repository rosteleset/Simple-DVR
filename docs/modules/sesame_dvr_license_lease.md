# `SesameDvr.LicenseLease`

Lease/check-in состояние license.

- Исходник: `lib/sesame_dvr/license_lease.ex`
- Функций/клауза: 65

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Lease/check-in состояние license. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 12: `def schema`

```elixir
def schema, do: @schema
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 14: `def required`

```elixir
def required? do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 21: `def lease_path`

```elixir
def lease_path do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- Нет явных параметров.

### line 27: `def grace_period_seconds`

```elixir
def grace_period_seconds do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 44: `def verify_file`

```elixir
def verify_file(path, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 54: `def verify_document`

```elixir
def verify_document(document, public_key, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 67: `def status`

```elixir
def status(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 102: `def format_error`

```elixir
def format_error({:file_read_failed, reason}), do: "cannot read lease file: #{reason}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:file_read_failed, reason}` - путь к artifact, manifest, journal или executable файлу.

### line 103: `def format_error`

```elixir
def format_error({:invalid_lease_json, _message}), do: "invalid lease JSON"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_lease_json, _message}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 104: `def format_error`

```elixir
def format_error(:invalid_lease_document), do: "invalid lease document"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_lease_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 105: `def format_error`

```elixir
def format_error(:invalid_signature), do: "invalid lease signature"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_signature` - token/signature/key для проверки license/update integrity.

### line 106: `def format_error`

```elixir
def format_error({:invalid_signature_encoding, _reason}), do: "invalid lease signature encoding"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_signature_encoding, _reason}` - token/signature/key для проверки license/update integrity.

### line 107: `def format_error`

```elixir
def format_error(:invalid_lease_schema), do: "invalid lease schema"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_lease_schema` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 108: `def format_error`

```elixir
def format_error(:missing_lease), do: "lease file is missing"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 109: `def format_error`

```elixir
def format_error(:missing_license_id), do: "lease has no license id"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_license_id` - license payload, decoded claims или serialized license data.

### line 110: `def format_error`

```elixir
def format_error(:license_id_mismatch), do: "lease does not match offline license id"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:license_id_mismatch` - license payload, decoded claims или serialized license data.

### line 111: `def format_error`

```elixir
def format_error(:missing_key_id), do: "lease has no key id"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_key_id` - token/signature/key для проверки license/update integrity.

### line 112: `def format_error`

```elixir
def format_error(:key_id_mismatch), do: "lease does not match offline license key id"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:key_id_mismatch` - token/signature/key для проверки license/update integrity.

### line 113: `def format_error`

```elixir
def format_error(:missing_fingerprint), do: "lease has no fingerprint"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_fingerprint` - host fingerprint input/output.

### line 114: `def format_error`

```elixir
def format_error(:fingerprint_mismatch), do: "host fingerprint does not match lease"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:fingerprint_mismatch` - host fingerprint input/output.

### line 115: `def format_error`

```elixir
def format_error(:missing_valid_until), do: "lease has no validUntil"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_valid_until` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 116: `def format_error`

```elixir
def format_error({:invalid_valid_until, _reason}), do: "invalid lease validUntil"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_valid_until, _reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 117: `def format_error`

```elixir
def format_error(:lease_expired), do: "license lease expired"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:lease_expired` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 118: `def format_error`

```elixir
def format_error(:lease_grace), do: "license lease expired, grace period is active"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:lease_grace` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 119: `def format_error`

```elixir
def format_error(:missing_build_channel), do: "lease has no build channel"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_build_channel` - build/version metadata.

### line 120: `def format_error`

```elixir
def format_error(:empty_public_keyring), do: License.format_error(:empty_public_keyring)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:empty_public_keyring` - token/signature/key для проверки license/update integrity.

### line 121: `def format_error`

```elixir
def format_error(:invalid_public_keyring), do: License.format_error(:invalid_public_keyring)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_public_keyring` - token/signature/key для проверки license/update integrity.

### line 123: `def format_error`

```elixir
def format_error({:invalid_public_keyring, reason}), do: License.format_error({:invalid_public_keyring, reason})
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_public_keyring, reason}` - token/signature/key для проверки license/update integrity.

### line 126: `def format_error`

```elixir
def format_error({:unknown_license_key_id, key_id}), do: License.format_error({:unknown_license_key_id, key_id})
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:unknown_license_key_id, key_id}` - license payload, decoded claims или serialized license data.

### line 129: `def format_error`

```elixir
def format_error({:license_key_revoked, key_id}), do: License.format_error({:license_key_revoked, key_id})
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:license_key_revoked, key_id}` - license payload, decoded claims или serialized license data.

### line 132: `def format_error`

```elixir
def format_error({:missing_runtime_metadata, field}) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:missing_runtime_metadata, field}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 136: `def format_error`

```elixir
def format_error({:lease_constraint_mismatch, field}) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:lease_constraint_mismatch, field}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 140: `def format_error`

```elixir
def format_error(reason), do: inspect(reason)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 142: `defp status_from_file`

```elixir
defp status_from_file(base, path, fingerprint, now, version_info, grace_seconds, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к artifact, manifest, journal или executable файлу.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.
- `grace_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 170: `defp summarize_verified_status`

```elixir
defp summarize_verified_status( base, payload, fingerprint, now, version_info, grace_seconds, opts ) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.
- `grace_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 223: `defp verify_payload`

```elixir
defp verify_payload(payload, fingerprint, now, version_info, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 237: `defp read_lease_file`

```elixir
defp read_lease_file(path) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 244: `defp decode_lease_json`

```elixir
defp decode_lease_json(raw) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 251: `defp decode_lease_document`

```elixir
defp decode_lease_document(%{"payload" => payload, "signature" => signature})
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 256: `defp decode_lease_document`

```elixir
defp decode_lease_document(_document), do: {:error, :invalid_lease_document}
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 258: `defp status_public_keys`

```elixir
defp status_public_keys(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 277: `defp unwrap_ok`

```elixir
defp unwrap_ok({:ok, value}), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, value}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 278: `defp unwrap_ok`

```elixir
defp unwrap_ok(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `defp decode_signature`

```elixir
defp decode_signature(signature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `signature` - token/signature/key для проверки license/update integrity.

### line 293: `defp verify_schema`

```elixir
defp verify_schema(%{"schema" => @schema}), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 294: `defp verify_schema`

```elixir
defp verify_schema(_payload), do: {:error, :invalid_lease_schema}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_payload` - license payload, decoded claims или serialized license data.

### line 296: `defp verify_license_id`

```elixir
defp verify_license_id(payload, expected_license_id) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `expected_license_id` - license payload, decoded claims или serialized license data.

### line 307: `defp verify_key_id`

```elixir
defp verify_key_id(payload, expected_key_id) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `expected_key_id` - token/signature/key для проверки license/update integrity.

### line 318: `defp verify_fingerprint`

```elixir
defp verify_fingerprint(payload, expected_fingerprint) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `expected_fingerprint` - host fingerprint input/output.

### line 328: `defp verify_build_channel`

```elixir
defp verify_build_channel(payload, :skip) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `:skip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 336: `defp verify_build_channel`

```elixir
defp verify_build_channel(payload, version_info) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `version_info` - build/version metadata.

### line 348: `defp lease_time_status`

```elixir
defp lease_time_status(payload, now, grace_seconds) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `grace_seconds` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 365: `defp valid_until`

```elixir
defp valid_until(payload) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.

### line 378: `defp lease_status_summary`

```elixir
defp lease_status_summary(payload, fingerprint, opts, version_info) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `opts` - keyword/options map с license/update/hot patch flags.
- `version_info` - build/version metadata.

### line 403: `defp build_channel_matched`

```elixir
defp build_channel_matched(_payload, :skip), do: nil
```

**Роль.** читает build/version metadata.

**Параметры.**

- `_payload` - license payload, decoded claims или serialized license data.
- `:skip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 405: `defp build_channel_matched`

```elixir
defp build_channel_matched(payload, version_info) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `version_info` - build/version metadata.

### line 415: `defp put_status_error`

```elixir
defp put_status_error(status, status_name, reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 424: `defp reason_code`

```elixir
defp reason_code(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 425: `defp reason_code`

```elixir
defp reason_code({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{reason, _detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 426: `defp reason_code`

```elixir
defp reason_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 428: `defp version_value`

```elixir
defp version_value(nil, _key), do: nil
```

**Роль.** читает build/version metadata.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 430: `defp version_value`

```elixir
defp version_value(%{} = version_info, key) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version_info` - build/version metadata.
- `key` - token/signature/key для проверки license/update integrity.

### line 434: `defp string_value`

```elixir
defp string_value(map, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 449: `defp env_bool`

```elixir
defp env_bool(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 469: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
