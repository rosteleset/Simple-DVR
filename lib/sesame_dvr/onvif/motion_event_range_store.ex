defmodule SesameDvr.Onvif.MotionEventRangeStore do
  @moduledoc false

  alias SesameDvr.Storage.RawFileIO

  @table __MODULE__.Metrics
  @magic "SDMEVR1\0"
  @record_magic "MR"
  @record_size 40
  @hour_ms 3_600_000
  @day_ms 86_400_000
  @index_filename ".mev_index.term"
  @index_version 1

  def append(camera, range, opts \\ [])

  def append(camera, %{from_unix_ms: from_ms, to_unix_ms: to_ms}, opts)
      when is_binary(camera) and is_integer(from_ms) and is_integer(to_ms) and to_ms > from_ms do
    started_us = now_us()
    dir = root_dir(opts)

    try do
      {records, created_days} =
        from_ms
        |> days_for_range(to_ms)
        |> Enum.reduce({0, []}, fn day_start_ms, {count, created_days} ->
          path = path_for_day(dir, camera, day_start_ms)
          from_in_day = max(from_ms - day_start_ms, 0)
          to_in_day = min(to_ms - day_start_ms, @day_ms)

          if to_in_day > from_in_day do
            {:ok, created?} = append_record(path, dir, day_start_ms, from_in_day, to_in_day)
            {count + 1, maybe_add_created_day(created_days, created?, day_start_ms)}
          else
            {count, created_days}
          end
        end)

      :ok = maybe_upsert_index_days(camera, created_days, opts)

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
          |> read_day(day_start_ms, dir)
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

  def index_path(camera, opts \\ []) when is_binary(camera) do
    camera
    |> camera_dir(opts)
    |> Path.join(@index_filename)
  end

  def ensure_index(camera, opts \\ []) when is_binary(camera) do
    case load_index(camera, opts) do
      {:ok, index} -> {:ok, index, false}
      :missing -> rebuild_index(camera, opts)
      {:error, _reason} -> rebuild_index(camera, opts)
    end
  end

  def load_index(camera, opts \\ []) when is_binary(camera) do
    case RawFileIO.read_optional(index_path(camera, opts), index_io_opts(opts)) do
      {:ok, binary} ->
        case safe_binary_to_term(binary) do
          {:ok, %{version: @index_version, entries: entries} = index} when is_map(entries) ->
            {:ok, normalize_index(camera, opts, index)}

          _other ->
            {:error, :invalid_index}
        end

      :missing ->
        :missing

      {:error, _reason} = error ->
        error
    end
  end

  def rebuild_index(camera, opts \\ []) when is_binary(camera) do
    started_us = now_us()
    dir = camera_dir(camera, opts)

    entries =
      case RawFileIO.ls_optional(dir, index_io_opts(opts)) do
        {:ok, names} ->
          names
          |> Enum.reduce(%{}, fn name, acc ->
            case day_start_ms_from_filename(name) do
              {:ok, day_start_ms} ->
                entry = index_entry(camera, day_start_ms, opts)
                Map.put(acc, entry.day, entry)

              :error ->
                acc
            end
          end)

        {:error, _reason} ->
          %{}
      end

    index =
      camera
      |> empty_index(opts)
      |> Map.put(:entries, entries)

    case save_index(camera, index, opts) do
      :ok ->
        record_operation(:index_rebuild, started_us)
        increment(:index_rebuild_entries_total, map_size(entries))
        {:ok, index, true}

      {:error, reason} = error ->
        record_operation(:index_rebuild, started_us)
        increment(:index_errors_total)
        {:error, reason, error}
    end
  end

  def expired_index_entries(camera, cutoff_ms, opts \\ [])
      when is_binary(camera) and is_integer(cutoff_ms) do
    case ensure_index(camera, opts) do
      {:ok, %{entries: entries}, rebuilt?} ->
        expired =
          entries
          |> Map.values()
          |> Enum.filter(fn
            %{day_start_ms: day_start_ms} when is_integer(day_start_ms) ->
              day_start_ms + @day_ms <= cutoff_ms

            _other ->
              false
          end)
          |> Enum.map(&Map.put(&1, :path, absolute_index_entry_path(&1, opts)))
          |> Enum.sort_by(& &1.day_start_ms)

        {:ok, expired, rebuilt?}

      {:error, _reason, _error} = error ->
        error
    end
  end

  def delete_index_days(camera, days, opts \\ []) when is_binary(camera) and is_list(days) do
    day_keys =
      days
      |> Enum.map(&index_day_key/1)
      |> Enum.reject(&is_nil/1)
      |> MapSet.new()

    if MapSet.size(day_keys) == 0 do
      :ok
    else
      with {:ok, %{entries: entries} = index, _rebuilt?} <- ensure_index(camera, opts) do
        updated = %{index | entries: Map.drop(entries, MapSet.to_list(day_keys))}
        save_index(camera, updated, opts)
      end
    end
  end

  def stage_camera_clear(camera, opts \\ []) when is_binary(camera) do
    dir = root_dir(opts)
    path = Path.join(dir, safe_name(camera))
    trash_dir = Keyword.get(opts, :trash_dir) || Path.join(dir, ".delete-queue")
    trash_path = Path.join(trash_dir, staged_camera_dir_name(camera))

    if RawFileIO.dir?(path, io_opts(dir)) do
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
        |> Map.put(:corruptTail, lookup_counter(table, :read_corrupt_tail_total)),
      index:
        operation_stats(table, :index_rebuild, :index_rebuild_entries_total, :index_errors_total)
        |> Map.put(:entries, index_entry_count(opts))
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

    with {:ok, created?} <- ensure_file(path, dir, day_start_ms),
         :ok <- RawFileIO.append(path, record, io_opts(dir)) do
      {:ok, created?}
    end
  end

  defp ensure_file(path, dir, day_start_ms) do
    if RawFileIO.exists?(
         path,
         Keyword.put(io_opts(dir), :source, :motion_event_range_store_exists)
       ) do
      {:ok, false}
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

        with :ok <- RawFileIO.write(path, header, io_opts(dir)) do
          {:ok, true}
        end
      end
    end
  end

  defp maybe_add_created_day(days, true, day_start_ms), do: [day_start_ms | days]
  defp maybe_add_created_day(days, _created?, _day_start_ms), do: days

  defp maybe_upsert_index_days(_camera, [], _opts), do: :ok

  defp maybe_upsert_index_days(camera, days, opts) do
    upsert_index_days(camera, Enum.uniq(days), opts)
  end

  defp upsert_index_days(camera, days, opts) when is_list(days) do
    with {:ok, %{entries: entries} = index, _rebuilt?} <- ensure_index(camera, opts) do
      entries =
        Enum.reduce(days, entries, fn day_start_ms, acc ->
          entry = index_entry(camera, day_start_ms, opts)
          Map.put(acc, entry.day, entry)
        end)

      save_index(camera, %{index | entries: entries}, opts)
    end
  end

  defp empty_index(camera, opts) do
    %{
      version: @index_version,
      camera: camera,
      safe_camera: safe_name(camera),
      root: root_dir(opts),
      updated_at_unix_ms: System.system_time(:millisecond),
      entries: %{}
    }
  end

  defp normalize_index(camera, opts, index) do
    index
    |> Map.put_new(:camera, camera)
    |> Map.put_new(:safe_camera, safe_name(camera))
    |> Map.put_new(:root, root_dir(opts))
    |> Map.update(:entries, %{}, &normalize_index_entries(camera, opts, &1))
  end

  defp normalize_index_entries(camera, opts, entries) when is_map(entries) do
    Map.new(entries, fn
      {day, %{day_start_ms: day_start_ms} = entry} ->
        entry =
          entry
          |> Map.put_new(:day, to_string(day))
          |> Map.put_new(:path, relative_path_for_day(camera, day_start_ms, opts))

        {entry.day, entry}

      {day, day_start_ms} when is_integer(day_start_ms) ->
        entry = index_entry(camera, day_start_ms, opts)
        {to_string(day), entry}

      {day, entry} ->
        {to_string(day), entry}
    end)
  end

  defp normalize_index_entries(_camera, _opts, _entries), do: %{}

  defp index_entry(camera, day_start_ms, opts) do
    day = day_key(day_start_ms)

    %{
      day: day,
      day_start_ms: day_start_ms,
      from_unix_ms: day_start_ms,
      to_unix_ms: day_start_ms + @day_ms,
      path: relative_path_for_day(camera, day_start_ms, opts)
    }
  end

  defp relative_path_for_day(camera, day_start_ms, _opts) do
    Path.join(safe_name(camera), "#{day_key(day_start_ms)}.mev")
  end

  defp absolute_index_entry_path(%{path: path}, opts) when is_binary(path) do
    case Path.type(path) do
      :absolute -> path
      _other -> Path.join(root_dir(opts), path)
    end
  end

  defp absolute_index_entry_path(%{day_start_ms: day_start_ms}, opts) do
    path_for_day(root_dir(opts), "", day_start_ms)
  end

  defp save_index(camera, index, opts) do
    path = index_path(camera, opts)
    tmp = RawFileIO.tmp_path(path)

    payload =
      :erlang.term_to_binary(%{index | updated_at_unix_ms: System.system_time(:millisecond)}, [
        :compressed
      ])

    with :ok <- RawFileIO.mkdir_p(Path.dirname(path), index_io_opts(opts)),
         :ok <- RawFileIO.write(tmp, payload, index_io_opts(opts)) do
      case RawFileIO.rename(tmp, path, index_io_opts(opts)) do
        :ok ->
          :ok

        {:error, _reason} = error ->
          _ = RawFileIO.rm(tmp, index_io_opts(opts))
          increment(:index_errors_total)
          error
      end
    end
  end

  defp index_entry_count(opts) do
    opts
    |> Keyword.get(:camera)
    |> case do
      camera when is_binary(camera) ->
        case load_index(camera, opts) do
          {:ok, %{entries: entries}} when is_map(entries) -> map_size(entries)
          _other -> 0
        end

      _other ->
        0
    end
  end

  defp safe_binary_to_term(binary) when is_binary(binary) do
    {:ok, :erlang.binary_to_term(binary, [:safe])}
  rescue
    _error -> :error
  end

  defp day_start_ms_from_filename(<<date::binary-size(10), ".mev">>) do
    case Date.from_iso8601(date) do
      {:ok, date} ->
        {:ok, DateTime.to_unix(DateTime.new!(date, ~T[00:00:00], "Etc/UTC"), :millisecond)}

      {:error, _reason} ->
        :error
    end
  end

  defp day_start_ms_from_filename(_name), do: :error

  defp index_day_key(%{day: day}) when is_binary(day), do: day

  defp index_day_key(%{day_start_ms: day_start_ms}) when is_integer(day_start_ms),
    do: day_key(day_start_ms)

  defp index_day_key(day) when is_binary(day), do: day
  defp index_day_key(day_start_ms) when is_integer(day_start_ms), do: day_key(day_start_ms)
  defp index_day_key(_day), do: nil

  defp read_day(path, expected_day_start_ms, dir) do
    case RawFileIO.read(path, io_opts(dir)) do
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
    |> Stream.iterate(&(&1 + @day_ms))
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

  defp day_key(day_start_ms) do
    {:ok, datetime} = DateTime.from_unix(day_start_ms, :millisecond)
    Date.to_iso8601(DateTime.to_date(datetime))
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
    [
      io_lane: :onvif_event_log,
      io_volume: {:path, Path.expand(path)},
      source: :motion_event_range_store
    ]
  end

  defp index_io_opts(opts) do
    dir = root_dir(opts)

    [
      io_lane: :onvif_event_log,
      io_volume: {:path, Path.expand(dir)},
      source: :motion_event_range_index
    ]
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
