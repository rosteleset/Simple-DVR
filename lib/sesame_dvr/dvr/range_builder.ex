defmodule SesameDvr.DVR.RangeBuilder do
  @moduledoc false

  alias SesameDvr.FallbackJournal

  def from_entries([], _segment_duration), do: nil

  def from_entries(entries, segment_duration) do
    case SesameDvr.Native.SegmentIndex.ranges_from_entries(entries, segment_duration) do
      {:ok, ranges} ->
        ranges

      :error ->
        log_segment_index_fallback(
          :segment_index_ranges_elixir_fallback,
          entries,
          segment_duration
        )

        ranges_from_entries_fallback(entries, segment_duration)
    end
  end

  defp ranges_from_entries_fallback(entries, segment_duration) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      from_entries_elixir(entries, segment_duration)
    else
      raise "SegmentIndex native ranges unavailable in protected runtime"
    end
  end

  defp from_entries_elixir(entries, segment_duration) do
    entries = with_inferred_durations(entries, segment_duration)

    {ranges, current_start, current_end} =
      Enum.reduce(entries, {[], nil, nil}, fn entry, {ranges, current_start, current_end} ->
        entry_start = entry.unix
        entry_end = entry_start + entry.duration

        cond do
          is_nil(current_start) ->
            {ranges, entry_start, entry_end}

          continuous?(current_end, entry_start, entry.duration, segment_duration) ->
            {ranges, current_start, max(current_end, entry_end)}

          true ->
            next_range = %{from: current_start, duration: current_end - current_start}
            {[next_range | ranges], entry_start, entry_end}
        end
      end)

    last_range = %{from: current_start, duration: current_end - current_start}

    Enum.reverse([last_range | ranges])
  end

  def merge(nil, ranges, _segment_duration), do: ranges
  def merge(ranges, nil, _segment_duration), do: ranges
  def merge(ranges, [], _segment_duration), do: ranges

  def merge(base_ranges, [first_recent | tail_recent], segment_duration) do
    {leading_ranges, [last_base]} = Enum.split(base_ranges, length(base_ranges) - 1)
    last_base_end = last_base.from + last_base.duration

    if continuous?(last_base_end, first_recent.from, first_recent.duration, segment_duration) do
      merged_last = %{
        from: last_base.from,
        duration: max(last_base_end, first_recent.from + first_recent.duration) - last_base.from
      }

      leading_ranges ++ [merged_last | tail_recent]
    else
      base_ranges ++ [first_recent | tail_recent]
    end
  end

  def with_inferred_durations(entries, segment_duration) do
    case SesameDvr.Native.SegmentIndex.infer_entry_durations(entries, segment_duration) do
      {:ok, durations} when length(durations) == length(entries) ->
        put_inferred_durations(entries, durations)

      :error ->
        log_segment_index_fallback(
          :segment_index_duration_inference_elixir_fallback,
          entries,
          segment_duration
        )

        with_inferred_durations_fallback(entries, segment_duration)

      _other ->
        log_segment_index_fallback(
          :segment_index_duration_inference_elixir_fallback,
          entries,
          segment_duration,
          :bad_native_result
        )

        with_inferred_durations_fallback(entries, segment_duration)
    end
  end

  defp with_inferred_durations_fallback(entries, segment_duration) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      with_inferred_durations_elixir(entries, segment_duration)
    else
      raise "SegmentIndex native duration inference unavailable in protected runtime"
    end
  end

  defp put_inferred_durations(entries, durations) do
    entries
    |> Enum.zip(durations)
    |> Enum.map(fn {entry, duration} ->
      if exact_duration?(entry), do: entry, else: Map.put(entry, :duration, duration)
    end)
  end

  defp with_inferred_durations_elixir(entries, segment_duration) do
    expected_duration = expected_duration(entries, segment_duration)
    next_entries = Enum.drop(entries, 1) ++ [nil]

    entries
    |> Enum.zip(next_entries)
    |> Enum.map(fn {entry, next_entry} ->
      duration =
        cond do
          exact_duration?(entry) ->
            entry.duration

          match?(%{unix: _next_unix}, next_entry) ->
            %{unix: next_unix} = next_entry
            delta = next_unix - entry.unix

            if normal_delta?(delta, expected_duration) do
              delta
            else
              expected_duration
            end

          true ->
            Map.get(entry, :duration, expected_duration)
        end

      Map.put(entry, :duration, duration)
    end)
  end

  defp expected_duration(entries, segment_duration) do
    fallback = max(segment_duration, 1)
    max_candidate = max(fallback * 6, 30)

    candidates =
      entries
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.flat_map(fn
        [%{unix: left}, %{unix: right}] ->
          delta = right - left

          if delta > 0 and delta <= max_candidate do
            [delta]
          else
            []
          end

        _other ->
          []
      end)
      |> Enum.sort()

    case candidates do
      [_single] ->
        fallback

      [_first | _rest] ->
        max(fallback, Enum.at(candidates, div(length(candidates) - 1, 4)))

      [] ->
        fallback
    end
  end

  defp normal_delta?(delta, expected_duration) do
    delta > 0 and delta <= expected_duration * 1.5
  end

  defp exact_duration?(%{duration: duration}) when is_float(duration) and duration > 0, do: true
  defp exact_duration?(_entry), do: false

  defp continuous?(current_end, next_start, next_duration, segment_duration) do
    allowed_gap = max(max(next_duration, segment_duration) * 0.5, 2)
    next_start - current_end <= allowed_gap
  end

  defp log_segment_index_fallback(event, entries, segment_duration, reason \\ :native_error) do
    FallbackJournal.record(
      event,
      "SegmentIndex native fallback: #{event}",
      %{
        reason: reason,
        entriesCount: length(entries),
        segmentDuration: segment_duration,
        component: "segment_index"
      },
      key: {__MODULE__, event}
    )
  end
end
