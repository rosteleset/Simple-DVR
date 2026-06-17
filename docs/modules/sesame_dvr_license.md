# `SesameDvr.License`

License payload parsing/signature/limits.

- Исходник: `lib/sesame_dvr/license.ex`
- Функций/клауза: 141

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

License payload parsing/signature/limits. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 93: `def check_startup`

```elixir
def check_startup! do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `! do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 118: `def required`

```elixir
def required?(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `?(opts` - keyword/options map с license/update/hot patch flags.

### line 128: `defp configured_required`

```elixir
defp configured_required? do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `? do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 135: `def license_path`

```elixir
def license_path do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- Нет явных параметров.

### line 141: `defp default_license_path`

```elixir
defp default_license_path, do: @default_license_path
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- Нет явных параметров.

### line 143: `def compiled_public_key_pem`

```elixir
def compiled_public_key_pem, do: @compiled_public_key_pem
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 145: `def verify_file`

```elixir
def verify_file(path, opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 158: `def status`

```elixir
def status(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 189: `def verify_document`

```elixir
def verify_document( document, public_key, fingerprint, now \\ DateTime.utc_now(), version_info \\ Version.info() )
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.

### line 197: `def verify_document`

```elixir
def verify_document( %{"payload" => payload, "signature" => signature}, public_key, fingerprint, now, version_info )
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.

### line 214: `def verify_document`

```elixir
def verify_document(_document, _public_key, _fingerprint, _now, _version_info) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_public_key` - token/signature/key для проверки license/update integrity.
- `_fingerprint` - host fingerprint input/output.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_version_info` - build/version metadata.

### line 218: `def build_document`

```elixir
def build_document(%{} = payload, private_key) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `private_key` - token/signature/key для проверки license/update integrity.

### line 231: `def public_key`

```elixir
def public_key do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 237: `def public_keys`

```elixir
def public_keys do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- Нет явных параметров.

### line 241: `def native_public_keyring_json`

```elixir
def native_public_keyring_json(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 261: `def decode_public_key`

```elixir
def decode_public_key(pem) when is_binary(pem) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `pem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 265: `def decode_public_keyring`

```elixir
def decode_public_keyring({:pem, pem, key_id}) when is_binary(pem) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:pem, pem, key_id}` - token/signature/key для проверки license/update integrity.

### line 271: `def decode_public_keyring`

```elixir
def decode_public_keyring({:json, raw, base_dir}) when is_binary(raw) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:json, raw, base_dir}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 280: `def decode_public_keyring`

```elixir
def decode_public_keyring(public_key) when is_tuple(public_key) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `public_key` - token/signature/key для проверки license/update integrity.

### line 284: `def decode_public_keyring`

```elixir
def decode_public_keyring(entries) when is_list(entries) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 299: `def decode_public_keyring`

```elixir
def decode_public_keyring(_value), do: {:error, :invalid_public_keyring}
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 301: `def decode_private_key`

```elixir
def decode_private_key(pem) when is_binary(pem) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `pem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 305: `def load_private_key`

```elixir
def load_private_key(path) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 311: `def public_key_from_private`

```elixir
def public_key_from_private( {:RSAPrivateKey, _version, modulus, public_exponent, _private_exponent, _prime1, _prime2, _exponent1, _exponent2, _coefficient, _other} ) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:RSAPrivateKey, _version, modulus, public_exponent, _private_exponent, _prime1, _prime2, _exponent1, _exponent2, _coefficient, _other}` - token/signature/key для проверки license/update integrity.

### line 318: `def public_key_from_private`

```elixir
def public_key_from_private(_private_key), do: nil
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `_private_key` - token/signature/key для проверки license/update integrity.

### line 320: `def format_error`

```elixir
def format_error({:file_error, reason}), do: inspect(reason)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:file_error, reason}` - путь к artifact, manifest, journal или executable файлу.

### line 321: `def format_error`

```elixir
def format_error({:file_read_failed, reason}), do: "cannot read license file: #{reason}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:file_read_failed, reason}` - путь к artifact, manifest, journal или executable файлу.

