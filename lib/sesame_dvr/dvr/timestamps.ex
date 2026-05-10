defmodule SesameDvr.DVR.Timestamps do
  @moduledoc false

  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex

  @unix_epoch :calendar.datetime_to_gregorian_seconds({{1970, 1, 1}, {0, 0, 0}})

  def parse_segment_filename(filename) do
    case NativeSegmentIndex.parse_segment_filename(filename) do
      {:ok, unix} -> {:ok, unix}
      {:error, :bad_filename} -> {:error, :bad_filename}
      :error -> parse_segment_filename_fallback(filename)
    end
  end

  def parse_segment_filename_unix_ms(filename) when is_binary(filename) do
    case Regex.run(~r/^(\d+)\.fmp4$/i, filename, capture: :all_but_first) do
      [unix_ms] ->
        case Integer.parse(unix_ms) do
          {unix_ms, ""} when unix_ms >= 0 -> {:ok, unix_ms}
          _other -> {:error, :bad_filename}
        end

      _other ->
        parse_compact_segment_filename_unix_ms(filename)
    end
  end

  def parse_segment_filename_unix_ms(_filename), do: {:error, :bad_filename}

  defp parse_segment_filename_fallback(filename) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      parse_segment_filename_elixir(filename)
    else
      {:error, :native_unavailable}
    end
  end

  defp parse_segment_filename_elixir(filename) do
    case Regex.run(~r/^(\d+)\.fmp4$/i, filename, capture: :all_but_first) do
      [unix_ms] ->
        case Integer.parse(unix_ms) do
          {unix_ms, ""} when unix_ms >= 0 -> {:ok, div(unix_ms, 1_000)}
          _other -> {:error, :bad_filename}
        end

      _other ->
        case parse_compact_segment_filename_unix_ms(filename) do
          {:ok, unix_ms} -> {:ok, div(unix_ms, 1_000)}
          {:error, _reason} = error -> error
        end
    end
  end

  defp parse_compact_segment_filename_unix_ms(filename) do
    case Regex.run(~r/(\d{8})_(\d{6})(?:_(\d+))?\.m4s$/i, filename, capture: :all_but_first) do
      [date, time] ->
        with {:ok, naive} <- naive_from_compact(date, time),
             {:ok, unix} <- local_naive_to_unix(naive) do
          {:ok, unix * 1_000}
        end

      [date, time, sequence] ->
        with {:ok, naive} <- naive_from_compact(date, time),
             {:ok, unix} <- local_naive_to_unix(naive),
             {:ok, offset_ms} <- second_level_offset_ms(sequence) do
          {:ok, unix * 1_000 + offset_ms}
        end

      _other ->
        {:error, :bad_filename}
    end
  end

  def parse_request_time(value) when is_binary(value) do
    with {:error, _reason} <- parse_offset_datetime(value),
         {:error, _reason} <- parse_local_naive_datetime(value) do
      {:error, :invalid_datetime}
    else
      {:ok, unix} -> {:ok, unix}
    end
  end

  def local_naive_to_unix(%NaiveDateTime{} = naive) do
    local =
      {NaiveDateTime.to_date(naive) |> Date.to_erl(),
       NaiveDateTime.to_time(naive) |> Time.to_erl()}

    case :calendar.local_time_to_universal_time_dst(local) do
      [utc | _rest] -> {:ok, universal_to_unix(utc)}
      [] -> {:error, :invalid_local_time}
    end
  end

  def preview_local_from_utc_parts(year, month, day, hour, minute, second) do
    utc = {{year, month, day}, {hour, minute, second}}

    {{local_year, local_month, local_day}, {local_hour, local_minute, _local_second}} =
      :calendar.universal_time_to_local_time(utc)

    formatted = %{
      year: pad(local_year, 4),
      month: pad(local_month),
      day: pad(local_day),
      hour: pad(local_hour),
      minute: pad(local_minute)
    }

    minute_key =
      formatted.year <>
        formatted.month <> formatted.day <> "_" <> formatted.hour <> formatted.minute

    {:ok,
     %{
       minute_key: minute_key,
       day_dir: "#{formatted.year}-#{formatted.month}-#{formatted.day}",
       hour_dir: formatted.hour
     }}
  end

  defp parse_offset_datetime(value) do
    case DateTime.from_iso8601(value) do
      {:ok, datetime, _offset} -> {:ok, DateTime.to_unix(datetime)}
      _other -> {:error, :not_offset_datetime}
    end
  end

  defp parse_local_naive_datetime(value) do
    case NaiveDateTime.from_iso8601(value) do
      {:ok, naive} -> local_naive_to_unix(naive)
      _other -> {:error, :not_local_naive}
    end
  end

  defp naive_from_compact(date, time) do
    with {year, ""} <- Integer.parse(String.slice(date, 0, 4)),
         {month, ""} <- Integer.parse(String.slice(date, 4, 2)),
         {day, ""} <- Integer.parse(String.slice(date, 6, 2)),
         {hour, ""} <- Integer.parse(String.slice(time, 0, 2)),
         {minute, ""} <- Integer.parse(String.slice(time, 2, 2)),
         {second, ""} <- Integer.parse(String.slice(time, 4, 2)),
         {:ok, naive} <- NaiveDateTime.new(year, month, day, hour, minute, second) do
      {:ok, naive}
    else
      _other -> {:error, :bad_datetime}
    end
  end

  defp second_level_offset_ms(sequence) do
    case Integer.parse(sequence) do
      {sequence, ""} when sequence >= 0 -> {:ok, rem(sequence, 1_000)}
      _other -> {:error, :bad_filename}
    end
  end

  defp universal_to_unix(datetime) do
    :calendar.datetime_to_gregorian_seconds(datetime) - @unix_epoch
  end

  defp pad(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end
end
