# `SesameDvr.LicenseRenewal`

Обновление/renew license lease.

- Исходник: `lib/sesame_dvr/license_renewal.ex`
- Функций/клауза: 102

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Назначение

Обновление/renew license lease. Документ перечисляет каждую `def`/`defp`/`defmacro` клаузу, параметры и роль в license/update/hot patch pipeline.

## Функции

### line 15: `def maybe_renew`

```elixir
def maybe_renew(status_opts \\ [], lease_opts \\ [], opts \\ []) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `status_opts` - keyword/options map с license/update/hot patch flags.
- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 40: `def renew_now`

```elixir
def renew_now(status_opts \\ [], lease_opts \\ [], opts \\ []) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `status_opts` - keyword/options map с license/update/hot patch flags.
- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 96: `def status`

```elixir
def status(opts \\ []) do
```

**Роль.** публичная функция license/update модуля.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 139: `defp renewable_offline`

```elixir
defp renewable_offline?(%{valid: true}), do: true
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(%{valid: true})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 141: `defp renewable_offline`

```elixir
defp renewable_offline?(%{ license: %{trusted: true, fingerprintMatched: true} = license, error: %{reason: "expired"} }) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(%{ license: %{trusted: true, fingerprintMatched: true}` - license payload, decoded claims или serialized license data.

### line 148: `defp renewable_offline`

```elixir
defp renewable_offline?(_offline), do: false
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(_offline)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 150: `defp renewal_request`

```elixir
defp renewal_request(license_id, fingerprint, build_channel, version_info, opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `license_id` - license payload, decoded claims или serialized license data.
- `fingerprint` - host fingerprint input/output.
- `build_channel` - build/version metadata.
- `version_info` - build/version metadata.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 165: `defp maybe_put_telemetry`

```elixir
defp maybe_put_telemetry(request, opts, version_info) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `version_info` - build/version metadata.

### line 178: `defp put_telemetry`

```elixir
defp put_telemetry(request, telemetry) when is_map(telemetry) do
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `telemetry` - telemetry snapshot/counters для license server.

### line 182: `defp put_telemetry`

```elixir
defp put_telemetry(request, _telemetry), do: request
```

**Роль.** формирует telemetry payload для license checks.

**Параметры.**

- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_telemetry` - telemetry snapshot/counters для license server.

### line 184: `defp renewal_due`

```elixir
defp renewal_due?(lease, now, opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(lease, now, opts) do` - keyword/options map с license/update/hot patch flags.

### line 197: `defp last_renewal_reference`

```elixir
defp last_renewal_reference(lease, state) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `state` - состояние GenServer/license/update/hotpatch процесса.

### line 203: `defp post_json`

```elixir
defp post_json(url, request, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 216: `defp renew_against_urls`

```elixir
defp renew_against_urls( urls, request, public_key, fingerprint, license_id, key_id, version_info, now, lease_path, license_path, replacement_required?, opts ) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `urls` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `license_id` - license payload, decoded claims или serialized license data.
- `key_id` - token/signature/key для проверки license/update integrity.
- `version_info` - build/version metadata.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lease_path` - путь к artifact, manifest, journal или executable файлу.
- `license_path` - license payload, decoded claims или serialized license data.
- `replacement_required?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 247: `defp do_renew_against_urls`

```elixir
defp do_renew_against_urls( [], last_error, _request, _public_key, _fingerprint, _license_id, _key_id, _version_info, _now, _lease_path, _license_path, _replacement_required?, _opts ) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `[]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `last_error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_public_key` - token/signature/key для проверки license/update integrity.
- `_fingerprint` - host fingerprint input/output.
- `_license_id` - license payload, decoded claims или serialized license data.
- `_key_id` - token/signature/key для проверки license/update integrity.
- `_version_info` - build/version metadata.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_lease_path` - путь к artifact, manifest, journal или executable файлу.
- `_license_path` - license payload, decoded claims или serialized license data.
- `_replacement_required?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 265: `defp do_renew_against_urls`

```elixir
defp do_renew_against_urls( [url | remaining], _last_error, request, public_key, fingerprint, license_id, key_id, version_info, now, lease_path, license_path, replacement_required?, opts ) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `[url | remaining]` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_last_error` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `license_id` - license payload, decoded claims или serialized license data.
- `key_id` - token/signature/key для проверки license/update integrity.
- `version_info` - build/version metadata.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lease_path` - путь к artifact, manifest, journal или executable файлу.
- `license_path` - license payload, decoded claims или serialized license data.
- `replacement_required?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 342: `defp httpc_post_json`

```elixir
defp httpc_post_json(url, request, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `request` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 375: `defp ensure_http_started`

```elixir
defp ensure_http_started do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 383: `defp ssl_options`

```elixir
defp ssl_options("https://" <> _rest) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `"https://" <> _rest` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 398: `defp ssl_options`

```elixir
defp ssl_options(_url), do: []
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 400: `defp decode_response`

```elixir
defp decode_response(body) when is_binary(body) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 408: `defp response_error`

```elixir
defp response_error(body) when is_binary(body) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `body` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 415: `defp response_lease`

```elixir
defp response_lease(%{"lease" => %{} = lease}), do: {:ok, lease}
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 416: `defp response_lease`

```elixir
defp response_lease(%{"licenseLease" => %{} = lease}), do: {:ok, lease}
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 417: `defp response_lease`

```elixir
defp response_lease(_response), do: {:error, :missing_lease}
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `_response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 419: `defp maybe_install_replacement_license`

```elixir
defp maybe_install_replacement_license( response, public_key, fingerprint, license_id, key_id, version_info, now, license_path, replacement_required? ) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `license_id` - license payload, decoded claims или serialized license data.
- `key_id` - token/signature/key для проверки license/update integrity.
- `version_info` - build/version metadata.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `license_path` - license payload, decoded claims или serialized license data.
- `replacement_required?` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 451: `defp response_replacement_license`

```elixir
defp response_replacement_license(%{"replacementLicense" => %{} = license}), do: {:ok, license}
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `license` - license payload, decoded claims или serialized license data.

### line 452: `defp response_replacement_license`

```elixir
defp response_replacement_license(%{"license" => %{} = license}), do: {:ok, license}
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `license` - license payload, decoded claims или serialized license data.

### line 453: `defp response_replacement_license`

```elixir
defp response_replacement_license(_response), do: :none
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `_response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 455: `defp install_replacement_license`

```elixir
defp install_replacement_license( document, public_key, fingerprint, license_id, key_id, version_info, now, license_path ) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `public_key` - token/signature/key для проверки license/update integrity.
- `fingerprint` - host fingerprint input/output.
- `license_id` - license payload, decoded claims или serialized license data.
- `key_id` - token/signature/key для проверки license/update integrity.
- `version_info` - build/version metadata.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `license_path` - license payload, decoded claims или serialized license data.

### line 473: `defp verify_replacement_license_identity`

```elixir
defp verify_replacement_license_identity(payload, license_id, key_id) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `payload` - license payload, decoded claims или serialized license data.
- `license_id` - license payload, decoded claims или serialized license data.
- `key_id` - token/signature/key для проверки license/update integrity.

### line 486: `defp write_attempt_state`

```elixir
defp write_attempt_state(nil, _now, _opts), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 488: `defp write_attempt_state`

```elixir
defp write_attempt_state(url, now, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 508: `defp write_success_state`

```elixir
defp write_success_state(url, response, lease_document, now, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `lease_document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 527: `defp write_error_state`

```elixir
defp write_error_state(nil, _reason, _now, _opts), do: :ok
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_opts` - keyword/options map с license/update/hot patch flags.

### line 529: `defp write_error_state`

```elixir
defp write_error_state(url, reason, now, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `url` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 550: `defp error_summary`

```elixir
defp error_summary({:http_status, status, detail}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:http_status, status, detail}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 560: `defp error_summary`

```elixir
defp error_summary({:http_error, reason}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:http_error, reason}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 568: `defp error_summary`

```elixir
defp error_summary({:invalid_response_json, message}) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `{:invalid_response_json, message}` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 576: `defp error_summary`

```elixir
defp error_summary(:invalid_response) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:invalid_response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 584: `defp error_summary`

```elixir
defp error_summary(:missing_lease) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:missing_lease` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 592: `defp error_summary`

```elixir
defp error_summary(:missing_replacement_license) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:missing_replacement_license` - license payload, decoded claims или serialized license data.

### line 600: `defp error_summary`

```elixir
defp error_summary(:replacement_license_id_mismatch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:replacement_license_id_mismatch` - license payload, decoded claims или serialized license data.

### line 608: `defp error_summary`

```elixir
defp error_summary(:replacement_key_id_mismatch) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `:replacement_key_id_mismatch` - token/signature/key для проверки license/update integrity.

### line 616: `defp error_summary`

```elixir
defp error_summary(reason) when is_atom(reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 624: `defp error_summary`

```elixir
defp error_summary(reason) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 632: `defp error_detail`

```elixir
defp error_detail(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 634: `defp error_detail`

```elixir
defp error_detail(detail) when is_binary(detail) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `detail` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 638: `defp error_detail`

```elixir
defp error_detail(%{} = detail) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `detail` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 647: `defp error_detail`

```elixir
defp error_detail(detail), do: inspect(detail)
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `detail` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 649: `defp retryable_http_status`

```elixir
defp retryable_http_status?(status) when is_integer(status) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(status)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 653: `defp retryable_http_status`

```elixir
defp retryable_http_status?(_status), do: true
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(_status)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 655: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?({:http_status, status, _detail}) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?({:http_status, status, _detail}) do` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 659: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?({:http_error, _reason}), do: true
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?({:http_error, _reason})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 660: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?({:invalid_response_json, _message}), do: true
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?({:invalid_response_json, _message})` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 661: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?(:invalid_response), do: true
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(:invalid_response)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 662: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?(:missing_lease), do: true
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(:missing_lease)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 663: `defp retryable_renewal_error`

```elixir
defp retryable_renewal_error?(_reason), do: false
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `?(_reason)` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 665: `defp write_state`

```elixir
defp write_state(state, opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `state` - состояние GenServer/license/update/hotpatch процесса.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 674: `defp write_lease_document`

```elixir
defp write_lease_document(path, document), do: write_json_atomic(path, document)
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 676: `defp write_license_document_if_changed`

```elixir
defp write_license_document_if_changed(path, document) do
```

**Роль.** проверяет license claims/limits или feature gate.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `document` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 685: `defp write_json_atomic`

```elixir
defp write_json_atomic(path, value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `path` - путь к artifact, manifest, journal или executable файлу.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 702: `defp read_state`

```elixir
defp read_state(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 714: `defp fetch_renewal_urls`

```elixir
defp fetch_renewal_urls(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 721: `defp enabled`

```elixir
defp enabled?(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `?(opts) do` - keyword/options map с license/update/hot patch flags.

### line 738: `defp renewal_url`

```elixir
defp renewal_url(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 742: `defp renewal_urls`

```elixir
defp renewal_urls(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 761: `defp renewal_urls_from_server_urls`

```elixir
defp renewal_urls_from_server_urls(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 775: `defp lease_path`

```elixir
defp lease_path(lease_opts, opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `opts` - keyword/options map с license/update/hot patch flags.

### line 781: `defp renewal_state_path`

```elixir
defp renewal_state_path(opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 788: `defp default_state_path`

```elixir
defp default_state_path do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- Нет явных параметров.

### line 795: `defp min_interval_seconds`

```elixir
defp min_interval_seconds(opts) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.

### line 811: `defp next_attempt_at`

```elixir
defp next_attempt_at(now, opts, response) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `now` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `opts` - keyword/options map с license/update/hot patch flags.
- `response` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 816: `defp renewal_interval_seconds`

```elixir
defp renewal_interval_seconds(opts, state_or_response) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `state_or_response` - состояние GenServer/license/update/hotpatch процесса.

### line 823: `defp renewal_now`

```elixir
defp renewal_now(opts, status_opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `status_opts` - keyword/options map с license/update/hot patch flags.

### line 827: `defp renewal_version_info`

```elixir
defp renewal_version_info(opts, status_opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `status_opts` - keyword/options map с license/update/hot patch flags.

### line 831: `defp renewal_public_key`

```elixir
defp renewal_public_key(opts, status_opts) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `status_opts` - keyword/options map с license/update/hot patch flags.

### line 842: `defp inherited_lease_opts`

```elixir
defp inherited_lease_opts(lease_opts, status_opts, offline) do
```

**Роль.** обслуживает license lease/check-in/renew flow.

**Параметры.**

- `lease_opts` - keyword/options map с license/update/hot patch flags.
- `status_opts` - keyword/options map с license/update/hot patch flags.
- `offline` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 855: `defp put_if_missing`

```elixir
defp put_if_missing(opts, _key, nil), do: opts
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `_key` - token/signature/key для проверки license/update integrity.
- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 857: `defp put_if_missing`

```elixir
defp put_if_missing(opts, key, value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `opts` - keyword/options map с license/update/hot patch flags.
- `key` - token/signature/key для проверки license/update integrity.
- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 861: `defp required_string`

```elixir
defp required_string(value, reason) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 866: `defp required_string`

```elixir
defp required_string(_value, reason), do: {:error, reason}
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `reason` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 868: `defp version_value`

```elixir
defp version_value(nil, _key), do: nil
```

**Роль.** читает build/version metadata.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
- `_key` - token/signature/key для проверки license/update integrity.

### line 870: `defp version_value`

```elixir
defp version_value(%{} = version_info, key) do
```

**Роль.** читает build/version metadata.

**Параметры.**

- `version_info` - build/version metadata.
- `key` - token/signature/key для проверки license/update integrity.

### line 874: `defp parse_datetime`

```elixir
defp parse_datetime(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 875: `defp parse_datetime`

```elixir
defp parse_datetime(""), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 877: `defp parse_datetime`

```elixir
defp parse_datetime(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 884: `defp parse_datetime`

```elixir
defp parse_datetime(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 886: `defp parse_integer`

```elixir
defp parse_integer(value) when is_integer(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 888: `defp parse_integer`

```elixir
defp parse_integer(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 895: `defp parse_integer`

```elixir
defp parse_integer(_value), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `_value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 897: `defp normalize_blank`

```elixir
defp normalize_blank(nil), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 898: `defp normalize_blank`

```elixir
defp normalize_blank(""), do: nil
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `""` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 900: `defp normalize_blank`

```elixir
defp normalize_blank(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 905: `defp normalize_blank`

```elixir
defp normalize_blank(value), do: value
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 907: `defp normalize_url_list`

```elixir
defp normalize_url_list(nil), do: []
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `nil` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 909: `defp normalize_url_list`

```elixir
defp normalize_url_list(values) when is_list(values) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `values` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 914: `defp normalize_url_list`

```elixir
defp normalize_url_list(value) when is_binary(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 921: `defp normalize_url_list`

```elixir
defp normalize_url_list(value) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `value` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 928: `defp dedupe_urls`

```elixir
defp dedupe_urls(urls) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `urls` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 934: `defp env_bool`

```elixir
defp env_bool(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.

### line 954: `defp env_value`

```elixir
defp env_value(name) do
```

**Роль.** внутренний helper license/update/hot patch pipeline.

**Параметры.**

- `name` - аргумент функции; точный смысл задаётся pattern match/guard в сигнатуре.