### line 322: `def format_error`

```elixir
def format_error({:invalid_license_json, _message}), do: "invalid license JSON"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_license_json, _message}` - license payload, decoded claims или serialized license data.

### line 323: `def format_error`

```elixir
def format_error({:invalid_signature_encoding, _reason}), do: "invalid signature encoding"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_signature_encoding, _reason}` - token/signature/key для проверки license/update integrity.

### line 324: `def format_error`

```elixir
def format_error(:invalid_signature), do: "invalid signature"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_signature` - token/signature/key для проверки license/update integrity.

### line 325: `def format_error`

```elixir
def format_error(:expired), do: "license expired"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:expired` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 326: `def format_error`

```elixir
def format_error(:not_yet_valid), do: "license is not valid yet"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:not_yet_valid` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 327: `def format_error`

```elixir
def format_error(:fingerprint_mismatch), do: "host fingerprint does not match license"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:fingerprint_mismatch` - host fingerprint input/output.

### line 328: `def format_error`

```elixir
def format_error(:missing_fingerprint), do: "license has no fingerprints"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_fingerprint` - host fingerprint input/output.

### line 329: `def format_error`

```elixir
def format_error(:missing_license), do: "license file is missing"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:missing_license` - license payload, decoded claims или serialized license data.

### line 330: `def format_error`

```elixir
def format_error(:invalid_license_document), do: "invalid license document"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_license_document` - license payload, decoded claims или serialized license data.

### line 331: `def format_error`

```elixir
def format_error(:empty_public_keyring), do: "license public keyring is empty"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:empty_public_keyring` - token/signature/key для проверки license/update integrity.

### line 332: `def format_error`

```elixir
def format_error(:invalid_public_keyring), do: "invalid license public keyring"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `:invalid_public_keyring` - token/signature/key для проверки license/update integrity.

### line 334: `def format_error`

```elixir
def format_error({:invalid_public_keyring, reason}), do: "invalid license public keyring: #{reason}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:invalid_public_keyring, reason}` - token/signature/key для проверки license/update integrity.

### line 337: `def format_error`

```elixir
def format_error({:unknown_license_key_id, key_id}), do: "unknown license key id: #{key_id}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:unknown_license_key_id, key_id}` - license payload, decoded claims или serialized license data.

### line 338: `def format_error`

```elixir
def format_error({:license_key_revoked, key_id}), do: "license key is revoked: #{key_id}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:license_key_revoked, key_id}` - license payload, decoded claims или serialized license data.

### line 339: `def format_error`

```elixir
def format_error({:missing_runtime_metadata, field}), do: "runtime metadata is missing #{field}"
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:missing_runtime_metadata, field}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 341: `def format_error`

```elixir
def format_error({:artifact_constraint_mismatch, field}) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `{:artifact_constraint_mismatch, field}` - release artifact/hot patch manifest metadata.

### line 345: `def format_error`

