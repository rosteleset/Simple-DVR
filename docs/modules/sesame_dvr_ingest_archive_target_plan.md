# `SesameDvr.Ingest.ArchiveTargetPlan`

Файл: `lib/sesame_dvr/ingest/archive_target_plan.ex`.

`ArchiveTargetPlan` — чистый builder native-compatible write plan для archive target selection. Он читает текущую storage write policy, берёт writable volume candidates, строит `single` или `round_robin` plan с initial cursor и отдаёт его в native ingest path через `ArchiveTargetBroker`.

## Актуальность

- Описание соответствует source commit `1de7db83` (`2026-06-17 22:21:23 +0400`) - Expand default hot patch allowlist.
- Актуальность восстановлена по пути исходника и function line/signature anchors.

## Функции

### line 16: `def build`
Сигнатура: `def build(%Config{} = config, %Camera{} = camera, output_mode) when is_binary(output_mode)`.

Параметры: `%Config{} = config, %Camera{} = camera, output_mode`.

Назначение: Public entrypoint: строит native archive target plan для camera/output mode или возвращает `nil`, если plan нельзя безопасно отдать native writer.

### line 29: `def build`
Сигнатура: `def build(_config, _camera, _output_mode), do: nil`.

Параметры: `_config, _camera, _output_mode`.

Назначение: Public entrypoint: строит native archive target plan для camera/output mode или возвращает `nil`, если plan нельзя безопасно отдать native writer.

### line 31: `defp native_plan_allowed`
Сигнатура: `defp native_plan_allowed?(%Camera{} = camera, output_mode) when output_mode in [@direct_archive_mode, @live_buffer_archive_mode]`.

Параметры: `%Camera{} = camera, output_mode`.

Назначение: Внутренний helper выбора archive target plan.

### line 36: `defp native_plan_allowed`
Сигнатура: `defp native_plan_allowed?(_camera, _output_mode), do: false`.

Параметры: `_camera, _output_mode`.

Назначение: Внутренний helper выбора archive target plan.

### line 38: `defp build_from_policy`
Сигнатура: `defp build_from_policy(%Config{} = config, %Camera{name: camera_name})`.

Параметры: `%Config{} = config, %Camera{name: camera_name}`.

Назначение: Разбирает storage write policy и выбирает нужный тип plan: sticky camera, per-segment round-robin или single volume.

### line 60: `defp writable_candidates`
Сигнатура: `defp writable_candidates(%Config{} = config)`.

Параметры: `%Config{} = config`.

Назначение: Берёт volume snapshot и фильтрует writable candidates через `VolumeManager`.

### line 65: `defp build_sticky_camera_plan`
Сигнатура: `defp build_sticky_camera_plan(candidates, %WritePolicy{} = policy, camera_name)`.

Параметры: `candidates, %WritePolicy{} = policy, camera_name`.

Назначение: Строит deterministic single-volume plan для scope `camera`, используя hash camera name и weighted ids.

### line 79: `defp build_camera_segment_plan`
Сигнатура: `defp build_camera_segment_plan(candidates, %WritePolicy{} = policy, camera_name)`.

Параметры: `candidates, %WritePolicy{} = policy, camera_name`.

Назначение: Строит round-robin plan по candidate volumes для scope `camera_segment`.

### line 99: `defp build_single_plan`
Сигнатура: `defp build_single_plan({%Volume{} = volume, _status})`.

Параметры: `{%Volume{} = volume, _status}`.

Назначение: Строит plan mode `single` из выбранного volume или возвращает nil для отсутствующего candidate.

### line 108: `defp build_single_plan`
Сигнатура: `defp build_single_plan(_candidate), do: nil`.

Параметры: `_candidate`.

Назначение: Строит plan mode `single` из выбранного volume или возвращает nil для отсутствующего candidate.

### line 110: `defp selected_candidate`
Сигнатура: `defp selected_candidate(candidates, %WritePolicy{type: "single", volume_id: volume_id} = policy)`.

Параметры: `candidates, %WritePolicy{type: "single", volume_id: volume_id} = policy`.

Назначение: Выбирает explicit volume_id для single policy или fallback candidate.

### line 114: `defp selected_candidate`
Сигнатура: `defp selected_candidate(candidates, %WritePolicy{} = policy), do: fallback_candidate(candidates, policy)`.

Параметры: `candidates, %WritePolicy{} = policy`.

Назначение: Выбирает explicit volume_id для single policy или fallback candidate.

### line 117: `defp fallback_candidate`
Сигнатура: `defp fallback_candidate(candidates, %WritePolicy{fallback: "least_used"})`.

Параметры: `candidates, %WritePolicy{fallback: "least_used"}`.

Назначение: Выбирает fallback volume: least-used или первый candidate; empty list даёт nil.

### line 130: `defp fallback_candidate`
Сигнатура: `defp fallback_candidate([candidate | _rest], _policy), do: candidate`.

Параметры: `[candidate | _rest], _policy`.

Назначение: Выбирает fallback volume: least-used или первый candidate; empty list даёт nil.

### line 131: `defp fallback_candidate`
Сигнатура: `defp fallback_candidate([], _policy), do: nil`.

Параметры: `[], _policy`.

Назначение: Выбирает fallback volume: least-used или первый candidate; empty list даёт nil.

### line 133: `defp weighted_candidates`
Сигнатура: `defp weighted_candidates(candidates, %WritePolicy{type: "weighted_round_robin"})`.

Параметры: `candidates, %WritePolicy{type: "weighted_round_robin"}`.

Назначение: Разворачивает candidates по `Volume.weight` для weighted round-robin policy.

### line 139: `defp weighted_candidates`
Сигнатура: `defp weighted_candidates(candidates, _policy), do: candidates`.

Параметры: `candidates, _policy`.

Назначение: Разворачивает candidates по `Volume.weight` для weighted round-robin policy.

### line 141: `defp weighted_ids`
Сигнатура: `defp weighted_ids(candidates, %WritePolicy{type: "weighted_round_robin"})`.

Параметры: `candidates, %WritePolicy{type: "weighted_round_robin"}`.

Назначение: Разворачивает volume ids по весам для sticky camera hashing.

### line 147: `defp weighted_ids`
Сигнатура: `defp weighted_ids(candidates, _policy)`.

Параметры: `candidates, _policy`.

Назначение: Разворачивает volume ids по весам для sticky camera hashing.

### line 151: `defp normalized_weight`
Сигнатура: `defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight`.

Параметры: `weight`.

Назначение: Нормализует невалидный/нулевой вес volume к 1.

### line 152: `defp normalized_weight`
Сигнатура: `defp normalized_weight(_weight), do: 1`.

Параметры: `_weight`.

Назначение: Нормализует невалидный/нулевой вес volume к 1.

### line 154: `defp by_id`
Сигнатура: `defp by_id(candidates, id) when is_binary(id)`.

Параметры: `candidates, id`.

Назначение: Ищет candidate по volume id.

### line 161: `defp by_id`
Сигнатура: `defp by_id(_candidates, _id), do: nil`.

Параметры: `_candidates, _id`.

Назначение: Ищет candidate по volume id.

### line 163: `defp volume_entry`
Сигнатура: `defp volume_entry(%Volume{id: id, root: root}) when is_binary(id) and is_binary(root)`.

Параметры: `%Volume{id: id, root: root}`.

Назначение: Кодирует volume в native plan entry `%{"id", "root"}` с expanded root path.
