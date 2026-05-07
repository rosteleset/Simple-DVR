defmodule SesameDvr.Native.SegmentIndex do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest

  def enabled? do
    SesameDvr.segment_index_native?() and FFmpegIngest.available?()
  rescue
    _error -> false
  catch
    :exit, _reason -> false
  end

  def scan_hour_entries(camera_path, hour_key, hour_path)
      when is_binary(camera_path) and is_binary(hour_key) and is_binary(hour_path) do
    with true <- enabled?(),
         {:ok, entries} <- FFmpegIngest.segment_index_scan_hour(camera_path, hour_key, hour_path) do
      {:ok, entries}
    else
      false -> :error
      :ignore -> :error
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def scan_hour_entries(_camera_path, _hour_key, _hour_path), do: :error

  def entry_from_path(camera_path, full_path)
      when is_binary(camera_path) and is_binary(full_path) do
    with true <- enabled?(),
         {:ok, entry} <- FFmpegIngest.segment_index_core_entry_from_path(camera_path, full_path) do
      {:ok, entry}
    else
      false -> :error
      :ignore -> :ignore
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def entry_from_path(_camera_path, _full_path), do: :error

  def entry_from_relative(relative) when is_binary(relative) do
    with true <- enabled?(),
         {:ok, entry} <- FFmpegIngest.segment_index_core_entry_from_relative(relative) do
      {:ok, entry}
    else
      false -> :error
      :ignore -> :ignore
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def entry_from_relative(_relative), do: :error

  def parse_segment_filename(filename) when is_binary(filename) do
    with true <- enabled?(),
         {:ok, unix} <- FFmpegIngest.segment_index_core_parse_segment_filename(filename) do
      {:ok, unix}
    else
      false -> :error
      {:error, :bad_filename} -> {:error, :bad_filename}
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def parse_segment_filename(_filename), do: :error

  def ranges_from_entries(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    with true <- enabled?(),
         [_first | _rest] <- entries,
         {:ok, ranges} <-
           FFmpegIngest.segment_index_core_ranges_from_entries(entries, segment_duration) do
      {:ok, ranges}
    else
      [] -> {:ok, nil}
      false -> :error
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def ranges_from_entries(_entries, _segment_duration), do: :error
end
