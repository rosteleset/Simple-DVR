defmodule SesameDvr.Onvif.MotionEventRangeStore do
  @moduledoc false

  alias SesameDvr.Storage.RawFileIO

  @table __MODULE__.Metrics
  @magic "SDMEVR1\0"
  @record_magic "MR"
  @record_size 40
  @hour_ms 3_600_000

  def append(camera, range, opts \\ [])

  def append(camera, %{from_unix_ms: from_ms, to_unix_ms: to_ms}, opts)
      when is_binary(camera) and is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms do
    started_us = now_us()
    dir = root_dir(opts)

    try do
      records =
        from_ms
        |> days_for_range(to_ms)
        |> Enum.reduce(0, fn day_start_ms, count ->
          path = path_for_day(dir, camera, day_start_ms)
          from_in_day = max(from_ms - day_start_ms, 0)
          to_in_day = min(to_ms - day_start_ms, 86_400_000)

          if to_in_day > from_in_day do
            :ok = append_record(path, dir, day_start_ms, from_in_day, to_in_day)
            count + 1
          else
            count
          end
        end)

      record_operation(:append, started_us)
      increment(:append_records_total, records)
      increment(:append_bytes_total, records * @record_size)

      :ok
    rescue
      error ->
        record_operation(:append, started_us)
        increment(:append_errors_total)
        reraise error, __STACKTRACE__
    catch
      kind, reason ->
        record_operation(:append, started_us)
        increment(:append_errors_total)
        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  def append(_camera, _range, _opts), do: :ok

  def ranges(camera, from_ms, to_ms, opts \\ [])

  def ranges(camera, from_ms, to_ms, opts)
      when is_binary(camera) and is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms do
    started_us = now_us()
    dir = root_dir(opts)

    try do
      days = days_for_range(from_ms, to_ms)

      ranges =
        days
        |> Enum.flat_map(fn day_start_ms ->
          path_for_day(dir, camera, day_start_ms)
          |> read_day(day_start_ms)
        end)
        |> Enum.filter(&range_intersects?(&1, from_ms, to_ms))
        |> Enum.map(fn range ->
          %{
            from_ms: max(range.from_ms, from_ms),
            to_ms: min(range.to_ms, to_ms)
          }
        end)
        |> merge_ranges()

      record_operation(:read, started_us)
      increment(:read_files_total, length(days))
      increment(:read_ranges_total, length(ranges))

      ranges
    rescue
      error ->
        record_operation(:read, started_us)
        increment(:read_errors_total)
        reraise error, __STACKTRACE__
    catch
      kind, reason ->
        record_operation(:read, started_us)
        increment(:read_errors_total)
        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  def ranges(_camera, _from_ms, _to_ms, _opts), do: []

  def ranges_by_hour(camera, from_ms, to_ms, opts \\ []) do
    increment(:read_by_hour_calls_total)

    camera
    |> ranges(from_ms, to_ms, opts)
    |> Enum.flat_map(&split_range_by_hour/1)
    |> Enum.group_by(& &1.hour_key, &Map.delete(&1, :hour_key))
  end

  def dir(opts \\ []), do: root_dir(opts)

  def camera_dir(camera, opts \\ []) when is_binary(camera) do
    root_dir(opts)
    |> Path.join(safe_name(camera))
  end

  def stage_camera_clear(camera, opts \\ []) when is_binary(camera) do
    dir = root_dir(opts)
    path = Path.join(dir, safe_name(camera))
    trash_dir = Keyword.get(opts, :trash_dir) || Path.join(dir, ".delete-queue")
    trash_path = Path.join(trash_dir, staged_camera_dir_name(camera))

    if RawFileIO.dir?(path) do
      with :ok <- RawFileIO.mkdir_p(trash_dir, io_opts(dir)) do
        case RawFileIO.rename(path, trash_path, io_opts(dir)) do
          :ok -> {:ok, trash_path}
          {:error, :enoent} -> {:ok, nil}
          {:error, _reason} = error -> error
        end
      end
    else
      {:ok, nil}
    end
  end

  def stats(opts \\ []) do
    table = ensure_table()

    %{
      dir: root_dir(opts),
      recordSize: @record_size,
      append:
        operation_stats(table, :append, :append_records_total, :append_errors_total)
        |> Map.put(:bytes, lookup_counter(table, :append_bytes_total)),
      read:
        operation_stats(table, :read, :read_files_total, :read_errors_total)
        |> Map.put(:bytes, lookup_counter(table, :read_bytes_total))
        |> Map.put(:ranges, lookup_counter(table, :read_ranges_total))
        |> Map.put(:byHourCalls, lookup_counter(table, :read_by_hour_calls_total))
        |> Map.put(:missingFiles, lookup_counter(table, :read_missing_files_total))
        |> Map.put(:corruptTail, lookup_counter(table, :read_corrupt_tail_total))
    }
  end

  def reset_metrics! do
    case :ets.whereis(@table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end

    :ok
  end

  defp append_record(path, dir, day_start_ms, from_in_day, to_in_day) do
    payload =
      <<
        @record_magic::binary,
        1::unsigned-big-integer-size(8),
        0::unsigned-big-integer-size(8),
        from_in_day::unsigned-big-integer-size(32),
        to_in_day::unsigned-big-integer-size(32),
        0::unsigned-big-integer-size(64),
        0::unsigned-big-integer-size(64)
      >>

    crc = :erlang.crc32(payload)
    record = <<payload::binary, crc::unsigned-big-integer-size(32), 0::size(64)>>

    with :ok <- ensure_file(path, dir, day_start_ms) do
      RawFileIO.append(path, record, io_opts(dir))
    end
  end

  defp ensure_file(path, dir, day_start_ms) do
    if RawFileIO.exists?(path) do
      :ok
    else
      with :ok <- RawFileIO.mkdir_p(Path.dirname(path), io_opts(dir)) do
        header = <<
          @magic::binary,
          1::unsigned-big-integer-size(16),
          64::unsigned-big-integer-size(16),
          @record_size::unsigned-big-integer-size(16),
          0::unsigned-big-integer-size(16),
          day_start_ms::signed-big-integer-size(64),
          0::size(320)
        >>

        RawFileIO.write(path, header, io_opts(dir))
      end
    end
  end

  defp read_day(path, expected_day_start_ms) do
    case RawFileIO.read(path) do
      {:ok, body} ->
        increment(:read_bytes_total, byte_size(body))

        case decode_file(body, expected_day_start_ms) do
          {:ok, records} ->
            records

          _error ->
            increment(:read_errors_total)
            []
        end

      {:error, :enoent} ->
        increment(:read_missing_files_total)
        []

      {:error, _reason} ->
        increment(:read_errors_total)
        []
    end
  end

  defp decode_file(
         <<
           @magic::binary,
           1::unsigned-big-integer-size(16),
           header_size::unsigned-big-integer-size(16),
           @record_size::unsigned-big-integer-size(16),
           _flags::unsigned-big-integer-size(16),
           day_start_ms::signed-big-integer-size(64),
           _rest::binary
         >> = body,
         expected_day_start_ms
       )
       when header_size <= byte_size(body) and day_start_ms == expected_day_start_ms do
    <<_header::binary-size(header_size), records::binary>> = body
    {:ok, decode_records(records, day_start_ms, [])}
  end

  defp decode_file(_body, _expected_day_start_ms), do: :error

  defp decode_records(<<record::binary-size(@record_size), rest::binary>>, day_start_ms, acc) do
    case decode_record(record, day_start_ms) do
      {:ok, range} ->
        decode_records(rest, day_start_ms, [range | acc])

      :error ->
        increment(:read_corrupt_tail_total)
        Enum.reverse(acc)
    end
  end

  defp decode_records(tail, _day_start_ms, acc) do
    if byte_size(tail) > 0 do
      increment(:read_corrupt_tail_total)
    end

    Enum.reverse(acc)
  end

  defp decode_record(
         <<
           payload::binary-size(28),
           crc::unsigned-big-integer-size(32),
           _reserved::size(64)
         >>,
         day_start_ms
       ) do
    with ^crc <- :erlang.crc32(payload),
         <<
           @record_magic::binary,
           1::unsigned-big-integer-size(8),
           _flags::unsigned-big-integer-size(8),
           from_in_day::unsigned-big-integer-size(32),
           to_in_day::unsigned-big-integer-size(32),
           _source_hash::unsigned-big-integer-size(64),
           _event_hash::unsigned-big-integer-size(64)
         >> <- payload,
         true <- to_in_day > from_in_day do
      {:ok, %{from_ms: day_start_ms + from_in_day, to_ms: day_start_ms + to_in_day}}
    else
      _error -> :error
    end
  end

  defp days_for_range(from_ms, to_ms) do
    first_day = day_start_ms(from_ms)
    last_day = day_start_ms(max(to_ms - 1, from_ms))

    first_day
    |> Stream.iterate(&(&1 + 86_400_000))
    |> Enum.take_while(&(&1 <= last_day))
  end

  defp split_range_by_hour(%{from_ms: from_ms, to_ms: to_ms}) do
    from_ms
    |> hour_start_ms()
    |> Stream.iterate(&(&1 + @hour_ms))
    |> Enum.take_while(&(&1 < to_ms))
    |> Enum.map(fn hour_start_ms ->
      hour_end_ms = hour_start_ms + @hour_ms

      %{
        hour_key: hour_key(hour_start_ms),
        from_ms: max(from_ms, hour_start_ms),
        to_ms: min(to_ms, hour_end_ms)
      }
    end)
  end

  defp merge_ranges(ranges) do
    ranges
    |> Enum.sort_by(&{&1.from_ms, &1.to_ms})
    |> Enum.reduce([], fn range, acc ->
      case acc do
        [%{to_ms: to_ms} = last | rest] when range.from_ms <= to_ms + 1 ->
          [%{last | to_ms: max(to_ms, range.to_ms)} | rest]

        _other ->
          [range | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp range_intersects?(%{from_ms: from_ms, to_ms: to_ms}, left_ms, right_ms),
    do: from_ms < right_ms and to_ms > left_ms

  defp path_for_day(dir, camera, day_start_ms) do
    {:ok, datetime} = DateTime.from_unix(day_start_ms, :millisecond)
    Path.join([dir, safe_name(camera), "#{Date.to_iso8601(DateTime.to_date(datetime))}.mev"])
  end

  defp root_dir(opts) do
    Keyword.get(opts, :dir) ||
      Application.get_env(:sesame_dvr, :motion_event_ranges_dir) ||
      System.get_env("SESAME_DVR_MOTION_EVENT_RANGES_DIR") ||
      Path.join(Path.dirname(SesameDvr.onvif_events_dir()), "motion-event-ranges")
  end

  defp safe_name(value) do
    if value =~ ~r/^[A-Za-z0-9_.-]+$/ do
      value
    else
      :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)
    end
  end

  defp staged_camera_dir_name(camera) do
    safe = safe_name(camera)
    unique = :erlang.unique_integer([:monotonic, :positive])
    "#{safe}.#{System.os_time(:nanosecond)}-#{unique}"
  end

  defp day_start_ms(unix_ms), do: div(unix_ms, 86_400_000) * 86_400_000
  defp hour_start_ms(unix_ms), do: div(unix_ms, @hour_ms) * @hour_ms

  defp hour_key(unix_ms) do
    {:ok, datetime} = DateTime.from_unix(unix_ms, :millisecond)

    [
      pad(datetime.year, 4),
      pad(datetime.month),
      pad(datetime.day),
      pad(datetime.hour)
    ]
    |> Enum.join("/")
  end

  defp pad(value, width \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(width, "0")
  end

  defp operation_stats(table, operation, items_key, errors_key) do
    calls = lookup_counter(table, operation_key(operation, :calls_total))
    total_us = lookup_counter(table, operation_key(operation, :total_us))

    %{
      calls: calls,
      items: lookup_counter(table, items_key),
      errors: lookup_counter(table, errors_key),
      lastMs: ms(lookup_counter(table, operation_key(operation, :last_us))),
      minMs: ms(lookup_counter(table, operation_key(operation, :min_us))),
      avgMs: avg_ms(total_us, calls),
      maxMs: ms(lookup_counter(table, operation_key(operation, :max_us))),
      totalMs: ms(total_us)
    }
  end

  defp record_operation(operation, started_us) when is_integer(started_us) do
    elapsed_us = max(now_us() - started_us, 0)
    table = ensure_table()

    update_counter(table, operation_key(operation, :calls_total), 1)
    update_counter(table, operation_key(operation, :total_us), elapsed_us)
    true = :ets.insert(table, {operation_key(operation, :last_us), elapsed_us})
    update_min(table, operation_key(operation, :min_us), elapsed_us)
    update_max(table, operation_key(operation, :max_us), elapsed_us)
    :ok
  end

  defp operation_key(operation, suffix), do: {operation, suffix}

  defp update_min(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, current}] when is_integer(current) and current <= value -> :ok
      _other -> true = :ets.insert(table, {key, value})
    end

    :ok
  end

  defp update_max(table, key, value) do
    case :ets.lookup(table, key) do
      [{^key, current}] when is_integer(current) and current >= value -> :ok
      _other -> true = :ets.insert(table, {key, value})
    end

    :ok
  end

  defp increment(key), do: increment(key, 1)

  defp increment(_key, amount) when not (is_integer(amount) and amount > 0), do: :ok

  defp increment(key, amount) do
    update_counter(ensure_table(), key, amount)
    :ok
  end

  defp update_counter(table, key, amount) do
    :ets.update_counter(table, key, {2, amount}, {key, 0})
  end

  defp lookup_counter(table, key) do
    case :ets.lookup(table, key) do
      [{^key, value}] when is_integer(value) -> value
      _other -> 0
    end
  end

  defp avg_ms(_total_us, 0), do: 0.0
  defp avg_ms(total_us, calls), do: ms(total_us / calls)

  defp ms(value) when is_integer(value) or is_float(value), do: Float.round(value / 1_000, 3)
  defp ms(_value), do: 0.0

  defp io_opts(path) do
    [io_lane: :onvif_event_log, io_volume: {:path, Path.expand(path)}]
  end

  defp now_us, do: System.monotonic_time(:microsecond)

  defp ensure_table do
    case :ets.whereis(@table) do
      :undefined ->
        try do
          :ets.new(@table, [
            :named_table,
            :public,
            :set,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> :ets.whereis(@table)
        end

      table ->
        table
    end
  end
end