```elixir
def format_error(reason), do: inspect(reason)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 347: `defp status_from_file`

```elixir
defp status_from_file(base, path, fingerprint, now, version_info, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `path` - путь к artifact, manifest, journal или executable файлу.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 367: `defp summarize_verified_status`

```elixir
defp summarize_verified_status(base, payload, fingerprint, now, version_info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `base` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `version_info` - build/version metadata.

### line 382: `defp read_license_file`

```elixir
defp read_license_file(path) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.

### line 389: `defp decode_license_json`

```elixir
defp decode_license_json(raw) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `raw` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 396: `defp decode_license_document`

```elixir
defp decode_license_document(%{"payload" => payload, "signature" => signature})
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 401: `defp decode_license_document`

```elixir
defp decode_license_document(_document), do: {:error, :invalid_license_document}
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 403: `defp status_public_keys`

```elixir
defp status_public_keys(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 422: `defp unwrap_ok`

```elixir
defp unwrap_ok({:ok, value}), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:ok, value}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 423: `defp unwrap_ok`

```elixir
defp unwrap_ok(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 425: `defp license_status_summary`

```elixir
defp license_status_summary(payload, fingerprint, version_info) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `version_info` - build/version metadata.

### line 448: `defp put_status_error`

```elixir
defp put_status_error(status, status_name, reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `status` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `status_name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 457: `defp reason_code`

```elixir
defp reason_code(reason) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 458: `defp reason_code`

```elixir
defp reason_code({reason, _detail}) when is_atom(reason), do: Atom.to_string(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{reason, _detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 459: `defp reason_code`

```elixir
defp reason_code(reason), do: inspect(reason)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 461: `defp effective_required`

```elixir
defp effective_required?(required_option, version_info) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(required_option, version_info) do` - build/version metadata.

### line 472: `defp protected_build`

```elixir
defp protected_build?(version_info) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `?(version_info) do` - build/version metadata.

### line 478: `defp keyring_keys`

```elixir
defp keyring_keys(%{"keys" => keys}) when is_list(keys), do: {:ok, keys}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 479: `defp keyring_keys`

```elixir
defp keyring_keys(keys) when is_list(keys), do: {:ok, keys}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `keys` - token/signature/key для проверки license/update integrity.

### line 480: `defp keyring_keys`

```elixir
defp keyring_keys(_decoded), do: {:error, :invalid_public_keyring}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_decoded` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 482: `defp decode_public_keyring_entries`

```elixir
defp decode_public_keyring_entries(keys, base_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `keys` - token/signature/key для проверки license/update integrity.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 497: `defp decode_public_keyring_entry`

```elixir
defp decode_public_keyring_entry(%{} = entry, base_dir) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 514: `defp decode_public_keyring_entry`

```elixir
defp decode_public_keyring_entry(_entry, _base_dir), do: {:error, :invalid_public_keyring}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 516: `defp keyring_entry_pem`

```elixir
defp keyring_entry_pem(%{"publicKeyPem" => pem}, _base_dir) when is_binary(pem), do: {:ok, pem}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 518: `defp keyring_entry_pem`

```elixir
defp keyring_entry_pem(%{"publicKeyPath" => path}, base_dir) when is_binary(path) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `%{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 529: `defp keyring_entry_pem`

```elixir
defp keyring_entry_pem(_entry, _base_dir), do: {:error, :invalid_public_keyring}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_base_dir` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 531: `defp normalize_keyring_entry`

```elixir
defp normalize_keyring_entry(%{public_key: public_key} = entry) when is_tuple(public_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 547: `defp normalize_keyring_entry`

```elixir
defp normalize_keyring_entry(%{"public_key" => public_key} = entry) when is_tuple(public_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 556: `defp normalize_keyring_entry`

```elixir
defp normalize_keyring_entry(public_key) when is_tuple(public_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `public_key` - token/signature/key для проверки license/update integrity.

### line 560: `defp normalize_keyring_entry`

```elixir
defp normalize_keyring_entry(_entry), do: {:error, :invalid_public_keyring}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 562: `defp keyring_entry`

```elixir
defp keyring_entry(id, aliases, revoked_at, public_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `id` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `aliases` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `revoked_at` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.

### line 571: `defp native_public_keyring_entry`

```elixir
defp native_public_keyring_entry(entry) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 582: `defp put_native_keyring_datetime`

```elixir
defp put_native_keyring_datetime(entry, _key, nil), do: entry
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 584: `defp put_native_keyring_datetime`

```elixir
defp put_native_keyring_datetime(entry, key, %DateTime{} = datetime) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entry` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.
- `datetime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 588: `defp public_key_pem`

```elixir
defp public_key_pem(public_key) when is_tuple(public_key) and tuple_size(public_key) > 0 do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `public_key` - token/signature/key для проверки license/update integrity.

### line 595: `defp keyring_candidates`

```elixir
defp keyring_candidates(entries, payload, now) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `entries` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - license payload, decoded claims или serialized license data.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 617: `defp keyring_entry_matches`

```elixir
defp keyring_entry_matches?(_entry, nil), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_entry, nil)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 618: `defp keyring_entry_matches`

```elixir
defp keyring_entry_matches?(%{id: nil, aliases: []}, _key_id), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{id: nil, aliases: []}, _key_id)` - token/signature/key для проверки license/update integrity.

### line 620: `defp keyring_entry_matches`

```elixir
defp keyring_entry_matches?(entry, key_id) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(entry, key_id) do` - token/signature/key для проверки license/update integrity.

### line 624: `defp keyring_entry_revoked`

```elixir
defp keyring_entry_revoked?(%{revoked_at: nil}, _now), do: false
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{revoked_at: nil}, _now)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 626: `defp keyring_entry_revoked`

```elixir
defp keyring_entry_revoked?(%{revoked_at: %DateTime{} = revoked_at}, now) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(%{revoked_at: %DateTime{}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 630: `defp optional_datetime`

```elixir
defp optional_datetime(nil), do: {:ok, nil}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 631: `defp optional_datetime`

```elixir
defp optional_datetime(""), do: {:ok, nil}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 632: `defp optional_datetime`

```elixir
defp optional_datetime(%DateTime{} = datetime), do: {:ok, datetime}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `datetime` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 634: `defp optional_datetime`

```elixir
defp optional_datetime(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 638: `defp optional_datetime`

```elixir
defp optional_datetime(_value), do: {:error, :invalid_public_keyring}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 640: `defp decode_pem`

```elixir
defp decode_pem(pem, accepted_types) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `pem` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `accepted_types` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 658: `defp decode_signature`

```elixir
defp decode_signature(signature) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `signature` - token/signature/key для проверки license/update integrity.

### line 671: `def verify_payload_signature`

```elixir
def verify_payload_signature( payload, signature, public_key_or_keyring, now \\ DateTime.utc_now() )
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `signature` - token/signature/key для проверки license/update integrity.
- `public_key_or_keyring` - token/signature/key для проверки license/update integrity.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 678: `def verify_payload_signature`

```elixir
def verify_payload_signature(payload, signature, public_key, _now)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `signature` - token/signature/key для проверки license/update integrity.
- `public_key` - token/signature/key для проверки license/update integrity.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 690: `def verify_payload_signature`

```elixir
def verify_payload_signature(payload, signature, public_keyring, now)
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `signature` - token/signature/key для проверки license/update integrity.
- `public_keyring` - token/signature/key для проверки license/update integrity.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 704: `def verify_payload_signature`

```elixir
def verify_payload_signature(payload, signature, keyring_source, now) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `signature` - token/signature/key для проверки license/update integrity.
- `keyring_source` - token/signature/key для проверки license/update integrity.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 710: `defp verify_time_window`

```elixir
defp verify_time_window(payload, now) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 716: `defp verify_not_before`

```elixir
defp verify_not_before(nil, _now), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 717: `defp verify_not_before`

```elixir
defp verify_not_before("", _now), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 719: `defp verify_not_before`

```elixir
defp verify_not_before(value, now) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 729: `defp verify_expires_at`

```elixir
defp verify_expires_at(nil, _now), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 730: `defp verify_expires_at`

```elixir
defp verify_expires_at("", _now), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 732: `defp verify_expires_at`

```elixir
defp verify_expires_at(value, now) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 742: `defp parse_datetime`

```elixir
defp parse_datetime(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 749: `defp verify_fingerprint`

```elixir
defp verify_fingerprint(payload, fingerprint) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.

### line 759: `defp verify_artifact_constraints`

```elixir
defp verify_artifact_constraints(_payload, :skip), do: :ok
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_payload` - license payload, decoded claims или serialized license data.
- `:skip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 761: `defp verify_artifact_constraints`

```elixir
defp verify_artifact_constraints(payload, version_info) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `version_info` - build/version metadata.

### line 809: `defp artifact_matched`

```elixir
defp artifact_matched(constraints, _payload, _version_info) when map_size(constraints) == 0, do: nil
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `constraints` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_payload` - license payload, decoded claims или serialized license data.
- `_version_info` - build/version metadata.

### line 812: `defp artifact_matched`

```elixir
defp artifact_matched(_constraints, payload, version_info) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `_constraints` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `payload` - license payload, decoded claims или serialized license data.
- `version_info` - build/version metadata.

### line 816: `defp artifact_constraints`

```elixir
defp artifact_constraints(payload) do
```

**Роль.** проверяет или запускает update/release workflow.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.

### line 836: `defp normalized_target_constraints`

```elixir
defp normalized_target_constraints(%{} = target) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 844: `defp normalized_target_constraints`

```elixir
defp normalized_target_constraints(_target), do: %{}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_target` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 846: `defp verify_allowed`

```elixir
defp verify_allowed(_field, _actual, []), do: :ok
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `_field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 848: `defp verify_allowed`

```elixir
defp verify_allowed(field, actual, allowed) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `allowed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 856: `defp verify_commit_allowed`

```elixir
defp verify_commit_allowed(_actual, []), do: :ok
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `_actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 858: `defp verify_commit_allowed`

```elixir
defp verify_commit_allowed(actual, allowed) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `allowed` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 871: `defp commit_matches`

```elixir
defp commit_matches?(actual, allowed) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(actual, allowed) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 876: `defp verify_boolean`

```elixir
defp verify_boolean(_field, _actual, nil), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 878: `defp verify_boolean`

```elixir
defp verify_boolean(field, actual, expected) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 886: `defp verify_expected`

```elixir
defp verify_expected(_field, _actual, nil), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 888: `defp verify_expected`

```elixir
defp verify_expected(field, actual, expected) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `field` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `actual` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `expected` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 896: `defp version_value`

```elixir
defp version_value(:skip, _key), do: nil
```

**Роль.** читает build/version metadata.

**Параметры.**

- `:skip` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 897: `defp version_value`

```elixir
defp version_value(nil, _key), do: nil
```

**Роль.** читает build/version metadata.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 899: `defp version_value`

```elixir
defp version_value(%{} = version_info, key) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version_info` - build/version metadata.
- `key` - token/signature/key для проверки license/update integrity.

### line 903: `defp nested_version_value`

```elixir
defp nested_version_value(version_info, keys) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version_info` - build/version metadata.
- `keys` - token/signature/key для проверки license/update integrity.

### line 912: `defp string_list_value`

```elixir
defp string_list_value(map, plural_key, singular_key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `plural_key` - token/signature/key для проверки license/update integrity.
- `singular_key` - token/signature/key для проверки license/update integrity.

### line 927: `defp string_value`

```elixir
defp string_value(map, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 942: `defp boolean_value`

```elixir
defp boolean_value(map, key) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 949: `defp string_list`

```elixir
defp string_list(map, key), do: normalize_string_list(Map.get(map, key))
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `key` - token/signature/key для проверки license/update integrity.

### line 951: `defp normalize_string`

```elixir
defp normalize_string(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 953: `defp normalize_string`

```elixir
defp normalize_string(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 962: `defp normalize_string`

```elixir
defp normalize_string(value) when is_atom(value), do: value |> Atom.to_string() |> normalize_string()
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 965: `defp normalize_string`

```elixir
defp normalize_string(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 967: `defp normalize_string_list`

```elixir
defp normalize_string_list(values) when is_list(values) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 973: `defp normalize_string_list`

```elixir
defp normalize_string_list(_values), do: []
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 975: `defp reject_empty_values`

```elixir
defp reject_empty_values(map) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `map` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 987: `defp empty_to_nil`

```elixir
defp empty_to_nil(value) when is_map(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 991: `defp non_empty_string`

```elixir
defp non_empty_string?(value), do: is_binary(value) and String.trim(value) != ""
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(value)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 993: `defp payload_fingerprints`

```elixir
defp payload_fingerprints(payload) do
```

**Роль.** строит host fingerprint.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.

### line 1008: `defp license_label`

```elixir
defp license_label(payload) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.

### line 1017: `defp env_bool`

```elixir
defp env_bool(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 1037: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
