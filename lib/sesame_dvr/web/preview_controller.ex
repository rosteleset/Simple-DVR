defmodule SesameDvr.Web.PreviewController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Previews.Generator
  alias SesameDvr.Previews.MemoryCache
  alias SesameDvr.Profiling
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.CatalogReader
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.PreviewCameraIndex
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.PlaybackAuth

  @preview_filename_regex ~r/^(\d{8}_\d{4})_preview\.(mp4|jpg)$/
  @source_shard_preview_filename_regex ~r/^(\d+)_preview\.(mp4|jpg)$/
  @timestamp_jpeg_resource_regex ~r/^(\d+)-preview\.jpg$/
  @preview_fallback_window_minutes 10
  @latest_preview_hour_scan_limit 48
  @preview_filesystem_fallback_cache_ttl_ms 5_000
  @preview_filesystem_fallback_cache_max_size 4096
  @hidx_actual_preview_ttl_ms 5 * 60 * 1_000

  def show(conn, camera_name, year, month, day, hour, minute, resource) do
    with {:ok, config, camera} <- fetch_camera_config(camera_name),
         {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
         {:ok, second, format} <- parse_preview_resource(resource),
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute),
         {:ok, requested_unix} <-
           preview_unix_from_utc_parts(year, month, day, hour, minute, second),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(year, month, day, hour, minute, second) do
      case date_based_preview_path(config, camera_name, requested_unix, preview_parts, format) do
        {:ok, preview_path} ->
          serve_preview(conn, preview_path, format)

        {:error, _reason} ->
          send_resp(conn, 404, "Preview not found")
      end
    else
      {:error, conn, status, body} -> send_resp(conn, status, body)
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  def latest_jpeg(conn, camera_name) do
    Profiling.span("web.preview_controller.latest_jpeg", %{camera: camera_name}, fn ->
      with {:ok, config, camera} <- fetch_camera_config(camera_name),
           {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
           {:ok, preview} <-
             latest_preview_path(config, camera_name, :jpg) do
        serve_preview(conn, preview, :jpg)
      else
        {:error, conn, status, body} -> send_resp(conn, status, body)
        :error -> send_resp(conn, 404, "Camera not found")
        {:error, _reason} -> send_resp(conn, 404, "Preview not found")
        _other -> send_resp(conn, 404, "Preview not found")
      end
    end)
  end

  def timestamp_jpeg(conn, camera_name, resource) do
    with {:ok, unix} <- parse_timestamp_jpeg_resource(resource),
         {:ok, config, camera} <- fetch_camera_config(camera_name),
         {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
         {:ok, preview_path} <- timestamp_jpeg_preview_path(config, camera.name, unix) do
      serve_preview(conn, preview_path, :jpg)
    else
      {:error, conn, status, body} -> send_resp(conn, status, body)
      :error -> send_resp(conn, 404, "Camera not found")
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
      _other -> send_resp(conn, 404, "Preview not found")
    end
  end

  def latest(conn, camera_name) do
    Profiling.span("web.preview_controller.latest", %{camera: camera_name}, fn ->
      with {:ok, config, camera} <- fetch_camera_config(camera_name),
           {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "preview", true),
           {:ok, preview} <-
             latest_preview_path(config, camera_name, :mp4) do
        serve_preview(conn, preview, :mp4)
      else
        {:error, conn, status, body} -> send_resp(conn, status, body)
        :error -> send_resp(conn, 404, "Camera not found")
        {:error, _reason} -> send_resp(conn, 404, "Preview not found")
        _other -> send_resp(conn, 404, "Preview not found")
      end
    end)
  end

  defp latest_preview_path(%Config{preview_mp4_cache_enabled: false} = config, camera_name, :mp4) do
    latest_segment_path(config, camera_name)
  end

  defp latest_preview_path(%Config{storage: %Config.Storage{}} = config, camera_name, format) do
    with {:error, _reason} <- latest_preview_path_from_actual_index(config, camera_name, format),
         {:error, _reason} <-
           PreviewCameraIndex.latest_preview_path(config, camera_name, format),
         {:error, _reason} <-
           latest_source_shard_preview_path_from_hour_indexes(config, camera_name, format),
         {:error, _reason} <-
           latest_source_shard_preview_path_from_filesystem(config, camera_name, format) do
      latest_preview_path_from_filesystem(Config.previews_root(config), camera_name, format)
    end
  end

  defp latest_preview_path(%Config{} = config, camera_name, format) do
    with {:error, _reason} <- latest_preview_path_from_index(config, camera_name, format),
         {:error, _reason} <-
           latest_preview_path_from_recent_index_entries(config, camera_name, format) do
      latest_preview_path_from_filesystem(Config.previews_root(config), camera_name, format)
    end
  end

  defp latest_preview_path_from_actual_index(%Config{} = config, camera_name, format) do
    case CatalogReader.latest_entry(config, camera_name, preview_catalog_reader_opts()) do
      %{relative: _relative} = entry ->
        preview_path_from_entry(config, camera_name, entry, format)

      _other ->
        {:error, :preview_not_found}
    end
  catch
    :exit, _reason ->
      {:error, :preview_not_found}
  end

  defp latest_preview_path_from_index(%Config{} = config, camera_name, format) do
    case SegmentIndex.latest_entry(camera_name) do
      nil ->
        {:error, :preview_not_found}

      entry ->
        preview_path_from_entry(config, camera_name, entry, format)
    end
  catch
    :exit, _reason ->
      {:error, :preview_not_found}
  end

  defp latest_preview_path_from_recent_index_entries(%Config{} = config, camera_name, format) do
    with entry when is_map(entry) <- SegmentIndex.latest_entry(camera_name),
         latest_unix when is_integer(latest_unix) <- entry_unix(entry),
         entries when is_list(entries) <-
           SegmentIndex.entries_in_range(
             camera_name,
             max(latest_unix - @preview_fallback_window_minutes * 60, 0),
             latest_unix + max(config.segment_duration, 1)
           ) do
      entries
      |> Enum.sort_by(&entry_sort_key/1, :desc)
      |> Enum.reduce_while({:error, :preview_not_found}, fn entry, _acc ->
        case preview_path_from_entry(config, camera_name, entry, format) do
          {:ok, _preview_path} = ok -> {:halt, ok}
          {:error, _reason} -> {:cont, {:error, :preview_not_found}}
        end
      end)
    else
      _other -> {:error, :preview_not_found}
    end
  catch
    :exit, _reason ->
      {:error, :preview_not_found}
  end

  defp latest_preview_path_from_filesystem(dvr_root, camera_name, format) do
    camera_path = Path.join(dvr_root, camera_name)

    camera_path
    |> descending_ls()
    |> Enum.reduce_while({:error, :preview_not_found}, fn day_dir, _acc ->
      day_path = Path.join(camera_path, day_dir)

      case latest_preview_in_day(day_path, format) do
        {:ok, _preview_path} = ok -> {:halt, ok}
        :error -> {:cont, {:error, :preview_not_found}}
      end
    end)
  end

  defp latest_preview_in_day(day_path, format) do
    day_path
    |> descending_ls()
    |> Enum.reduce_while(:error, fn hour_dir, _acc ->
      hour_path = Path.join(day_path, hour_dir)

      case latest_preview_in_dir(hour_path, format) do
        {:ok, _preview_path} = ok -> {:halt, ok}
        :error -> {:cont, :error}
      end
    end)
  end

  defp latest_preview_in_dir(preview_dir, format) do
    preview_dir
    |> list_preview_candidates(format)
    |> Enum.max_by(fn {minute_key, _path} -> minute_key end, fn -> nil end)
    |> case do
      nil -> :error
      {_minute_key, preview_path} -> {:ok, preview_path}
    end
  end

  defp cached_preview_dir_entries(path) do
    # These directory walks are only a safety net after the preview indexes miss.
    # Cache both hits and missing dirs briefly so a preview-miss storm from the UI
    # does not repeatedly scan the same metadata path, while new generated previews
    # still become visible within the next normal refresh window.
    PreviewIndexCache.get_or_list_paths(
      :web_preview_fallback_dir_entries,
      path,
      fn ->
        case RawFileIO.ls(path) do
          {:ok, entries} -> entries
          {:error, _reason} -> []
        end
      end,
      preview_index_cache_ttl_ms: @preview_filesystem_fallback_cache_ttl_ms,
      preview_index_cache_max_size: @preview_filesystem_fallback_cache_max_size
    )
  end

  defp entry_unix(%{unix: unix}) when is_integer(unix), do: unix
  defp entry_unix(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: div(unix_ms, 1_000)
  defp entry_unix(_entry), do: nil

  defp entry_sort_key(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp entry_sort_key(%{unix: unix}) when is_integer(unix), do: unix * 1_000
  defp entry_sort_key(_entry), do: -1

  defp preview_parts_from_unix_safe(unix) do
    with {:ok, datetime} <- DateTime.from_unix(unix),
         {:ok, preview_parts} <-
           Timestamps.preview_local_from_utc_parts(
             datetime.year,
             datetime.month,
             datetime.day,
             datetime.hour,
             datetime.minute,
             datetime.second
           ) do
      {:ok, preview_parts}
    else
      _other -> {:error, :bad_preview_unix}
    end
  end

  defp preview_unix_from_utc_parts(year, month, day, hour, minute, second) do
    with {:ok, date} <- Date.new(year, month, day),
         {:ok, time} <- Time.new(hour, minute, second),
         {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
      {:ok, DateTime.to_unix(datetime)}
    else
      _other -> {:error, :bad_preview_datetime}
    end
  end

  defp date_based_preview_path(
         %Config{preview_mp4_cache_enabled: false},
         camera_name,
         unix,
         _preview_parts,
         :mp4
       ) do
    nearest_segment_path(camera_name, unix)
  end

  defp date_based_preview_path(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         unix,
         preview_parts,
         format
       ) do
    with {:error, :preview_not_found} <-
           PreviewCameraIndex.nearest_preview_path(config, camera_name, unix, format,
             window_seconds: @preview_fallback_window_minutes * 60
           ),
         {:error, :preview_not_found} <-
           source_shard_preview_path_from_hour_indexes(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           source_shard_preview_path_from_filesystem(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           PreviewCameraIndex.fallback_preview_path(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           generate_source_shard_preview_from_hour_indexes(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           generate_preview_from_segment_index(config, camera_name, unix, format) do
      Config.previews_root(config)
      |> resolve_preview_path(camera_name, preview_parts, format)
      |> case do
        {:ok, _preview_path} = ok -> ok
        :error -> {:error, :preview_not_found}
      end
    end
  end

  defp date_based_preview_path(%Config{} = config, camera_name, unix, preview_parts, format) do
    with {:error, :preview_not_found} <-
           timestamp_preview_path_from_index(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           fallback_preview_path_from_filesystem(
             Config.previews_root(config),
             camera_name,
             unix,
             format
           ),
         {:error, :preview_not_found} <-
           generate_preview_from_segment_index(config, camera_name, unix, format) do
      Config.previews_root(config)
      |> resolve_preview_path(camera_name, preview_parts, format)
      |> case do
        {:ok, _preview_path} = ok -> ok
        :error -> {:error, :preview_not_found}
      end
    end
  end

  defp latest_segment_path(%Config{storage: %Config.Storage{}} = config, camera_name) do
    case CatalogReader.latest_entry(config, camera_name, preview_catalog_reader_opts()) do
      entry when is_map(entry) -> segment_path_from_entry(entry)
      _other -> {:error, :preview_not_found}
    end
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp latest_segment_path(_config, camera_name), do: latest_segment_path(camera_name)

  defp preview_catalog_reader_opts do
    [
      direct_hour_index_lookup: true,
      validate_loaded_placements: false,
      validate_loaded_segments: false,
      log_conflicts: false
    ]
  end

  defp latest_segment_path(camera_name) do
    case SegmentIndex.latest_entry(camera_name) do
      entry when is_map(entry) -> segment_path_from_entry(entry)
      _other -> {:error, :preview_not_found}
    end
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp nearest_segment_path(camera_name, unix) do
    window = @preview_fallback_window_minutes * 60

    camera_name
    |> SegmentIndex.entries_in_range(max(unix - window, 0), unix + window + 1)
    |> Enum.sort_by(fn entry ->
      {abs((entry_unix(entry) || 0) - unix), -entry_sort_key(entry)}
    end)
    |> Enum.reduce_while({:error, :preview_not_found}, fn entry, _acc ->
      case segment_path_from_entry(entry) do
        {:ok, _segment_path} = ok -> {:halt, ok}
        {:error, _reason} -> {:cont, {:error, :preview_not_found}}
      end
    end)
  rescue
    _error -> {:error, :preview_not_found}
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp segment_path_from_entry(%{full_path: path}) when is_binary(path) do
    if RawFileIO.exists?(path, source: :preview_controller_segment_full_path_exists),
      do: {:ok, path},
      else: {:error, :preview_not_found}
  end

  defp segment_path_from_entry(%{path: path}) when is_binary(path) do
    if RawFileIO.exists?(path, source: :preview_controller_segment_path_exists),
      do: {:ok, path},
      else: {:error, :preview_not_found}
  end

  defp segment_path_from_entry(_entry), do: {:error, :preview_not_found}

  defp resolve_preview_path(dvr_root, camera_name, preview_parts, format) do
    preview_dir =
      Path.join([
        dvr_root,
        camera_name,
        preview_parts.day_dir,
        preview_parts.hour_dir
      ])

    case exact_preview_path(preview_dir, preview_parts.minute_key, format) do
      {:ok, _preview_path} = ok -> ok
      :error -> nearest_preview_path(preview_dir, preview_parts.minute_key, format)
    end
  end

  defp exact_preview_path(preview_dir, minute_key, format) do
    preview_path = Path.join(preview_dir, "#{minute_key}_preview.#{format}")

    if RawFileIO.exists?(preview_path, source: :preview_controller_exact_preview_exists),
      do: {:ok, preview_path},
      else: :error
  end

  defp fetch_camera_config(camera_name) do
    case ControllerHelpers.fetch_camera(camera_name) do
      {:ok, config, camera} -> {:ok, config, camera}
      :error -> :error
    end
  end

  defp parse_preview_resource(resource) do
    case Regex.run(~r/^(\d{2})-preview\.(mp4|jpg)$/, resource, capture: :all_but_first) do
      [second, "mp4"] ->
        parse_preview_second(second, :mp4)

      [second, "jpg"] ->
        parse_preview_second(second, :jpg)

      _other ->
        {:error, :bad_preview_resource}
    end
  end

  defp parse_preview_second(second, format) do
    case Integer.parse(second) do
      {second, ""} -> {:ok, second, format}
      _other -> {:error, :bad_second}
    end
  end

  defp parse_timestamp_jpeg_resource(resource) do
    case Regex.run(@timestamp_jpeg_resource_regex, resource, capture: :all_but_first) do
      [unix] ->
        case Integer.parse(unix) do
          {unix, ""} when unix >= 0 -> {:ok, unix}
          _other -> {:error, :bad_preview_unix}
        end

      _other ->
        {:error, :bad_preview_resource}
    end
  end

  defp timestamp_jpeg_preview_path(config, camera_name, unix) when is_integer(unix) do
    timestamp_preview_path(config, camera_name, unix, :jpg)
  end

  defp timestamp_preview_path(config, camera_name, unix, format)
       when is_integer(unix) and format in [:mp4, :jpg] do
    do_timestamp_preview_path(config, camera_name, unix, format)
  end

  defp do_timestamp_preview_path(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         unix,
         format
       ) do
    with {:error, :preview_not_found} <-
           PreviewCameraIndex.nearest_preview_path(config, camera_name, unix, format,
             window_seconds: @preview_fallback_window_minutes * 60
           ),
         {:error, :preview_not_found} <-
           source_shard_preview_path_from_hour_indexes(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           source_shard_preview_path_from_filesystem(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           PreviewCameraIndex.fallback_preview_path(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           generate_source_shard_preview_from_hour_indexes(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           generate_preview_from_segment_index(config, camera_name, unix, format),
         {:ok, preview_parts} <- preview_parts_from_unix_safe(unix) do
      dvr_root = Config.previews_root(config)

      preview_dir =
        Path.join([dvr_root, camera_name, preview_parts.day_dir, preview_parts.hour_dir])

      case exact_preview_path(preview_dir, preview_parts.minute_key, format) do
        {:ok, _preview_path} = ok -> ok
        :error -> nearest_preview_path_from_filesystem(dvr_root, camera_name, unix, format)
      end
    end
  end

  defp do_timestamp_preview_path(config, camera_name, unix, format) do
    with {:error, :preview_not_found} <-
           timestamp_preview_path_from_index(config, camera_name, unix, format),
         {:error, :preview_not_found} <-
           fallback_preview_path_from_filesystem(
             Config.previews_root(config),
             camera_name,
             unix,
             format
           ),
         {:error, :preview_not_found} <-
           generate_preview_from_segment_index(config, camera_name, unix, format),
         {:ok, preview_parts} <- preview_parts_from_unix_safe(unix) do
      dvr_root = Config.previews_root(config)

      preview_dir =
        Path.join([dvr_root, camera_name, preview_parts.day_dir, preview_parts.hour_dir])

      case exact_preview_path(preview_dir, preview_parts.minute_key, format) do
        {:ok, _preview_path} = ok -> ok
        :error -> nearest_preview_path_from_filesystem(dvr_root, camera_name, unix, format)
      end
    end
  end

  defp source_shard_preview_path_from_hour_indexes(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         unix,
         format
       )
       when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    window = @preview_fallback_window_minutes * 60
    requested_unix_ms = unix * 1_000

    config
    |> Config.storage_volumes()
    |> enabled_storage_volumes()
    |> Enum.flat_map(fn volume ->
      source_shard_indexed_preview_candidates_for_time(
        volume,
        camera_name,
        unix,
        window,
        format
      )
    end)
    |> Enum.filter(fn {unix_ms, _path} ->
      abs(unix_ms - requested_unix_ms) <= window * 1_000
    end)
    |> Enum.min_by(
      fn {unix_ms, _path} -> {abs(unix_ms - requested_unix_ms), -unix_ms} end,
      fn -> nil end
    )
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  defp source_shard_preview_path_from_hour_indexes(_config, _camera_name, _unix, _format) do
    {:error, :preview_not_found}
  end

  defp source_shard_preview_path_from_filesystem(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         unix,
         format
       )
       when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    window = @preview_fallback_window_minutes * 60
    requested_unix_ms = unix * 1_000

    config
    |> Config.storage_volumes()
    |> enabled_storage_volumes()
    |> Enum.flat_map(fn volume ->
      source_shard_preview_candidates_for_time(volume, camera_name, unix, window, format)
    end)
    |> Enum.filter(fn {unix_ms, _path} ->
      abs(unix_ms - requested_unix_ms) <= window * 1_000
    end)
    |> Enum.min_by(
      fn {unix_ms, _path} -> {abs(unix_ms - requested_unix_ms), -unix_ms} end,
      fn -> nil end
    )
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  defp source_shard_preview_path_from_filesystem(_config, _camera_name, _unix, _format) do
    {:error, :preview_not_found}
  end

  defp latest_source_shard_preview_path_from_hour_indexes(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         format
       )
       when is_binary(camera_name) and format in [:mp4, :jpg] do
    config
    |> Config.storage_volumes()
    |> enabled_storage_volumes()
    |> Enum.flat_map(fn volume ->
      case latest_source_shard_indexed_preview_candidate(volume, camera_name, format) do
        nil -> []
        candidate -> [candidate]
      end
    end)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  defp latest_source_shard_preview_path_from_hour_indexes(_config, _camera_name, _format) do
    {:error, :preview_not_found}
  end

  defp latest_source_shard_preview_path_from_filesystem(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         format
       )
       when is_binary(camera_name) and format in [:mp4, :jpg] do
    config
    |> Config.storage_volumes()
    |> enabled_storage_volumes()
    |> Enum.flat_map(fn volume ->
      case latest_source_shard_preview_candidate(volume, camera_name, format) do
        nil -> []
        candidate -> [candidate]
      end
    end)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
    |> case do
      {_unix_ms, path} -> {:ok, path}
      nil -> {:error, :preview_not_found}
    end
  end

  defp latest_source_shard_preview_path_from_filesystem(_config, _camera_name, _format) do
    {:error, :preview_not_found}
  end

  defp preview_path_from_entry(%Config{} = config, camera_name, entry, format) do
    case memory_preview_from_entry(config, camera_name, entry, format) do
      {:ok, _preview} = ok ->
        ok

      {:error, _reason} ->
        config
        |> preview_path_candidates_from_entry(camera_name, entry, format)
        |> Enum.find(&RawFileIO.exists?/1)
        |> case do
          path when is_binary(path) -> {:ok, path}
          nil -> {:error, :preview_not_found}
        end
    end
  end

  defp memory_preview_from_entry(_config, camera_name, entry, format)
       when format in [:mp4, :jpg] do
    if memory_live_buffer_preview_entry?(entry) do
      case MemoryCache.get_latest(camera_name, format) do
        {:ok, preview} ->
          if memory_preview_matches_entry?(preview, entry) do
            {:ok, {:memory, preview}}
          else
            generate_memory_preview(camera_name, entry, format)
          end

        {:error, _reason} ->
          generate_memory_preview(camera_name, entry, format)
      end
    else
      {:error, :preview_not_found}
    end
  end

  defp generate_memory_preview(camera_name, entry, format) do
    with :ok <- Generator.generate(camera_name, entry, format),
         {:ok, preview} <- MemoryCache.get_latest(camera_name, format),
         true <- memory_preview_matches_entry?(preview, entry) do
      {:ok, {:memory, preview}}
    else
      _other -> {:error, :preview_not_found}
    end
  rescue
    _error -> {:error, :preview_not_found}
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp memory_live_buffer_preview_entry?(%{volume_id: volume_id, payload_ref: payload_ref})
       when is_binary(payload_ref) do
    volume_id == LiveBuffer.memory_volume_id()
  end

  defp memory_live_buffer_preview_entry?(_entry), do: false

  defp memory_preview_matches_entry?(%{payload_ref: payload_ref}, %{payload_ref: payload_ref})
       when is_binary(payload_ref),
       do: true

  defp memory_preview_matches_entry?(%{relative: relative}, %{relative: relative})
       when is_binary(relative),
       do: true

  defp memory_preview_matches_entry?(_preview, _entry), do: false

  defp preview_path_candidates_from_entry(%Config{} = config, camera_name, entry, format) do
    [entry, second_aligned_preview_entry(entry)]
    |> Enum.map(&Generator.preview_path(config, camera_name, &1, format))
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
  end

  defp second_aligned_preview_entry(entry) when is_map(entry) do
    case entry_unix(entry) do
      unix when is_integer(unix) -> Map.put(entry, :unix_ms, unix * 1_000)
      _other -> entry
    end
  end

  defp second_aligned_preview_entry(entry), do: entry

  defp timestamp_preview_path_from_index(%Config{} = config, camera_name, unix, format) do
    window = @preview_fallback_window_minutes * 60

    camera_name
    |> SegmentIndex.entries_in_range(max(unix - window, 0), unix + window + 1)
    |> Enum.sort_by(fn entry ->
      {abs((entry_unix(entry) || 0) - unix), -entry_sort_key(entry)}
    end)
    |> Enum.reduce_while({:error, :preview_not_found}, fn entry, _acc ->
      case preview_path_from_entry(config, camera_name, entry, format) do
        {:ok, _preview_path} = ok -> {:halt, ok}
        {:error, _reason} -> {:cont, {:error, :preview_not_found}}
      end
    end)
  rescue
    _error -> {:error, :preview_not_found}
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp nearest_preview_path_from_filesystem(dvr_root, camera_name, unix, format) do
    fallback_preview_path_from_filesystem(dvr_root, camera_name, unix, format)
  end

  defp fallback_preview_path_from_filesystem(dvr_root, camera_name, unix, format) do
    camera_path = Path.join(dvr_root, camera_name)

    camera_path
    |> preview_candidates_with_unix(format)
    |> older_preview_candidate(unix)
    |> case do
      nil -> {:error, :preview_not_found}
      {_candidate_unix, preview_path} -> {:ok, preview_path}
    end
  end

  defp older_preview_candidate(candidates, requested_unix) do
    candidates
    |> Enum.filter(fn {candidate_unix, _path} -> candidate_unix <= requested_unix end)
    |> Enum.max_by(fn {candidate_unix, _path} -> candidate_unix end, fn -> nil end)
  end

  defp nearest_preview_path(preview_dir, requested_minute_key, format) do
    requested_minute = requested_minute(requested_minute_key)

    preview_dir
    |> list_preview_candidates(format)
    |> Enum.min_by(
      fn {minute_key, _path} -> abs(requested_minute(minute_key) - requested_minute) end,
      fn -> nil end
    )
    |> case do
      nil ->
        :error

      {minute_key, preview_path} ->
        if abs(requested_minute(minute_key) - requested_minute) <=
             @preview_fallback_window_minutes do
          {:ok, preview_path}
        else
          :error
        end
    end
  end

  defp list_preview_candidates(preview_dir, format) do
    extension = Atom.to_string(format)

    preview_dir
    |> cached_preview_dir_entries()
    |> Enum.reduce([], fn entry, acc ->
      case Regex.run(@preview_filename_regex, entry, capture: :all_but_first) do
        [minute_key, ^extension] -> [{minute_key, Path.join(preview_dir, entry)} | acc]
        _other -> acc
      end
    end)
  end

  defp preview_candidates_with_unix(camera_path, format) do
    camera_path
    |> descending_ls()
    |> Enum.flat_map(fn day_dir ->
      day_path = Path.join(camera_path, day_dir)
      preview_candidates_in_day_with_unix(day_path, format)
    end)
  end

  defp preview_candidates_in_day_with_unix(day_path, format) do
    day_path
    |> descending_ls()
    |> Enum.flat_map(fn hour_dir ->
      hour_path = Path.join(day_path, hour_dir)

      hour_path
      |> list_preview_candidates(format)
      |> Enum.flat_map(fn {minute_key, preview_path} ->
        case preview_minute_key_to_unix(minute_key) do
          {:ok, unix} -> [{unix, preview_path}]
          {:error, _reason} -> []
        end
      end)
    end)
  end

  defp preview_minute_key_to_unix(minute_key) do
    case minute_key do
      <<date::binary-size(8), "_", time::binary-size(4)>> ->
        with {:ok, naive} <- preview_key_naive(date, time),
             {:ok, unix} <- Timestamps.local_naive_to_unix(naive) do
          {:ok, unix}
        end

      _other ->
        {:error, :bad_preview_key}
    end
  end

  defp preview_key_naive(date, time) do
    with <<year::binary-size(4), month::binary-size(2), day::binary-size(2)>> <- date,
         <<hour::binary-size(2), minute::binary-size(2)>> <- time,
         {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour),
         {minute, ""} <- Integer.parse(minute) do
      NaiveDateTime.new(year, month, day, hour, minute, 0)
    else
      _other -> {:error, :bad_preview_key}
    end
  end

  defp enabled_storage_volumes(volumes) when is_list(volumes) do
    Enum.filter(volumes, &(&1.enabled != false and is_binary(&1.root)))
  end

  defp enabled_storage_volumes(_volumes), do: []

  defp source_shard_indexed_preview_candidates_for_time(
         volume,
         camera_name,
         unix,
         window,
         format
       ) do
    unix
    |> source_shard_hour_keys(window)
    |> Enum.flat_map(fn hour_key ->
      source_shard_indexed_preview_candidates_for_hour(volume, camera_name, hour_key, format)
    end)
  end

  defp source_shard_indexed_preview_candidates_for_hour(
         volume,
         camera_name,
         hour_key,
         format
       ) do
    with {:ok, index} <- source_shard_hour_index(volume, camera_name, hour_key) do
      index
      |> Map.get(:segments, [])
      |> Enum.flat_map(fn segment ->
        source_shard_indexed_preview_candidate(volume, camera_name, index, segment, format)
      end)
    else
      _other -> []
    end
  end

  defp source_shard_indexed_preview_candidate(volume, camera_name, index, segment, format) do
    with filename when is_binary(filename) <- Map.get(segment, :filename),
         unix_ms when is_integer(unix_ms) <- segment_unix_ms(segment),
         entry =
           source_shard_entry_from_segment(volume, camera_name, index, filename, unix_ms, segment),
         path when is_binary(path) <-
           ArchiveStorage.preview_path_for_entry(volume, camera_name, entry, format),
         true <- RawFileIO.exists?(path, source: :preview_controller_indexed_preview_exists) do
      [{unix_ms, path}]
    else
      _other -> []
    end
  end

  defp source_shard_indexed_segment_candidates_for_time(
         volume,
         camera_name,
         unix,
         window
       ) do
    unix
    |> source_shard_hour_keys(window)
    |> Enum.flat_map(fn hour_key ->
      source_shard_indexed_segment_candidates_for_hour(volume, camera_name, hour_key)
    end)
  end

  defp source_shard_indexed_segment_candidates_for_hour(volume, camera_name, hour_key) do
    with {:ok, index} <- source_shard_hour_index(volume, camera_name, hour_key) do
      index
      |> Map.get(:segments, [])
      |> Enum.flat_map(fn segment ->
        source_shard_indexed_segment_candidate(volume, camera_name, index, segment)
      end)
    else
      _other -> []
    end
  end

  defp source_shard_indexed_segment_candidate(volume, camera_name, index, segment) do
    with filename when is_binary(filename) <- Map.get(segment, :filename),
         unix_ms when is_integer(unix_ms) <- segment_unix_ms(segment),
         entry =
           source_shard_entry_from_segment(volume, camera_name, index, filename, unix_ms, segment),
         true <-
           RawFileIO.exists?(entry.full_path,
             source: :preview_controller_source_segment_exists
           ) do
      [{unix_ms, entry}]
    else
      _other -> []
    end
  end

  defp source_shard_entry_from_segment(volume, camera_name, index, filename, unix_ms, segment) do
    relative = Path.join(index.hour_key, filename)

    %{
      volume_id: volume.id,
      hour_key: index.hour_key,
      relative: relative,
      full_path: ArchiveStorage.segment_path(volume, camera_name, relative),
      unix: div(unix_ms, 1_000),
      unix_ms: unix_ms,
      layout: Map.get(segment, :layout) || Map.get(index, :layout)
    }
  end

  defp generate_source_shard_preview_from_hour_indexes(
         %Config{storage: %Config.Storage{}} = config,
         camera_name,
         unix,
         format
       )
       when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    window = @preview_fallback_window_minutes * 60
    requested_unix_ms = unix * 1_000

    config
    |> Config.storage_volumes()
    |> enabled_storage_volumes()
    |> Enum.flat_map(fn volume ->
      source_shard_indexed_segment_candidates_for_time(volume, camera_name, unix, window)
    end)
    |> Enum.filter(fn {unix_ms, _entry} ->
      abs(unix_ms - requested_unix_ms) <= window * 1_000
    end)
    |> Enum.sort_by(fn {unix_ms, _entry} -> {abs(unix_ms - requested_unix_ms), -unix_ms} end)
    |> Enum.reduce_while({:error, :preview_not_found}, fn {_unix_ms, entry}, _acc ->
      case generate_preview_for_entry(config, camera_name, entry, format) do
        {:ok, _preview_path} = ok -> {:halt, ok}
        {:error, _reason} -> {:cont, {:error, :preview_not_found}}
      end
    end)
  end

  defp generate_source_shard_preview_from_hour_indexes(_config, _camera_name, _unix, _format) do
    {:error, :preview_not_found}
  end

  defp generate_preview_from_segment_index(%Config{} = config, camera_name, unix, format)
       when is_binary(camera_name) and is_integer(unix) and format in [:mp4, :jpg] do
    window = @preview_fallback_window_minutes * 60

    camera_name
    |> SegmentIndex.entries_in_range(max(unix - window, 0), unix + window + 1)
    |> Enum.filter(&generatable_preview_entry?/1)
    |> Enum.sort_by(fn entry ->
      {abs((entry_unix(entry) || 0) - unix), -entry_sort_key(entry)}
    end)
    |> Enum.reduce_while({:error, :preview_not_found}, fn entry, _acc ->
      case generate_preview_for_entry(config, camera_name, entry, format) do
        {:ok, _preview_path} = ok -> {:halt, ok}
        {:error, _reason} -> {:cont, {:error, :preview_not_found}}
      end
    end)
  rescue
    _error -> {:error, :preview_not_found}
  catch
    :exit, _reason -> {:error, :preview_not_found}
  end

  defp generatable_preview_entry?(%{relative: relative, full_path: full_path})
       when is_binary(relative) and is_binary(full_path),
       do: true

  defp generatable_preview_entry?(_entry), do: false

  defp generate_preview_for_entry(config, camera_name, entry, format) do
    case preview_path_from_entry(config, camera_name, entry, format) do
      {:ok, _preview_path} = ok ->
        ok

      {:error, _reason} ->
        _ = Generator.generate(camera_name, entry, format)

        case preview_path_from_entry(config, camera_name, entry, format) do
          {:ok, _preview_path} = ok -> ok
          {:error, _reason} -> {:error, :preview_not_found}
        end
    end
  end

  defp segment_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms
  defp segment_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000

  defp segment_unix_ms(%{filename: filename}) when is_binary(filename) do
    filename
    |> Path.basename(".fmp4")
    |> Integer.parse()
    |> case do
      {unix_ms, ""} -> unix_ms
      _other -> nil
    end
  end

  defp segment_unix_ms(_segment), do: nil

  defp source_shard_hour_index(volume, camera_name, hour_key) do
    hour_path = ArchiveStorage.hour_path(volume, camera_name, hour_key)

    opts = [
      hour_index_writer_id: HourIndex.writer_id_for_volume(volume),
      hidx_actual_ttl_ms: @hidx_actual_preview_ttl_ms
    ]

    case ActualIndexState.hidx_hour_snapshot(volume, camera_name, hour_key, hour_path, opts) do
      {:ok, %{hour_index: index}} when is_map(index) -> {:ok, index}
      _other -> :error
    end
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp latest_source_shard_indexed_preview_candidate(volume, camera_name, format) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> source_shard_latest_hour_keys(@latest_preview_hour_scan_limit)
    |> Enum.reduce_while(nil, fn hour_key, _acc ->
      case latest_source_shard_indexed_preview_candidate_in_hour(
             volume,
             camera_name,
             hour_key,
             format
           ) do
        nil -> {:cont, nil}
        candidate -> {:halt, candidate}
      end
    end)
  end

  defp latest_source_shard_indexed_preview_candidate_in_hour(
         volume,
         camera_name,
         hour_key,
         format
       ) do
    volume
    |> source_shard_indexed_preview_candidates_for_hour(camera_name, hour_key, format)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
  end

  defp source_shard_preview_candidates_for_time(volume, camera_name, unix, window, format) do
    unix
    |> source_shard_hour_keys(window)
    |> Enum.flat_map(fn hour_key ->
      volume
      |> ArchiveStorage.hour_path(camera_name, hour_key)
      |> ArchiveStorage.preview_dir_for_hour()
      |> source_shard_preview_candidates_in_dir(format)
    end)
  end

  defp source_shard_hour_keys(unix, window) do
    from_unix = max(unix - window, 0)
    to_unix = max(unix + window, from_unix)
    from_hour = div(from_unix, 3_600) * 3_600
    to_hour = div(to_unix, 3_600) * 3_600

    from_hour
    |> Stream.iterate(&(&1 + 3_600))
    |> Enum.take_while(&(&1 <= to_hour))
    |> Enum.map(&source_shard_hour_key/1)
  end

  defp source_shard_hour_key(unix) do
    {:ok, datetime} = DateTime.from_unix(unix)

    [
      pad_int(datetime.year, 4),
      pad_int(datetime.month, 2),
      pad_int(datetime.day, 2),
      pad_int(datetime.hour, 2)
    ]
    |> Path.join()
  end

  defp latest_source_shard_preview_candidate(volume, camera_name, format) do
    volume
    |> ArchiveStorage.camera_path(camera_name)
    |> source_shard_latest_hour_keys(@latest_preview_hour_scan_limit)
    |> Enum.reduce_while(nil, fn hour_key, _acc ->
      hour_path = ArchiveStorage.hour_path(volume, camera_name, hour_key)
      preview_dir = ArchiveStorage.preview_dir_for_hour(hour_path)

      case latest_source_shard_preview_candidate_in_dir(preview_dir, format) do
        nil -> {:cont, nil}
        candidate -> {:halt, candidate}
      end
    end)
  end

  defp source_shard_latest_hour_keys(camera_path, limit)
       when is_binary(camera_path) and is_integer(limit) and limit > 0 do
    {hour_keys, _remaining} =
      camera_path
      |> descending_ls()
      |> Enum.reduce_while({[], limit}, fn year_dir, {acc, remaining} ->
        case source_shard_latest_hour_keys_in_year(
               Path.join(camera_path, year_dir),
               [year_dir],
               remaining
             ) do
          {[], remaining} ->
            {:cont, {acc, remaining}}

          {hour_keys, remaining} ->
            acc = acc ++ hour_keys

            if remaining <= 0 do
              {:halt, {acc, remaining}}
            else
              {:cont, {acc, remaining}}
            end
        end
      end)

    hour_keys
  end

  defp source_shard_latest_hour_keys(_camera_path, _limit), do: []

  defp source_shard_latest_hour_keys_in_year(year_path, parts, remaining) do
    year_path
    |> descending_ls()
    |> Enum.reduce_while({[], remaining}, fn month_dir, {acc, remaining} ->
      {hour_keys, remaining} =
        source_shard_latest_hour_keys_in_month(
          Path.join(year_path, month_dir),
          parts ++ [month_dir],
          remaining
        )

      acc = acc ++ hour_keys

      if remaining <= 0 do
        {:halt, {acc, remaining}}
      else
        {:cont, {acc, remaining}}
      end
    end)
  end

  defp source_shard_latest_hour_keys_in_month(month_path, parts, remaining) do
    month_path
    |> descending_ls()
    |> Enum.reduce_while({[], remaining}, fn day_dir, {acc, remaining} ->
      {hour_keys, remaining} =
        source_shard_latest_hour_keys_in_day(
          Path.join(month_path, day_dir),
          parts ++ [day_dir],
          remaining
        )

      acc = acc ++ hour_keys

      if remaining <= 0 do
        {:halt, {acc, remaining}}
      else
        {:cont, {acc, remaining}}
      end
    end)
  end

  defp source_shard_latest_hour_keys_in_day(day_path, parts, remaining) do
    day_path
    |> descending_ls()
    |> Enum.reduce_while({[], remaining}, fn hour_dir, {acc, remaining} ->
      if source_shard_hour_dir_name?(hour_dir) do
        acc = acc ++ [Path.join(parts ++ [hour_dir])]
        remaining = remaining - 1

        if remaining <= 0 do
          {:halt, {acc, remaining}}
        else
          {:cont, {acc, remaining}}
        end
      else
        {:cont, {acc, remaining}}
      end
    end)
  end

  defp source_shard_hour_dir_name?(<<a, b>>) when a in ?0..?9 and b in ?0..?9, do: true
  defp source_shard_hour_dir_name?(_name), do: false

  defp latest_source_shard_preview_candidate_in_dir(preview_dir, format) do
    preview_dir
    |> source_shard_preview_candidates_in_dir(format)
    |> Enum.max_by(fn {unix_ms, _path} -> unix_ms end, fn -> nil end)
  end

  defp source_shard_preview_candidates_in_dir(preview_dir, format) do
    extension = Atom.to_string(format)

    preview_dir
    |> cached_preview_dir_entries()
    |> Enum.flat_map(fn entry ->
      case Regex.run(@source_shard_preview_filename_regex, entry, capture: :all_but_first) do
        [unix_ms, ^extension] ->
          case Integer.parse(unix_ms) do
            {unix_ms, ""} -> [{unix_ms, Path.join(preview_dir, entry)}]
            _other -> []
          end

        _other ->
          []
      end
    end)
  end

  defp pad_int(value, size) when is_integer(value) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end

  defp content_type(:mp4), do: "video/mp4"
  defp content_type(:jpg), do: "image/jpeg"

  defp descending_ls(path) do
    path
    |> cached_preview_dir_entries()
    |> Enum.sort(:desc)
  end

  defp requested_minute(minute_key) do
    minute_key
    |> String.slice(-2, 2)
    |> String.to_integer()
  end

  defp serve_preview(conn, preview_path, format) when is_binary(preview_path) do
    with {:ok, %{size: size}} <- RawFileIO.stat(preview_path) do
      conn
      |> put_resp_header("accept-ranges", "bytes")
      |> put_resp_header("content-type", content_type(format))
      |> send_preview_file(preview_path, size)
    else
      {:error, _reason} -> send_resp(conn, 404, "Preview not found")
    end
  end

  defp serve_preview(conn, {:memory, %{payload: payload}}, format) when is_binary(payload) do
    size = byte_size(payload)

    conn
    |> put_resp_header("accept-ranges", "bytes")
    |> put_resp_header("content-type", content_type(format))
    |> put_resp_header("cache-control", "no-store")
    |> send_preview_binary(payload, size)
  end

  defp serve_preview(conn, {:memory, _preview}, _format),
    do: send_resp(conn, 404, "Preview not found")

  defp send_preview_binary(conn, payload, size) do
    case preview_range(conn, size) do
      :full ->
        conn
        |> put_resp_header("content-length", Integer.to_string(size))
        |> send_resp(200, payload)

      {:ok, offset, length, content_range} ->
        conn
        |> put_resp_header("content-range", content_range)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_resp(206, binary_part(payload, offset, length))

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp send_preview_file(conn, preview_path, size) do
    case preview_range(conn, size) do
      :full ->
        send_file(conn, 200, preview_path)

      {:ok, offset, length, content_range} ->
        conn
        |> put_resp_header("content-range", content_range)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(206, preview_path, offset, length)

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp preview_range(conn, size) do
    case get_req_header(conn, "range") do
      [] ->
        :full

      [range_header | _rest] ->
        parse_range_header(range_header, size)
    end
  end

  defp parse_range_header("bytes=" <> spec, size) do
    case String.split(spec, "-", parts: 2) do
      [start_part, end_part] ->
        build_range(start_part, end_part, size)

      _other ->
        :invalid
    end
  end

  defp parse_range_header(_other, _size), do: :invalid

  defp build_range("", "", _size), do: :invalid

  defp build_range("", end_part, size) do
    with {suffix_length, ""} <- Integer.parse(end_part),
         true <- suffix_length > 0 do
      length = min(suffix_length, size)
      offset = size - length
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, "", size) do
    with {offset, ""} <- Integer.parse(start_part),
         true <- offset < size do
      length = size - offset
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, end_part, size) do
    with {offset, ""} <- Integer.parse(start_part),
         {requested_end, ""} <- Integer.parse(end_part),
         true <- offset <= requested_end and offset < size do
      final_end = min(requested_end, size - 1)
      length = final_end - offset + 1
      {:ok, offset, length, "bytes #{offset}-#{final_end}/#{size}"}
    else
      _other -> :invalid
    end
  end
end
