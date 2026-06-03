defmodule SesameDvr.Storage.IndexWal.LogicalView do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexWal.Mutation
  alias SesameDvr.Storage.IndexWal.Overlay

  def apply_camera_index(overlay, volume, camera_name, index, opts \\ [])

  def apply_camera_index(
        %Overlay{} = overlay,
        %Volume{} = volume,
        camera_name,
        index,
        opts
      )
      when is_binary(camera_name) and is_map(index) do
    hours =
      index
      |> Map.get(:hours, %{})
      |> drop_deleted_hours(overlay, volume.id, camera_name)
      |> upsert_overlay_hour_summaries(overlay, volume, camera_name, opts)

    index
    |> put_camera_totals(hours)
    |> maybe_put_deleted_hours(overlay, volume.id, camera_name)
    |> Map.put(:index_wal_overlay, true)
    |> maybe_put_updated_at(opts)
  end

  def apply_camera_index(_overlay, _volume, _camera_name, index, _opts), do: index

  def apply_volume_index(overlay, volume, index, opts \\ [])

  def apply_volume_index(%Overlay{} = overlay, %Volume{} = volume, index, opts)
      when is_map(index) do
    cameras =
      index
      |> Map.get(:cameras, %{})
      |> upsert_overlay_camera_summaries(overlay, volume.id, opts)

    index
    |> Map.put(:cameras, cameras)
    |> Map.put(:index_wal_overlay, true)
    |> maybe_put_updated_at(opts)
  end

  def apply_volume_index(_overlay, _volume, index, _opts), do: index

  def apply_hour_index(overlay, volume, index, opts \\ [])

  def apply_hour_index(%Overlay{} = overlay, %Volume{} = volume, index, opts)
      when is_map(index) do
    camera_name = Map.get(index, :camera)
    hour_key = Map.get(index, :hour_key)
    segment_duration = Keyword.get(opts, :segment_duration, 4)

    cond do
      not is_binary(camera_name) or not is_binary(hour_key) ->
        index

      Overlay.hour_deleted?(overlay, volume.id, camera_name, hour_key) ->
        put_hour_segments(index, [], empty_summary())

      true ->
        segments =
          index
          |> Map.get(:segments, [])
          |> List.wrap()
          |> reject_deleted_snapshot_segments(overlay, volume.id, camera_name, hour_key)
          |> merge_overlay_segments(overlay, volume.id, camera_name, hour_key)

        summary =
          Overlay.hour_summary(overlay, volume.id, camera_name, hour_key) ||
            summary_for_segments(hour_key, segments, segment_duration)

        put_hour_segments(index, segments, summary)
    end
  end

  def apply_hour_index(_overlay, _volume, index, _opts), do: index

  defp drop_deleted_hours(hours, overlay, volume_id, camera_name) when is_map(hours) do
    Map.reject(hours, fn {hour_key, _placements} ->
      is_binary(hour_key) and Overlay.hour_deleted?(overlay, volume_id, camera_name, hour_key)
    end)
  end

  defp drop_deleted_hours(_hours, _overlay, _volume_id, _camera_name), do: %{}

  defp upsert_overlay_hour_summaries(hours, overlay, %Volume{} = volume, camera_name, opts) do
    explicit_summaries =
      overlay
      |> Overlay.hour_summaries_for_camera(volume.id, camera_name)
      |> Enum.reject(fn {hour_key, _summary} ->
        Overlay.hour_deleted?(overlay, volume.id, camera_name, hour_key)
      end)

    explicit_hour_keys =
      explicit_summaries |> Enum.map(fn {hour_key, _summary} -> hour_key end) |> MapSet.new()

    hours =
      Enum.reduce(explicit_summaries, hours, fn {hour_key, summary}, acc ->
        Map.put(acc, hour_key, [hour_placement(volume, camera_name, hour_key, summary)])
      end)

    overlay
    |> Overlay.segment_hour_summaries_for_camera(volume.id, camera_name, opts)
    |> Enum.reject(fn {hour_key, _summary} ->
      Overlay.hour_deleted?(overlay, volume.id, camera_name, hour_key)
    end)
    |> Enum.reject(fn {hour_key, _summary} -> MapSet.member?(explicit_hour_keys, hour_key) end)
    |> Enum.reduce(hours, fn {hour_key, summary}, acc ->
      Map.put(
        acc,
        hour_key,
        [
          hour_placement(
            volume,
            camera_name,
            hour_key,
            merge_delta_hour_summary(Map.get(acc, hour_key, []), summary, opts)
          )
        ]
      )
    end)
  end

  defp upsert_overlay_camera_summaries(cameras, overlay, volume_id, opts) when is_map(cameras) do
    case Keyword.get(opts, :index_wal_camera_filter) do
      camera_name when is_binary(camera_name) ->
        upsert_overlay_camera_summary(cameras, overlay, volume_id, camera_name, opts)

      _all_cameras ->
        cameras
        |> upsert_explicit_camera_summaries(overlay, volume_id)
        |> upsert_missing_camera_summaries_from_hours(overlay, volume_id, opts)
    end
  end

  defp upsert_overlay_camera_summaries(_cameras, overlay, volume_id, opts) do
    upsert_overlay_camera_summaries(%{}, overlay, volume_id, opts)
  end

  defp upsert_explicit_camera_summaries(cameras, overlay, volume_id) do
    overlay
    |> Overlay.camera_summaries_for_volume(volume_id)
    |> Enum.reduce(cameras, fn {camera_name, summary}, acc ->
      Map.put(acc, camera_name, normalize_camera_summary(camera_name, summary))
    end)
  end

  defp upsert_overlay_camera_summary(cameras, overlay, volume_id, camera_name, opts) do
    cameras =
      case Overlay.camera_summary(overlay, volume_id, camera_name) do
        summary when is_map(summary) ->
          Map.put(cameras, camera_name, normalize_camera_summary(camera_name, summary))

        _missing ->
          cameras
      end

    if Map.has_key?(cameras, camera_name) do
      cameras
    else
      explicit = Overlay.hour_summaries_for_camera(overlay, volume_id, camera_name)

      explicit_keys =
        explicit |> Enum.map(fn {hour_key, _summary} -> hour_key end) |> MapSet.new()

      derived =
        overlay
        |> Overlay.segment_hour_summaries_for_camera(volume_id, camera_name, opts)
        |> Enum.reject(fn {hour_key, _summary} -> MapSet.member?(explicit_keys, hour_key) end)

      case explicit ++ derived do
        [] ->
          cameras

        hour_summaries ->
          Map.put(
            cameras,
            camera_name,
            camera_summary_from_hour_summaries(
              camera_name,
              Enum.map(hour_summaries, fn {hour_key, summary} ->
                {camera_name, hour_key, summary}
              end)
            )
          )
      end
    end
  end

  defp upsert_missing_camera_summaries_from_hours(cameras, overlay, volume_id, opts) do
    explicit = Overlay.hour_summaries_for_volume(overlay, volume_id)

    explicit_keys =
      explicit
      |> Enum.map(fn {camera_name, hour_key, _summary} -> {camera_name, hour_key} end)
      |> MapSet.new()

    derived =
      overlay
      |> Overlay.segment_hour_summaries_for_volume(volume_id, opts)
      |> Enum.reject(fn {camera_name, hour_key, _summary} ->
        MapSet.member?(explicit_keys, {camera_name, hour_key})
      end)

    (explicit ++ derived)
    |> Enum.group_by(fn {camera_name, _hour_key, _summary} -> camera_name end)
    |> Enum.reduce(cameras, fn {camera_name, hour_summaries}, acc ->
      if Map.has_key?(acc, camera_name) do
        acc
      else
        Map.put(acc, camera_name, camera_summary_from_hour_summaries(camera_name, hour_summaries))
      end
    end)
  end

  defp maybe_put_deleted_hours(index, overlay, volume_id, camera_name) do
    deleted = Overlay.deleted_hour_keys_for_camera(overlay, volume_id, camera_name)

    if deleted == [] do
      index
    else
      Map.put(index, :deleted_hours, deleted)
    end
  end

  defp maybe_put_updated_at(index, opts) do
    if Keyword.get(opts, :index_wal_update_timestamp, false) == true do
      Map.put(index, :updated_at_unix, System.system_time(:second))
    else
      index
    end
  end

  defp normalize_camera_summary(camera_name, summary) when is_map(summary) do
    summary
    |> atomize_summary_keys()
    |> Map.put_new(:camera, camera_name)
    |> drop_nil_values()
  end

  defp normalize_camera_summary(camera_name, _summary), do: %{camera: camera_name}

  defp camera_summary_from_hour_summaries(camera_name, hour_summaries) do
    summaries =
      Enum.map(hour_summaries, fn {_camera_name, _hour_key, summary} ->
        atomize_summary_keys(summary)
      end)

    %{
      camera: camera_name,
      from_unix_ms: summary_bound(summaries, :from_unix_ms, :min),
      to_unix_ms: summary_bound(summaries, :to_unix_ms, :max),
      latest_segment_unix_ms: summary_bound(summaries, :to_unix_ms, :max),
      hour_count: length(summaries),
      segment_count: summary_sum(summaries, :count),
      bytes: summary_sum(summaries, :bytes),
      retention_pending_count: Enum.count(summaries, &(Map.get(&1, :retention_pending) == true)),
      generation: summary_bound(summaries, :generation, :max),
      updated_at_unix: System.system_time(:second)
    }
    |> drop_nil_values()
  end

  defp atomize_summary_keys(summary) when is_map(summary) do
    Enum.reduce(summary, %{}, fn
      {key, value}, acc when is_atom(key) -> Map.put(acc, key, value)
      {"from_unix_ms", value}, acc -> Map.put(acc, :from_unix_ms, value)
      {"to_unix_ms", value}, acc -> Map.put(acc, :to_unix_ms, value)
      {"count", value}, acc -> Map.put(acc, :count, value)
      {"bytes", value}, acc -> Map.put(acc, :bytes, value)
      {"retention_pending", value}, acc -> Map.put(acc, :retention_pending, value)
      {"generation", value}, acc -> Map.put(acc, :generation, value)
      {key, value}, acc when is_binary(key) -> Map.put(acc, key, value)
      {_key, _value}, acc -> acc
    end)
  end

  defp atomize_summary_keys(_summary), do: %{}

  defp merge_delta_hour_summary(existing_placements, delta_summary, opts) do
    case summary_from_placements(existing_placements) do
      nil ->
        delta_summary

      existing_summary ->
        segment_duration = Keyword.get(opts, :segment_duration, 4)

        %{
          count: summary_count(existing_summary) + summary_count(delta_summary),
          from_unix_ms:
            min_optional(
              Map.get(existing_summary, :from_unix_ms),
              Map.get(delta_summary, :from_unix_ms)
            ),
          to_unix_ms:
            max_optional(
              Map.get(existing_summary, :to_unix_ms),
              Map.get(delta_summary, :to_unix_ms)
            ),
          ranges:
            merge_summary_ranges(
              Map.get(existing_summary, :ranges, []),
              Map.get(delta_summary, :ranges, []),
              segment_duration
            ),
          bytes: summary_bytes(existing_summary) + summary_bytes(delta_summary),
          generation:
            max_optional(
              Map.get(existing_summary, :generation),
              Map.get(delta_summary, :generation)
            ),
          metadata: Map.get(delta_summary, :metadata, %{})
        }
        |> drop_nil_values()
    end
  end

  defp summary_from_placements([]), do: nil
  defp summary_from_placements(nil), do: nil

  defp summary_from_placements(placements) when is_list(placements) do
    placements
    |> Enum.map(&summary_from_placement/1)
    |> Enum.reject(&is_nil/1)
    |> combine_hour_summaries()
  end

  defp summary_from_placement(placement) when is_map(placement) do
    summary = atomize_summary_keys(Map.get(placement, :summary, %{}))

    %{
      count: Map.get(summary, :count) || Map.get(placement, :segment_count),
      from_unix_ms: Map.get(summary, :from_unix_ms) || Map.get(placement, :from_unix_ms),
      to_unix_ms: Map.get(summary, :to_unix_ms) || Map.get(placement, :to_unix_ms),
      ranges: Map.get(summary, :ranges) || Map.get(placement, :ranges, []),
      bytes: Map.get(summary, :bytes) || Map.get(placement, :bytes),
      generation: Map.get(placement, :generation)
    }
    |> drop_nil_values()
  end

  defp summary_from_placement(_placement), do: nil

  defp combine_hour_summaries([]), do: nil

  defp combine_hour_summaries([first | rest]) do
    Enum.reduce(rest, first, fn summary, acc ->
      %{
        count: summary_count(acc) + summary_count(summary),
        from_unix_ms: min_optional(Map.get(acc, :from_unix_ms), Map.get(summary, :from_unix_ms)),
        to_unix_ms: max_optional(Map.get(acc, :to_unix_ms), Map.get(summary, :to_unix_ms)),
        ranges: (Map.get(acc, :ranges, []) || []) ++ (Map.get(summary, :ranges, []) || []),
        bytes: summary_bytes(acc) + summary_bytes(summary),
        generation: max_optional(Map.get(acc, :generation), Map.get(summary, :generation))
      }
      |> drop_nil_values()
    end)
  end

  defp summary_count(summary) do
    case Map.get(summary, :count) do
      count when is_integer(count) and count > 0 -> count
      _missing -> 0
    end
  end

  defp summary_bytes(summary) do
    case Map.get(summary, :bytes) do
      bytes when is_integer(bytes) and bytes > 0 -> bytes
      _missing -> 0
    end
  end

  defp min_optional(nil, right), do: right
  defp min_optional(left, nil), do: left
  defp min_optional(left, right) when is_integer(left) and is_integer(right), do: min(left, right)
  defp min_optional(_left, right), do: right

  defp max_optional(nil, right), do: right
  defp max_optional(left, nil), do: left
  defp max_optional(left, right) when is_integer(left) and is_integer(right), do: max(left, right)
  defp max_optional(_left, right), do: right

  defp merge_summary_ranges(nil, right, _segment_duration), do: List.wrap(right)
  defp merge_summary_ranges(left, nil, _segment_duration), do: List.wrap(left)
  defp merge_summary_ranges([], right, _segment_duration), do: List.wrap(right)
  defp merge_summary_ranges(left, [], _segment_duration), do: List.wrap(left)

  defp merge_summary_ranges(left, right, segment_duration)
       when is_list(left) and is_list(right) do
    RangeBuilder.merge(left, right, segment_duration) || []
  end

  defp merge_summary_ranges(_left, right, _segment_duration), do: List.wrap(right)

  defp summary_sum(summaries, key) do
    Enum.reduce(summaries, 0, fn summary, acc ->
      case Map.get(summary, key) do
        value when is_integer(value) and value > 0 -> acc + value
        _missing -> acc
      end
    end)
  end

  defp summary_bound(summaries, key, direction) do
    values =
      summaries
      |> Enum.map(&Map.get(&1, key))
      |> Enum.filter(&is_integer/1)

    case {direction, values} do
      {_direction, []} -> nil
      {:min, values} -> Enum.min(values)
      {:max, values} -> Enum.max(values)
    end
  end

  defp hour_placement(%Volume{} = volume, camera_name, hour_key, summary) do
    hour_path = hour_path(volume, camera_name, hour_key, summary)

    %{
      hour_key: hour_key,
      hour_path: Path.relative_to(hour_path, volume.root),
      index_file:
        HourIndex.filename(hour_index_writer_id: HourIndex.writer_id_for_volume(volume)),
      from_unix_ms: Map.get(summary, :from_unix_ms),
      to_unix_ms: Map.get(summary, :to_unix_ms),
      segment_count: Map.get(summary, :count, 0),
      bytes: Map.get(summary, :bytes, 0),
      ranges: Map.get(summary, :ranges, []),
      latest_segment_unix_ms: Map.get(summary, :to_unix_ms),
      generation: Map.get(summary, :generation),
      status: :online,
      retention_pending: Map.get(summary, :retention_pending, false),
      summary: Map.drop(summary, [:generation, :metadata])
    }
    |> drop_nil_values()
  end

  defp hour_path(%Volume{} = volume, camera_name, hour_key, summary) do
    case get_in(summary, [:metadata, :hour_path]) || get_in(summary, [:metadata, "hour_path"]) do
      path when is_binary(path) -> path
      _missing -> Path.join([volume.root, "segments", camera_name, hour_key])
    end
  end

  defp reject_deleted_snapshot_segments(segments, overlay, volume_id, camera_name, hour_key) do
    Enum.reject(segments, fn segment ->
      filename = Map.get(segment, :filename) || Map.get(segment, "filename")

      is_binary(filename) and
        Overlay.segment_deleted?(overlay, volume_id, camera_name, hour_key, filename)
    end)
  end

  defp merge_overlay_segments(segments, overlay, volume_id, camera_name, hour_key) do
    overlay_segments =
      overlay
      |> Overlay.visible_segments(volume_id, camera_name, hour_key)
      |> Enum.map(&normalize_segment_mutation/1)
      |> Enum.reject(&is_nil/1)

    (segments ++ overlay_segments)
    |> Enum.reduce(%{}, fn segment, acc ->
      case Map.get(segment, :filename) do
        filename when is_binary(filename) -> Map.put(acc, filename, segment)
        _missing -> acc
      end
    end)
    |> Map.values()
    |> Enum.sort_by(&segment_sort_key/1)
  end

  defp normalize_segment_mutation(%Mutation{} = mutation) do
    mutation.segment
    |> Map.put_new(:filename, mutation.filename)
    |> Map.put_new(:unix_ms, mutation.unix_ms)
    |> Map.put_new(:unix, div(mutation.unix_ms, 1_000))
  end

  defp normalize_segment_mutation(_mutation), do: nil

  defp put_hour_segments(index, segments, summary) do
    index
    |> Map.put(:segments, segments)
    |> Map.put(:summary, summary)
    |> Map.put(:index_wal_overlay, true)
  end

  defp put_camera_totals(index, hours) do
    totals = hour_totals(hours)

    index
    |> Map.put(:hour_count, totals.hours)
    |> Map.put(:segment_count, totals.segments)
    |> Map.put(:bytes, totals.bytes)
    |> Map.put(:from_unix_ms, hours_from_unix_ms(hours))
    |> Map.put(:to_unix_ms, hours_to_unix_ms(hours))
    |> Map.put(:latest_segment_unix_ms, hours_latest_segment_unix_ms(hours))
    |> Map.put(:hours, hours)
  end

  defp hour_totals(hours) when is_map(hours) do
    hours
    |> Map.values()
    |> List.flatten()
    |> Enum.reduce(%{hours: 0, segments: 0, bytes: 0}, fn placement, acc ->
      %{
        hours: acc.hours + 1,
        segments: acc.segments + (Map.get(placement, :segment_count) || 0),
        bytes: acc.bytes + (Map.get(placement, :bytes) || 0)
      }
    end)
  end

  defp hours_from_unix_ms(hours), do: hours_bound(hours, :from_unix_ms, :min)
  defp hours_to_unix_ms(hours), do: hours_bound(hours, :to_unix_ms, :max)
  defp hours_latest_segment_unix_ms(hours), do: hours_bound(hours, :latest_segment_unix_ms, :max)

  defp hours_bound(hours, key, direction) when is_map(hours) do
    values =
      hours
      |> Map.values()
      |> List.flatten()
      |> Enum.map(&Map.get(&1, key))
      |> Enum.filter(&is_integer/1)

    case {direction, values} do
      {_direction, []} -> nil
      {:min, values} -> Enum.min(values)
      {:max, values} -> Enum.max(values)
    end
  end

  defp summary_for_segments(_hour_key, [], _segment_duration), do: empty_summary()

  defp summary_for_segments(hour_key, segments, segment_duration) do
    entries = Enum.map(segments, &segment_to_entry(hour_key, &1))
    ranges = RangeBuilder.from_entries(entries, segment_duration)

    %{
      count: length(segments),
      from_unix_ms: segments |> List.first() |> Map.get(:unix_ms),
      to_unix_ms: segments |> List.last() |> Map.get(:unix_ms),
      ranges: ranges,
      bytes: segments_bytes(segments)
    }
  end

  defp empty_summary, do: %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}

  defp segment_to_entry(hour_key, segment) do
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

  defp segment_sort_key(segment) do
    {Map.get(segment, :unix_ms, Map.get(segment, :unix, 0) * 1_000), Map.get(segment, :filename)}
  end

  defp drop_nil_values(map) do
    Map.reject(map, fn {_key, value} -> is_nil(value) end)
  end
end
