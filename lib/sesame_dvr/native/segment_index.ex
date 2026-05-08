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

  def infer_entry_durations(entries, segment_duration)
      when is_list(entries) and is_number(segment_duration) do
    with true <- enabled?(),
         [_first | _rest] <- entries,
         {:ok, durations} <-
           infer_entry_durations_nif(entries, segment_duration),
         true <- length(durations) == length(entries) do
      {:ok, durations}
    else
      [] -> {:ok, []}
      false -> :error
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def infer_entry_durations(_entries, _segment_duration), do: :error

  def new(camera_name, dvr_root, segment_duration)
      when is_binary(camera_name) and is_binary(dvr_root) and is_number(segment_duration) do
    with true <- enabled?(),
         {:ok, resource} <-
           FFmpegIngest.segment_index_resource_new(camera_name, dvr_root, segment_duration) do
      {:ok, resource}
    else
      false -> :error
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def new(_camera_name, _dvr_root, _segment_duration), do: :error

  def from_entries(camera_name, dvr_root, segment_duration, entries)
      when is_binary(camera_name) and is_binary(dvr_root) and is_number(segment_duration) and
             is_list(entries) do
    with true <- enabled?(),
         {:ok, resource} <-
           FFmpegIngest.segment_index_resource_from_entries(
             camera_name,
             dvr_root,
             segment_duration,
             entries
           ) do
      {:ok, resource}
    else
      false -> :error
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def from_entries(_camera_name, _dvr_root, _segment_duration, _entries), do: :error

  def apply_relative_paths(resource, relative_paths) when is_list(relative_paths) do
    with {:ok, applied} <-
           FFmpegIngest.segment_index_resource_apply_relative_paths(resource, relative_paths) do
      {:ok, applied}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def apply_relative_paths(_resource, _relative_paths), do: :error

  def apply_entries(resource, entries) when is_list(entries) do
    with {:ok, applied} <- FFmpegIngest.segment_index_resource_apply_entries(resource, entries) do
      {:ok, applied}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def apply_entries(_resource, _entries), do: :error

  def replace_hour(resource, hour_key, relative_paths)
      when is_binary(hour_key) and is_list(relative_paths) do
    with {:ok, applied} <-
           FFmpegIngest.segment_index_resource_replace_hour(resource, hour_key, relative_paths) do
      {:ok, applied}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def replace_hour(_resource, _hour_key, _relative_paths), do: :error

  def replace_hour_entries(resource, hour_key, entries)
      when is_binary(hour_key) and is_list(entries) do
    with {:ok, applied} <-
           FFmpegIngest.segment_index_resource_replace_hour_entries(resource, hour_key, entries) do
      {:ok, applied}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def replace_hour_entries(_resource, _hour_key, _entries), do: :error

  def live_entries(resource, window) when is_integer(window) and window >= 0 do
    case FFmpegIngest.segment_index_resource_live_entries(resource, window) do
      %{} = snapshot -> snapshot
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def live_entries(_resource, _window), do: :error

  def live_playlist(resource, camera_name, init_ranges, window, segment_duration)
      when is_binary(camera_name) and is_list(init_ranges) and is_integer(window) and
             window >= 0 and is_number(segment_duration) do
    case FFmpegIngest.segment_index_resource_live_playlist(
           resource,
           camera_name,
           init_ranges,
           window,
           segment_duration
         ) do
      {:ok, playlist} when is_binary(playlist) -> {:ok, playlist}
      :unsupported -> :unsupported
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def live_playlist(_resource, _camera_name, _init_ranges, _window, _segment_duration), do: :error

  def entries_in_range(resource, from_unix, to_unix)
      when is_integer(from_unix) and is_integer(to_unix) do
    with {:ok, entries} <-
           FFmpegIngest.segment_index_resource_entries_in_range(resource, from_unix, to_unix) do
      {:ok, entries}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def entries_in_range(_resource, _from_unix, _to_unix), do: :error

  def archive_playlist(resource, camera_name, init_ranges, from_unix, to_unix, segment_duration)
      when is_binary(camera_name) and is_list(init_ranges) and is_integer(from_unix) and
             is_integer(to_unix) and is_number(segment_duration) do
    case FFmpegIngest.segment_index_resource_archive_playlist(
           resource,
           camera_name,
           init_ranges,
           from_unix,
           to_unix,
           segment_duration
         ) do
      {:ok, playlist} when is_binary(playlist) -> {:ok, playlist}
      :unsupported -> :unsupported
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def archive_playlist(
        _resource,
        _camera_name,
        _init_ranges,
        _from_unix,
        _to_unix,
        _segment_duration
      ),
      do: :error

  def ranges(resource) do
    with {:ok, ranges} <- FFmpegIngest.segment_index_resource_ranges(resource) do
      {:ok, ranges}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def latest(resource) do
    with {:ok, entry} <- FFmpegIngest.segment_index_resource_latest(resource) do
      {:ok, entry}
    else
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  def snapshot(resource) do
    case FFmpegIngest.segment_index_resource_snapshot(resource) do
      %{} = snapshot -> snapshot
      {:error, _reason} -> :error
      _other -> :error
    end
  end

  defp infer_entry_durations_nif(entries, segment_duration) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      FFmpegIngest.segment_index_core_infer_entry_durations(entries, segment_duration)
    else
      FFmpegIngest.segment_index_infer_entry_durations(entries, segment_duration)
    end
  end
end
