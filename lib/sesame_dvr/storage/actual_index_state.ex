defmodule SesameDvr.Storage.ActualIndexState do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest

  @default_tail_ttl_ms 2 * 60 * 60 * 1_000

  def stats, do: FFmpegIngest.actual_index_state_stats()

  def segment_committed(
        volume_id,
        camera,
        hour_key,
        hour_path,
        segment_path,
        metadata,
        opts \\ []
      )

  def segment_committed(
        volume_id,
        camera,
        hour_key,
        hour_path,
        segment_path,
        metadata,
        opts
      )
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
             is_binary(hour_path) and is_binary(segment_path) do
    FFmpegIngest.actual_index_segment_committed(
      volume_id,
      camera,
      hour_key,
      hour_path,
      segment_id(segment_path, metadata),
      segment_path,
      unix_ms(metadata),
      duration_ms(metadata),
      bytes(metadata),
      to_string(Keyword.get(opts, :loaded_from, :ingest)),
      Keyword.get(opts, :ttl_ms, @default_tail_ttl_ms)
    )
  end

  def segment_committed(
        _volume_id,
        _camera,
        _hour_key,
        _hour_path,
        _segment_path,
        _metadata,
        _opts
      ),
      do: :ok

  def retention_candidates(volume_id, camera, cutoff_ms, limit \\ 512)

  def retention_candidates(volume_id, camera, cutoff_ms, limit)
      when is_binary(volume_id) and is_binary(camera) and is_integer(cutoff_ms) do
    FFmpegIngest.actual_index_retention_candidates(volume_id, camera, cutoff_ms, limit)
  end

  def retention_candidates(_volume_id, _camera, _cutoff_ms, _limit), do: []

  def retention_hour_candidates(volume_id, camera, hour_key, cutoff_ms, limit \\ 512)

  def retention_hour_candidates(volume_id, camera, hour_key, cutoff_ms, limit)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) and
             is_integer(cutoff_ms) do
    FFmpegIngest.actual_index_retention_hour_candidates(
      volume_id,
      camera,
      hour_key,
      cutoff_ms,
      limit
    )
  end

  def retention_hour_candidates(_volume_id, _camera, _hour_key, _cutoff_ms, _limit), do: []

  def hour_known?(volume_id, camera, hour_key)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    FFmpegIngest.actual_index_hour_known?(volume_id, camera, hour_key)
  end

  def hour_known?(_volume_id, _camera, _hour_key), do: false

  def mark_delete_queued(volume_id, camera, hour_key, segment_ids, delete_task_id)
      when is_binary(volume_id) and is_binary(camera) and is_binary(hour_key) do
    FFmpegIngest.actual_index_mark_delete_queued(
      volume_id,
      camera,
      hour_key,
      segment_ids,
      delete_task_id
    )
  end

  def mark_delete_queued(_volume_id, _camera, _hour_key, _segment_ids, _delete_task_id), do: 0

  def mark_delete_active(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_active(delete_task_id)

  def mark_delete_done(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_done(delete_task_id)

  def mark_delete_failed(delete_task_id),
    do: FFmpegIngest.actual_index_mark_delete_failed(delete_task_id)

  defp segment_id(segment_path, metadata) do
    metadata
    |> map_get(:segment_id)
    |> case do
      id when is_binary(id) and id != "" -> id
      _other -> Path.basename(segment_path)
    end
  end

  defp unix_ms(metadata) do
    metadata
    |> map_get(:unix_ms)
    |> int_value(0)
  end

  defp duration_ms(metadata) do
    case map_get(metadata, :duration_ms) do
      value when is_integer(value) ->
        max(value, 0)

      _other ->
        metadata
        |> map_get(:duration)
        |> duration_to_ms()
    end
  end

  defp bytes(metadata) do
    metadata
    |> map_get(:bytes)
    |> case do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        metadata
        |> map_get(:payload_bytes)
        |> int_value(0)
    end
  end

  defp duration_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
  defp duration_to_ms(value) when is_float(value) and value > 0, do: round(value * 1_000)
  defp duration_to_ms(_value), do: 0

  defp int_value(value, _default) when is_integer(value), do: value

  defp int_value(value, default) when is_float(value) do
    if value == value and value < 9_000_000_000_000_000_000 and
         value > -9_000_000_000_000_000_000,
       do: round(value),
       else: default
  end

  defp int_value(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> parsed
      _other -> default
    end
  end

  defp int_value(_value, default), do: default

  defp map_get(map, key, default \\ nil)

  defp map_get(map, key, default) when is_map(map) do
    Map.get(map, key, Map.get(map, to_string(key), default))
  end

  defp map_get(_map, _key, default), do: default
end
