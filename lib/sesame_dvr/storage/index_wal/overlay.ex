defmodule SesameDvr.Storage.IndexWal.Overlay do
  @moduledoc false

  import Kernel, except: [apply: 2]

  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.Storage.IndexWal.Mutation

  defstruct applied_ids: MapSet.new(),
            segments: %{},
            segment_keys_by_hour: %{},
            segment_hour_keys_by_camera: %{},
            segment_camera_hour_keys_by_volume: %{},
            segment_tombstones: %{},
            hour_tombstones: %{},
            hour_tombstone_keys_by_camera: %{},
            hour_summaries: %{},
            hour_summary_keys_by_camera: %{},
            hour_summary_keys_by_volume: %{},
            camera_summaries: %{},
            camera_summary_keys_by_volume: %{},
            stats: %{
              applied: 0,
              skipped_duplicates: 0
            }

  def new, do: %__MODULE__{}

  def from_mutations(mutations) when is_list(mutations) do
    Enum.reduce(mutations, new(), &apply(&2, &1))
  end

  def heap_bytes(%__MODULE__{} = overlay),
    do: term_words(overlay) * :erlang.system_info(:wordsize)

  def stats(%__MODULE__{} = overlay, opts \\ []) do
    top_limit = option_int(opts, :top_limit, 0)
    include_heap? = Keyword.get(opts, :include_heap?, true)
    include_key_counts? = Keyword.get(opts, :include_key_counts?, top_limit > 0)
    hour_counts = if include_key_counts?, do: hour_key_counts(overlay), else: nil
    camera_counts = if include_key_counts?, do: camera_key_counts(overlay, hour_counts), else: nil
    heap_words = if include_heap?, do: term_words(overlay), else: 0

    %{
      appliedIds: MapSet.size(overlay.applied_ids),
      segments: map_size(overlay.segments),
      segmentTombstones: map_size(overlay.segment_tombstones),
      hourTombstones: map_size(overlay.hour_tombstones),
      hourSummaries: map_size(overlay.hour_summaries),
      cameraSummaries: map_size(overlay.camera_summaries),
      totalEntries: total_entries(overlay),
      hourKeys: stats_hour_keys(overlay, hour_counts),
      cameraKeys: stats_camera_keys(overlay, camera_counts),
      heapWords: heap_words,
      heapBytes: heap_words * :erlang.system_info(:wordsize),
      mutationStats: overlay.stats,
      topHourKeys: top_counters(hour_counts, top_limit, &hour_counter_payload/2),
      topCameraKeys: top_counters(camera_counts, top_limit, &camera_counter_payload/2)
    }
  end

  def apply(%__MODULE__{} = overlay, attrs) do
    mutation = Mutation.normalize!(attrs)

    if MapSet.member?(overlay.applied_ids, mutation.id) do
      update_stats(overlay, :skipped_duplicates, 1)
    else
      overlay
      |> remember_id(mutation.id)
      |> apply_mutation(mutation)
      |> update_stats(:applied, 1)
    end
  end

  def visible_segments(overlay, volume_id, camera_name, hour_key, opts \\ [])

  def visible_segments(%__MODULE__{} = overlay, volume_id, camera_name, hour_key, opts) do
    hour_tuple = hour_key_tuple(volume_id, camera_name, hour_key)
    hour_generation = Map.get(overlay.hour_tombstones, hour_tuple, -1)
    namespace = Keyword.get(opts, :namespace, :archive)

    overlay.segment_keys_by_hour
    |> Map.get({namespace, volume_id, camera_name, hour_key}, MapSet.new())
    |> Enum.flat_map(fn
      segment_key ->
        case Map.get(overlay.segments, segment_key) do
          %{generation: generation, mutation: mutation} ->
            segment_generation = Map.get(overlay.segment_tombstones, segment_key, -1)

            if generation > hour_generation and generation > segment_generation do
              [mutation]
            else
              []
            end

          _missing ->
            []
        end
    end)
    |> Enum.sort_by(fn mutation -> {mutation.unix_ms, mutation.filename} end)
  end

  def visible_segments(_overlay, _volume_id, _camera_name, _hour_key, _opts), do: []

  def hour_deleted?(%__MODULE__{} = overlay, volume_id, camera_name, hour_key) do
    Map.has_key?(overlay.hour_tombstones, hour_key_tuple(volume_id, camera_name, hour_key))
  end

  def hour_summary(%__MODULE__{} = overlay, volume_id, camera_name, hour_key) do
    key = hour_key_tuple(volume_id, camera_name, hour_key)
    summary = Map.get(overlay.hour_summaries, key)
    deleted_generation = Map.get(overlay.hour_tombstones, key, -1)

    case summary do
      %{generation: generation, summary: value} when generation > deleted_generation -> value
      _hidden_or_missing -> nil
    end
  end

  def hour_summaries_for_camera(%__MODULE__{} = overlay, volume_id, camera_name) do
    overlay.hour_summary_keys_by_camera
    |> Map.get({volume_id, camera_name}, MapSet.new())
    |> Enum.flat_map(fn
      hour_key ->
        visible_hour_summary_entry(overlay, volume_id, camera_name, hour_key)
    end)
    |> Enum.sort_by(fn {hour_key, _summary} -> hour_key end)
  end

  def hour_summaries_for_volume(%__MODULE__{} = overlay, volume_id) do
    overlay.hour_summary_keys_by_volume
    |> Map.get(volume_id, MapSet.new())
    |> Enum.flat_map(fn
      {camera_name, hour_key} ->
        case visible_hour_summary_entry(overlay, volume_id, camera_name, hour_key) do
          [{^hour_key, summary}] -> [{camera_name, hour_key, summary}]
          [] -> []
        end
    end)
    |> Enum.sort_by(fn {camera_name, hour_key, _summary} -> {camera_name, hour_key} end)
  end

  def segment_hour_summaries_for_camera(
        %__MODULE__{} = overlay,
        volume_id,
        camera_name,
        opts \\ []
      ) do
    overlay
    |> visible_segment_hour_keys(volume_id, camera_name, opts)
    |> Enum.map(fn hour_key ->
      {hour_key, segment_hour_summary(overlay, volume_id, camera_name, hour_key, opts)}
    end)
    |> Enum.reject(fn {_hour_key, summary} -> is_nil(summary) end)
  end

  def segment_hour_summaries_for_volume(%__MODULE__{} = overlay, volume_id, opts \\ []) do
    overlay
    |> visible_segment_camera_hour_keys(volume_id, opts)
    |> Enum.map(fn {camera_name, hour_key} ->
      {camera_name, hour_key,
       segment_hour_summary(overlay, volume_id, camera_name, hour_key, opts)}
    end)
    |> Enum.reject(fn {_camera_name, _hour_key, summary} -> is_nil(summary) end)
  end

  def deleted_hour_keys_for_camera(%__MODULE__{} = overlay, volume_id, camera_name) do
    overlay.hour_tombstone_keys_by_camera
    |> Map.get({volume_id, camera_name}, MapSet.new())
    |> Enum.to_list()
    |> Enum.sort()
  end

  def segment_deleted?(overlay, volume_id, camera_name, hour_key, filename, opts \\ [])

  def segment_deleted?(%__MODULE__{} = overlay, volume_id, camera_name, hour_key, filename, opts) do
    namespace = Keyword.get(opts, :namespace, :archive)

    Map.has_key?(
      overlay.segment_tombstones,
      {namespace, volume_id, camera_name, hour_key, filename}
    )
  end

  def segment_deleted?(_overlay, _volume_id, _camera_name, _hour_key, _filename, _opts), do: false

  def camera_summary(%__MODULE__{} = overlay, volume_id, camera_name) do
    overlay.camera_summaries
    |> Map.get({volume_id, camera_name})
    |> case do
      %{summary: value} -> value
      _missing -> nil
    end
  end

  def camera_summaries_for_volume(%__MODULE__{} = overlay, volume_id) do
    overlay.camera_summary_keys_by_volume
    |> Map.get(volume_id, MapSet.new())
    |> Enum.flat_map(fn
      camera_name ->
        case camera_summary(overlay, volume_id, camera_name) do
          summary when is_map(summary) -> [{camera_name, summary}]
          _missing -> []
        end
    end)
    |> Enum.sort_by(fn {camera_name, _summary} -> camera_name end)
  end

  defp apply_mutation(overlay, %Mutation{type: :segment_added} = mutation) do
    put_segment(overlay, mutation)
  end

  defp apply_mutation(overlay, %Mutation{type: type} = mutation)
       when type in [
              :segment_deleted,
              :preview_deleted,
              :timelapse_segment_deleted
            ] do
    put_max_generation(overlay, [:segment_tombstones, segment_key(mutation)], mutation.generation)
  end

  defp apply_mutation(overlay, %Mutation{type: :hour_deleted} = mutation) do
    key = hour_key(mutation)

    overlay
    |> put_max_generation([:hour_tombstones, key], mutation.generation)
    |> index_hour_tombstone_key(key)
  end

  defp apply_mutation(overlay, %Mutation{type: :hour_summary_upsert} = mutation) do
    key = hour_key(mutation)

    overlay
    |> put_in([Access.key(:hour_summaries), key], %{
      generation: mutation.generation,
      summary: mutation.summary,
      metadata: mutation.metadata
    })
    |> index_hour_summary_key(key)
  end

  defp apply_mutation(overlay, %Mutation{type: :camera_summary_upsert} = mutation) do
    key = {mutation.volume_id, mutation.camera_name}

    overlay
    |> put_in([Access.key(:camera_summaries), key], %{
      generation: mutation.generation,
      summary: mutation.summary
    })
    |> index_camera_summary_key(key)
  end

  defp apply_mutation(overlay, %Mutation{type: type} = mutation)
       when type in [:preview_added, :timelapse_segment_added] do
    put_segment(overlay, mutation)
  end

  defp visible_hour_summary_entry(overlay, volume_id, camera_name, hour_key) do
    key = {volume_id, camera_name, hour_key}
    summary = Map.get(overlay.hour_summaries, key)
    deleted_generation = Map.get(overlay.hour_tombstones, key, -1)

    case summary do
      %{generation: generation, summary: value} = entry when generation > deleted_generation ->
        value =
          value
          |> Map.put(:generation, generation)
          |> Map.put(:metadata, Map.get(entry, :metadata, %{}))

        [{hour_key, value}]

      _hidden_or_missing ->
        []
    end
  end

  defp put_segment(%__MODULE__{} = overlay, %Mutation{} = mutation) do
    key = segment_key(mutation)

    overlay
    |> put_in([Access.key(:segments), key], %{
      generation: mutation.generation,
      mutation: mutation
    })
    |> index_segment_key(key)
  end

  defp index_segment_key(
         %__MODULE__{} = overlay,
         {namespace, volume_id, camera_name, hour_key, _filename} = key
       ) do
    %{
      overlay
      | segment_keys_by_hour:
          mapset_put(
            overlay.segment_keys_by_hour,
            {namespace, volume_id, camera_name, hour_key},
            key
          ),
        segment_hour_keys_by_camera:
          mapset_put(
            overlay.segment_hour_keys_by_camera,
            {namespace, volume_id, camera_name},
            hour_key
          ),
        segment_camera_hour_keys_by_volume:
          mapset_put(
            overlay.segment_camera_hour_keys_by_volume,
            {namespace, volume_id},
            {camera_name, hour_key}
          )
    }
  end

  defp index_hour_tombstone_key(%__MODULE__{} = overlay, {volume_id, camera_name, hour_key}) do
    %{
      overlay
      | hour_tombstone_keys_by_camera:
          mapset_put(overlay.hour_tombstone_keys_by_camera, {volume_id, camera_name}, hour_key)
    }
  end

  defp index_hour_summary_key(%__MODULE__{} = overlay, {volume_id, camera_name, hour_key}) do
    %{
      overlay
      | hour_summary_keys_by_camera:
          mapset_put(overlay.hour_summary_keys_by_camera, {volume_id, camera_name}, hour_key),
        hour_summary_keys_by_volume:
          mapset_put(overlay.hour_summary_keys_by_volume, volume_id, {camera_name, hour_key})
    }
  end

  defp index_camera_summary_key(%__MODULE__{} = overlay, {volume_id, camera_name}) do
    %{
      overlay
      | camera_summary_keys_by_volume:
          mapset_put(overlay.camera_summary_keys_by_volume, volume_id, camera_name)
    }
  end

  defp mapset_put(map, key, value) do
    Map.update(map, key, MapSet.new([value]), &MapSet.put(&1, value))
  end

  defp remember_id(overlay, id) do
    %{overlay | applied_ids: MapSet.put(overlay.applied_ids, id)}
  end

  defp update_stats(overlay, key, value) do
    %{overlay | stats: Map.update(overlay.stats, key, value, &(&1 + value))}
  end

  defp put_max_generation(overlay, path, generation) do
    [field, key] = path
    values = Map.fetch!(overlay, field)
    current = Map.get(values, key, -1)
    Map.put(overlay, field, Map.put(values, key, max(current, generation)))
  end

  defp segment_key(%Mutation{} = mutation) do
    {
      segment_namespace(mutation.type),
      mutation.volume_id,
      mutation.camera_name,
      mutation.hour_key,
      mutation.filename
    }
  end

  defp segment_namespace(type) when type in [:segment_added, :segment_deleted], do: :archive
  defp segment_namespace(type) when type in [:preview_added, :preview_deleted], do: :preview

  defp segment_namespace(type)
       when type in [:timelapse_segment_added, :timelapse_segment_deleted],
       do: :timelapse

  defp segment_namespace(_type), do: :archive

  defp hour_key(%Mutation{} = mutation) do
    hour_key_tuple(mutation.volume_id, mutation.camera_name, mutation.hour_key)
  end

  defp hour_key_tuple(volume_id, camera_name, hour_key), do: {volume_id, camera_name, hour_key}

  defp total_entries(%__MODULE__{} = overlay) do
    map_size(overlay.segments) +
      map_size(overlay.segment_tombstones) +
      map_size(overlay.hour_tombstones) +
      map_size(overlay.hour_summaries) +
      map_size(overlay.camera_summaries)
  end

  defp visible_segment_hour_keys(%__MODULE__{} = overlay, volume_id, camera_name, opts) do
    namespace = Keyword.get(opts, :namespace, :archive)

    overlay.segments
    |> Enum.flat_map(fn
      {{^namespace, ^volume_id, ^camera_name, hour_key, _filename}, _entry} -> [hour_key]
      _other -> []
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp visible_segment_camera_hour_keys(%__MODULE__{} = overlay, volume_id, opts) do
    namespace = Keyword.get(opts, :namespace, :archive)

    overlay.segments
    |> Enum.flat_map(fn
      {{^namespace, ^volume_id, camera_name, hour_key, _filename}, _entry} ->
        [{camera_name, hour_key}]

      _other ->
        []
    end)
    |> Enum.uniq()
    |> Enum.sort()
  end

  defp segment_hour_summary(%__MODULE__{} = overlay, volume_id, camera_name, hour_key, opts) do
    segments =
      overlay
      |> visible_segments(volume_id, camera_name, hour_key, opts)
      |> Enum.map(&segment_summary_attrs/1)
      |> Enum.reject(&is_nil/1)

    case segments do
      [] ->
        nil

      segments ->
        segment_duration = Keyword.get(opts, :segment_duration, 4)
        entries = Enum.map(segments, &segment_summary_entry(hour_key, &1))

        %{
          count: length(segments),
          from_unix_ms: segments |> List.first() |> Map.get(:unix_ms),
          to_unix_ms: segments |> List.last() |> Map.get(:unix_ms),
          ranges: RangeBuilder.from_entries(entries, segment_duration) || [],
          bytes: segments_bytes(segments),
          generation: max_segment_generation(segments),
          metadata: segment_summary_metadata(segments)
        }
        |> drop_nil_values()
    end
  end

  defp segment_summary_attrs(%Mutation{} = mutation) do
    mutation.segment
    |> Map.put_new(:filename, mutation.filename)
    |> Map.put_new(:unix_ms, mutation.unix_ms)
    |> Map.put_new(:unix, div(mutation.unix_ms, 1_000))
    |> Map.put(:generation, mutation.generation)
    |> Map.put(:metadata, mutation.metadata)
  end

  defp segment_summary_attrs(_mutation), do: nil

  defp segment_summary_entry(hour_key, segment) do
    %{
      relative: Path.join(hour_key, segment.filename),
      unix: segment.unix,
      unix_ms: Map.get(segment, :unix_ms),
      hour_key: hour_key,
      duration: Map.get(segment, :duration),
      layout: Map.get(segment, :layout),
      init_byterange: Map.get(segment, :init_byterange),
      segment_byterange: Map.get(segment, :segment_byterange),
      init_signature: Map.get(segment, :init_signature),
      base_decode_time: Map.get(segment, :base_decode_time)
    }
    |> drop_nil_values()
  end

  defp segments_bytes(segments) when is_list(segments) do
    Enum.reduce(segments, 0, fn segment, acc ->
      case Map.get(segment, :size) do
        size when is_integer(size) and size > 0 -> acc + size
        _missing -> acc
      end
    end)
  end

  def segment_camera_hour_keys_for_volume(%__MODULE__{} = overlay, volume_id, opts \\ []) do
    visible_segment_camera_hour_keys(overlay, volume_id, opts)
  end

  defp max_segment_generation(segments) do
    segments
    |> Enum.map(&Map.get(&1, :generation))
    |> Enum.filter(&is_integer/1)
    |> Enum.max(fn -> 0 end)
  end

  defp segment_summary_metadata(segments) do
    segments
    |> List.last()
    |> case do
      %{metadata: metadata} when is_map(metadata) -> metadata
      _missing -> %{}
    end
  end

  defp hour_key_counts(%__MODULE__{} = overlay) do
    %{}
    |> count_hour_map(overlay.segments, :segments, fn {_namespace, volume_id, camera_name,
                                                       hour_key, _filename} ->
      {volume_id, camera_name, hour_key}
    end)
    |> count_hour_map(overlay.segment_tombstones, :segmentTombstones, fn {_namespace, volume_id,
                                                                          camera_name, hour_key,
                                                                          _filename} ->
      {volume_id, camera_name, hour_key}
    end)
    |> count_hour_map(overlay.hour_tombstones, :hourTombstones, fn key -> key end)
    |> count_hour_map(overlay.hour_summaries, :hourSummaries, fn key -> key end)
  end

  defp camera_key_counts(%__MODULE__{} = overlay, hour_counts) do
    hour_counts
    |> Enum.reduce(%{}, fn {{volume_id, camera_name, _hour_key}, counts}, acc ->
      increment_counts(acc, {volume_id, camera_name}, counts)
    end)
    |> count_hour_map(overlay.camera_summaries, :cameraSummaries, fn key -> key end)
  end

  defp count_hour_map(acc, values, field, key_fun) when is_map(values) do
    Enum.reduce(values, acc, fn {key, _value}, acc ->
      increment_count(acc, key_fun.(key), field)
    end)
  end

  defp increment_count(acc, key, field) do
    increment_counts(acc, key, %{field => 1})
  end

  defp increment_counts(acc, key, counts) do
    Map.update(acc, key, counts, fn current ->
      Enum.reduce(counts, current, fn {field, value}, current ->
        Map.update(current, field, value, &(&1 + value))
      end)
    end)
  end

  defp stats_hour_keys(_overlay, counts) when is_map(counts), do: map_size(counts)

  defp stats_hour_keys(%__MODULE__{} = overlay, _counts) do
    max(
      map_size(overlay.segment_keys_by_hour),
      max(map_size(overlay.hour_tombstones), map_size(overlay.hour_summaries))
    )
  end

  defp stats_camera_keys(_overlay, counts) when is_map(counts), do: map_size(counts)

  defp stats_camera_keys(%__MODULE__{} = overlay, _counts) do
    max(
      map_size(overlay.segment_hour_keys_by_camera),
      max(
        map_size(overlay.hour_tombstone_keys_by_camera),
        map_size(overlay.hour_summary_keys_by_camera)
      )
    )
  end

  defp top_counters(_counts, 0, _payload_fun), do: []
  defp top_counters(nil, _limit, _payload_fun), do: []

  defp top_counters(counts, limit, payload_fun) do
    counts
    |> Enum.sort_by(fn {key, counts} -> {-counter_total(counts), key} end)
    |> Enum.take(limit)
    |> Enum.map(fn {key, counts} -> payload_fun.(key, counts) end)
  end

  defp hour_counter_payload({volume_id, camera_name, hour_key}, counts) do
    counts
    |> counter_payload()
    |> Map.merge(%{volumeId: volume_id, cameraName: camera_name, hourKey: hour_key})
  end

  defp camera_counter_payload({volume_id, camera_name}, counts) do
    counts
    |> counter_payload()
    |> Map.merge(%{volumeId: volume_id, cameraName: camera_name})
  end

  defp counter_payload(counts) do
    %{
      total: counter_total(counts),
      segments: Map.get(counts, :segments, 0),
      segmentTombstones: Map.get(counts, :segmentTombstones, 0),
      hourTombstones: Map.get(counts, :hourTombstones, 0),
      hourSummaries: Map.get(counts, :hourSummaries, 0),
      cameraSummaries: Map.get(counts, :cameraSummaries, 0)
    }
  end

  defp counter_total(counts) do
    Enum.reduce(counts, 0, fn {_field, value}, acc -> acc + value end)
  end

  defp term_words(term) do
    :erts_debug.size(term)
  rescue
    _error -> 0
  end

  defp option_int(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value >= 0 -> value
      _other -> default
    end
  end

  defp drop_nil_values(map) when is_map(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
