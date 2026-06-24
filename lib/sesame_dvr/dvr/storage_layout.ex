defmodule SesameDvr.DVR.StorageLayout do
  @moduledoc false

  alias SesameDvr.FallbackJournal
  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex
  alias SesameDvr.Storage.RawFileIO

  @hour_dir_regex ~r/^\d{2}$/
  @year_dir_regex ~r/^\d{4}$/
  @month_day_dir_regex ~r/^\d{2}$/
  @archive_fmp4_segment_regex ~r/^(\d+)\.fmp4$/i
  @hls_passthrough_segment_regex ~r/^(\d+)\.ts$/i

  def segment_file?(path) when is_binary(path) do
    basename = Path.basename(path)
    String.ends_with?(basename, ".fmp4") or String.ends_with?(basename, ".ts")
  end

  def segment_file?(_path), do: false

  def immutable_media_file?(path) when is_binary(path) do
    segment_file?(path)
  end

  def self_initializing?(%{layout: :archive_fmp4}), do: true
  def self_initializing?(%{relative: relative}), do: self_initializing?(relative)

  def self_initializing?(relative) when is_binary(relative) do
    case segment_entry_from_relative(relative) do
      {:ok, %{layout: :archive_fmp4}} -> true
      _other -> false
    end
  end

  def self_initializing?(_entry), do: false

  def segment_entry_from_path(camera_path, full_path)
      when is_binary(camera_path) and is_binary(full_path) do
    expanded_camera_path = Path.expand(camera_path)
    expanded_full_path = Path.expand(full_path)

    with true <- inside_root?(expanded_full_path, expanded_camera_path),
         true <- RawFileIO.regular?(expanded_full_path, source: :storage_layout_segment_regular),
         relative = Path.relative_to(expanded_full_path, expanded_camera_path),
         {:ok, entry} <- segment_entry_from_relative(relative) do
      {:ok, Map.put(entry, :full_path, expanded_full_path)}
    else
      _other -> :ignore
    end
  end

  def segment_entry_from_path(_camera_path, _full_path), do: :ignore

  def segment_entry_from_relative(relative) when is_binary(relative) do
    if hls_passthrough_relative?(relative) do
      segment_entry_from_relative_elixir(relative)
    else
      case NativeSegmentIndex.entry_from_relative(relative) do
        {:ok, entry} -> {:ok, entry}
        :ignore -> :ignore
        :error -> segment_entry_from_relative_fallback(relative)
      end
    end
  end

  def segment_entry_from_relative(_relative), do: :ignore

  defp segment_entry_from_relative_fallback(relative) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      FallbackJournal.record(
        :segment_index_relative_parser_elixir_fallback,
        "SegmentIndex native relative parser fallback",
        %{
          relative: relative,
          component: "segment_index"
        },
        key: {__MODULE__, :segment_index_relative_parser_elixir_fallback}
      )

      segment_entry_from_relative_elixir(relative)
    else
      {:error, :native_unavailable}
    end
  end

  defp segment_entry_from_relative_elixir(relative) do
    case Path.split(relative) do
      [year, month, day, hour_name, filename] ->
        archive_segment_entry(relative, year, month, day, hour_name, filename)

      _other ->
        :ignore
    end
  end

  def hour_key_from_relative(relative) when is_binary(relative) do
    case segment_entry_from_relative(relative) do
      {:ok, %{hour_key: hour_key}} -> hour_key
      _other -> nil
    end
  end

  def hour_key_from_relative(_relative), do: nil

  def valid_hour_key?(hour_key) when is_binary(hour_key) do
    archive_fmp4_hour_key?(hour_key)
  end

  def valid_hour_key?(_hour_key), do: false

  def list_hour_dirs(camera_path) when is_binary(camera_path) do
    camera_path
    |> archive_fmp4_hour_dirs()
    |> Enum.sort_by(& &1.hour_key)
  end

  def list_hour_dirs(_camera_path), do: []

  def hour_dir_for_key(camera_path, hour_key, opts \\ [])

  def hour_dir_for_key(camera_path, hour_key, opts)
      when is_binary(camera_path) and is_binary(hour_key) do
    source = Keyword.get(opts, :source, :storage_layout_hour_dir_for_key)

    with {:ok, hour_path} <- hour_path_for_key(camera_path, hour_key),
         {:ok, %{type: :directory} = stat} <-
           RawFileIO.stat_optional(hour_path, source: source) do
      {:ok,
       %{
         hour_key: hour_key,
         path: hour_path,
         metadata: hour_metadata_from_stat(stat)
       }}
    else
      _other -> :error
    end
  end

  def hour_dir_for_key(_camera_path, _hour_key, _opts), do: :error

  def hour_path_for_key(camera_path, hour_key)
      when is_binary(camera_path) and is_binary(hour_key) do
    if valid_hour_key?(hour_key) do
      {:ok, Path.join([camera_path | String.split(hour_key, "/", trim: true)])}
    else
      :error
    end
  end

  def hour_path_for_key(_camera_path, _hour_key), do: :error

  def recent_hour_keys do
    archive_fmp4_recent_hour_keys()
  end

  def hour_end_ms(hour_key) when is_binary(hour_key) do
    if archive_fmp4_hour_key?(hour_key),
      do: archive_fmp4_hour_end_ms(hour_key),
      else: {:error, :bad_hour}
  end

  def hour_end_ms(_hour_key), do: {:error, :bad_hour}

  def archive_fmp4_relative_for_unix(unix) when is_integer(unix) and unix >= 0 do
    archive_fmp4_relative_for_unix_ms(unix * 1_000)
  end

  def archive_fmp4_relative_for_unix(_unix), do: {:error, :bad_unix}

  def archive_fmp4_relative_for_unix_ms(unix_ms) when is_integer(unix_ms) and unix_ms >= 0 do
    case archive_fmp4_target_parts_for_unix_ms(unix_ms) do
      {:ok, %{relative: relative}} -> {:ok, relative}
      {:error, _reason} = error -> error
    end
  end

  def archive_fmp4_relative_for_unix_ms(_unix_ms), do: {:error, :bad_unix}

  def archive_fmp4_target_parts_for_unix_ms(unix_ms)
      when is_integer(unix_ms) and unix_ms >= 0 do
    case DateTime.from_unix(unix_ms, :millisecond) do
      {:ok, datetime} ->
        hour_key =
          pad(datetime.year, 4) <>
            "/" <> pad(datetime.month) <> "/" <> pad(datetime.day) <> "/" <> pad(datetime.hour)

        filename = "#{unix_ms}.fmp4"

        {:ok,
         %{
           hour_key: hour_key,
           filename: filename,
           relative: hour_key <> "/" <> filename
         }}

      {:error, _reason} ->
        {:error, :bad_unix}
    end
  end

  def archive_fmp4_target_parts_for_unix_ms(_unix_ms), do: {:error, :bad_unix}

  def hls_passthrough_target_parts_for_unix_ms(unix_ms)
      when is_integer(unix_ms) and unix_ms >= 0 do
    case archive_fmp4_target_parts_for_unix_ms(unix_ms) do
      {:ok, %{hour_key: hour_key}} ->
        filename = "#{unix_ms}.ts"

        {:ok,
         %{
           hour_key: hour_key,
           filename: filename,
           relative: hour_key <> "/" <> filename
         }}

      {:error, _reason} = error ->
        error
    end
  end

  def hls_passthrough_target_parts_for_unix_ms(_unix_ms), do: {:error, :bad_unix}

  def entry_sort_key(%{unix: unix, relative: relative}) when is_integer(unix) do
    {unix, relative}
  end

  def entry_sort_key(%{relative: relative}), do: {0, relative}
  def entry_sort_key(_entry), do: {0, ""}

  defp archive_segment_entry(relative, year, month, day, hour_name, filename) do
    case archive_fmp4_entry(relative, year, month, day, hour_name, filename) do
      :ignore -> hls_passthrough_entry(relative, year, month, day, hour_name, filename)
      result -> result
    end
  end

  defp archive_fmp4_entry(relative, year, month, day, hour_name, filename) do
    with true <- year_dir?(year),
         true <- month_day_dir?(month),
         true <- month_day_dir?(day),
         true <- hour_dir?(hour_name),
         {:ok, _date} <- valid_date(year, month, day),
         {:ok, unix_ms} <- archive_fmp4_unix_ms(filename) do
      {:ok,
       %{
         layout: :archive_fmp4,
         relative: relative,
         unix: div(unix_ms, 1_000),
         unix_ms: unix_ms,
         hour_key: Path.join([year, month, day, hour_name])
       }}
    else
      _other -> :ignore
    end
  end

  defp hls_passthrough_entry(relative, year, month, day, hour_name, filename) do
    with true <- year_dir?(year),
         true <- month_day_dir?(month),
         true <- month_day_dir?(day),
         true <- hour_dir?(hour_name),
         {:ok, _date} <- valid_date(year, month, day),
         {:ok, unix_ms} <- hls_passthrough_unix_ms(filename) do
      {:ok,
       %{
         layout: :hls_passthrough,
         relative: relative,
         unix: div(unix_ms, 1_000),
         unix_ms: unix_ms,
         hour_key: Path.join([year, month, day, hour_name])
       }}
    else
      _other -> :ignore
    end
  end

  defp archive_fmp4_hour_dirs(camera_path) do
    if RawFileIO.dir?(camera_path, source: :storage_layout_camera_dir) do
      camera_path
      |> safe_ls()
      |> Enum.flat_map(fn year ->
        year_path = Path.join(camera_path, year)

        with true <- year_dir?(year),
             {:ok, %{type: :directory}} <-
               RawFileIO.stat_optional(year_path, source: :storage_layout_year_dir) do
          year_path
          |> safe_ls()
          |> Enum.flat_map(&archive_fmp4_month_dirs(year_path, year, &1))
        else
          _other -> []
        end
      end)
    else
      []
    end
  end

  defp archive_fmp4_month_dirs(year_path, year, month) do
    month_path = Path.join(year_path, month)

    with true <- month_day_dir?(month),
         {:ok, %{type: :directory}} <-
           RawFileIO.stat_optional(month_path, source: :storage_layout_month_dir) do
      month_path
      |> safe_ls()
      |> Enum.flat_map(&archive_fmp4_day_dirs(month_path, year, month, &1))
    else
      _other -> []
    end
  end

  defp archive_fmp4_day_dirs(month_path, year, month, day) do
    day_path = Path.join(month_path, day)

    with true <- month_day_dir?(day),
         {:ok, _date} <- valid_date(year, month, day),
         {:ok, %{type: :directory}} <-
           RawFileIO.stat_optional(day_path, source: :storage_layout_day_dir) do
      day_path
      |> safe_ls()
      |> Enum.flat_map(&archive_fmp4_hour_dir(day_path, year, month, day, &1))
    else
      _other -> []
    end
  end

  defp archive_fmp4_hour_dir(day_path, year, month, day, hour_name) do
    hour_path = Path.join(day_path, hour_name)
    hour_key = Path.join([year, month, day, hour_name])

    with true <- hour_dir?(hour_name),
         {:ok, %{type: :directory} = stat} <-
           RawFileIO.stat_optional(hour_path, source: :storage_layout_hour_dir) do
      [%{hour_key: hour_key, path: hour_path, metadata: hour_metadata_from_stat(stat)}]
    else
      _other -> []
    end
  end

  defp archive_fmp4_recent_hour_keys do
    now = DateTime.utc_now() |> DateTime.truncate(:second)

    [DateTime.add(now, -3_600, :second), now]
    |> Enum.map(&archive_fmp4_hour_key/1)
  end

  defp archive_fmp4_hour_key(%DateTime{} = datetime) do
    Path.join([
      pad(datetime.year, 4),
      pad(datetime.month),
      pad(datetime.day),
      pad(datetime.hour)
    ])
  end

  defp archive_fmp4_hour_end_ms(hour_key) do
    with [year, month, day, hour_name] <- String.split(hour_key, "/", trim: true),
         {:ok, naive} <- naive_hour_end(year, month, day, hour_name),
         {:ok, datetime} <- DateTime.from_naive(naive, "Etc/UTC") do
      {:ok, DateTime.to_unix(datetime, :millisecond) + 999}
    else
      _other -> {:error, :bad_hour}
    end
  end

  defp naive_hour_end(year, month, day, hour_name) do
    with {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day),
         {hour, ""} <- Integer.parse(hour_name) do
      NaiveDateTime.new(year, month, day, hour, 59, 59)
    else
      _other -> {:error, :bad_hour}
    end
  end

  defp archive_fmp4_hour_key?(hour_key) do
    case String.split(hour_key, "/", trim: true) do
      [year, month, day, hour_name] ->
        year_dir?(year) and month_day_dir?(month) and month_day_dir?(day) and
          hour_dir?(hour_name) and match?({:ok, _date}, valid_date(year, month, day))

      _other ->
        false
    end
  end

  defp archive_fmp4_unix_ms(filename) do
    case Regex.run(@archive_fmp4_segment_regex, filename, capture: :all_but_first) do
      [raw] ->
        case Integer.parse(raw) do
          {unix_ms, ""} when unix_ms >= 0 -> {:ok, unix_ms}
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp hls_passthrough_unix_ms(filename) do
    case Regex.run(@hls_passthrough_segment_regex, filename, capture: :all_but_first) do
      [raw] ->
        case Integer.parse(raw) do
          {unix_ms, ""} when unix_ms >= 0 -> {:ok, unix_ms}
          _other -> :error
        end

      _other ->
        :error
    end
  end

  defp hls_passthrough_relative?(relative) when is_binary(relative),
    do: String.ends_with?(String.downcase(relative), ".ts")

  defp valid_date(year, month, day) do
    with {year, ""} <- Integer.parse(year),
         {month, ""} <- Integer.parse(month),
         {day, ""} <- Integer.parse(day) do
      Date.new(year, month, day)
    else
      _other -> {:error, :bad_date}
    end
  end

  defp hour_metadata_from_stat(stat) do
    %{mtime: stat.mtime, size: stat.size}
  end

  defp inside_root?(full_path, expanded_root) do
    full_path == expanded_root or String.starts_with?(full_path, expanded_root <> "/")
  end

  defp year_dir?(value), do: is_binary(value) and Regex.match?(@year_dir_regex, value)
  defp month_day_dir?(value), do: is_binary(value) and Regex.match?(@month_day_dir_regex, value)
  defp hour_dir?(value), do: is_binary(value) and Regex.match?(@hour_dir_regex, value)

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :storage_layout_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp pad(value, size \\ 2) do
    value
    |> Integer.to_string()
    |> String.pad_leading(size, "0")
  end
end
