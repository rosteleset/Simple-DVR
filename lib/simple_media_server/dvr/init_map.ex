defmodule SimpleMediaServer.DVR.InitMap do
  @moduledoc false

  alias SimpleMediaServer.Profiling
  alias SimpleMediaServer.DVR.Timestamps

  @cache_table :simple_media_server_init_map_cache
  @current_init_filename "init.mp4"
  @init_map_filename "init_map.json"

  def resolver(dvr_root, camera_name) when is_binary(camera_name) do
    Profiling.span("dvr.init_map.resolver", %{camera: camera_name}, fn ->
      %{
        dvr_root: dvr_root,
        camera_name: camera_name,
        ranges: persisted_ranges_or_empty(dvr_root, camera_name)
      }
    end)
  end

  def init_uri_for_segment(%{camera_name: camera_name, ranges: ranges}, unix)
      when is_integer(unix) and unix >= 0 do
    case init_file_for_segment(ranges, unix) do
      nil -> default_init_uri(camera_name)
      init_file -> init_uri(camera_name, init_file)
    end
  end

  def init_uri_for_segment(dvr_root, camera_name, unix) when is_binary(camera_name) do
    dvr_root
    |> resolver(camera_name)
    |> init_uri_for_segment(unix)
  end

  def init_path_for_segment(%{dvr_root: dvr_root, camera_name: camera_name, ranges: ranges}, unix)
      when is_integer(unix) and unix >= 0 do
    case init_file_for_segment(ranges, unix) do
      nil -> default_init_path(dvr_root, camera_name)
      init_file -> init_path(dvr_root, camera_name, init_file)
    end
  end

  def init_path_for_segment(dvr_root, camera_name, unix) when is_binary(camera_name) do
    dvr_root
    |> resolver(camera_name)
    |> init_path_for_segment(unix)
  end

  def default_init_uri(camera_name), do: init_uri(camera_name, @current_init_filename)

  def default_init_path(dvr_root, camera_name) do
    init_path(dvr_root, camera_name, @current_init_filename)
  end

  def epoch_filename(from_unix) when is_integer(from_unix) and from_unix >= 0 do
    "init-#{from_unix}.mp4"
  end

  def load(dvr_root, camera_name) when is_binary(camera_name) do
    with {:ok, ranges} <- load_persisted_ranges(dvr_root, camera_name) do
      {:ok, Enum.map(ranges, &decorate_range(&1, dvr_root, camera_name))}
    else
      {:error, :enoent} -> :error
      {:error, _reason} -> :error
    end
  end

  def bootstrap_legacy_epoch(dvr_root, camera_name) when is_binary(camera_name) do
    camera_path = camera_path(dvr_root, camera_name)
    init_map_path = init_map_path(dvr_root, camera_name)
    current_init_path = default_init_path(dvr_root, camera_name)

    with :ok <- File.mkdir_p(camera_path) do
      cond do
        File.exists?(init_map_path) ->
          :ok

        not File.exists?(current_init_path) ->
          :ok

        true ->
          case earliest_segment_unix(camera_path) do
            nil ->
              :ok

            from ->
              init_filename = epoch_filename(from)
              persisted_path = init_path(dvr_root, camera_name, init_filename)

              with :ok <- copy_if_missing(current_init_path, persisted_path),
                   :ok <-
                     write_persisted_ranges(
                       dvr_root,
                       camera_name,
                       [%{from: from, to: nil, init: init_filename}]
                     ) do
                :ok
              end
          end
      end
    end
  end

  def start_epoch(dvr_root, camera_name, requested_from)
      when is_binary(camera_name) and is_integer(requested_from) and requested_from >= 0 do
    with :ok <- bootstrap_legacy_epoch(dvr_root, camera_name),
         {:ok, persisted_ranges} <- load_or_default(dvr_root, camera_name),
         from = next_epoch_from(persisted_ranges, requested_from),
         init_filename = epoch_filename(from),
         updated_ranges = roll_ranges_forward(persisted_ranges, from, init_filename),
         :ok <- write_persisted_ranges(dvr_root, camera_name, updated_ranges),
         :ok <- point_current_init(dvr_root, camera_name, init_filename) do
      {:ok, %{from: from, init_filename: init_filename}}
    end
  end

  defp init_file_for_segment(ranges, unix) when is_list(ranges) do
    with %{init: init_file} <- Enum.find(ranges, &matches_unix?(&1, unix)) do
      init_file
    else
      _other -> nil
    end
  end

  defp load_or_default(dvr_root, camera_name) do
    case load_persisted_ranges(dvr_root, camera_name) do
      {:ok, ranges} -> {:ok, ranges}
      {:error, :enoent} -> {:ok, []}
      {:error, reason} -> {:error, reason}
    end
  end

  defp load_persisted_ranges(dvr_root, camera_name) do
    path = init_map_path(dvr_root, camera_name)

    ensure_cache_table()

    case File.stat(path, time: :posix) do
      {:ok, %File.Stat{} = stat} ->
        version = cache_version(stat)

        case cache_lookup(path) do
          [{^path, ^version, result}] ->
            Profiling.span(
              "dvr.init_map.load_persisted_ranges.cache_hit",
              %{camera: camera_name, path: path},
              fn -> result end
            )

          _other ->
            Profiling.span(
              "dvr.init_map.load_persisted_ranges.cache_miss",
              %{camera: camera_name, path: path},
              fn ->
                result = load_persisted_ranges_from_disk(path)
                cache_insert({path, version, result})
                result
              end
            )
        end

      {:error, :enoent} ->
        {:error, :enoent}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp load_persisted_ranges_from_disk(path) do
    Profiling.span("dvr.init_map.load_persisted_ranges_from_disk", %{path: path}, fn ->
      with {:ok, body} <-
             Profiling.span("dvr.init_map.file_read", %{path: path}, fn -> File.read(path) end),
           {:ok, decoded} <-
             Profiling.span("dvr.init_map.json_decode", %{path: path}, fn ->
               Jason.decode(body)
             end),
           true <- is_list(decoded) do
        {:ok,
         decoded
         |> Enum.flat_map(&decode_persisted_range/1)
         |> Enum.sort_by(& &1.from, :desc)}
      else
        false -> {:error, :invalid_init_map}
        {:error, reason} -> {:error, reason}
        _other -> {:error, :invalid_init_map}
      end
    end)
  end

  defp decode_persisted_range(%{"from" => from, "init" => init_file} = raw)
       when is_integer(from) and is_binary(init_file) do
    if safe_init_filename?(init_file) do
      [
        %{
          from: from,
          to: decode_to(Map.get(raw, "to")),
          init: init_file
        }
      ]
    else
      []
    end
  end

  defp decode_persisted_range(_other), do: []

  defp decorate_range(%{from: from, to: to, init: init_file}, dvr_root, camera_name) do
    %{
      from: from,
      to: to,
      init: init_file,
      init_uri: init_uri(camera_name, init_file),
      init_path: init_path(dvr_root, camera_name, init_file)
    }
  end

  defp next_epoch_from([], requested_from), do: requested_from

  defp next_epoch_from([%{from: latest_from} | _rest], requested_from) do
    if requested_from > latest_from, do: requested_from, else: latest_from + 1
  end

  defp roll_ranges_forward(ranges, from, init_filename) do
    ranges
    |> Enum.map(fn
      %{to: nil, from: existing_from} = range when existing_from < from ->
        %{range | to: from - 1}

      range ->
        range
    end)
    |> Enum.reject(&(&1.from == from))
    |> Kernel.++([%{from: from, to: nil, init: init_filename}])
    |> Enum.sort_by(& &1.from, :desc)
  end

  defp write_persisted_ranges(dvr_root, camera_name, ranges) do
    camera_path = camera_path(dvr_root, camera_name)
    path = init_map_path(dvr_root, camera_name)
    tmp_path = path <> ".tmp"

    payload =
      ranges
      |> Enum.map(fn %{from: from, to: to, init: init_file} ->
        base = %{"from" => from, "init" => init_file}
        if is_nil(to), do: base, else: Map.put(base, "to", to)
      end)
      |> Jason.encode_to_iodata!(pretty: true)

    with :ok <- File.mkdir_p(camera_path),
         :ok <- File.write(tmp_path, payload),
         :ok <- File.rename(tmp_path, path) do
      cache_persisted_ranges(path, {:ok, ranges})
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  defp point_current_init(dvr_root, camera_name, init_filename) do
    current_path = default_init_path(dvr_root, camera_name)

    case File.rm(current_path) do
      :ok -> :ok
      {:error, :enoent} -> :ok
      {:error, _reason} = error -> error
    end
    |> case do
      :ok -> File.ln_s(init_filename, current_path)
      {:error, _reason} = error -> error
    end
    |> case do
      :ok -> :ok
      {:error, :eexist} -> :ok
      {:error, reason} -> {:error, {:current_init_link_failed, reason}}
    end
  end

  defp earliest_segment_unix(camera_path) do
    camera_path
    |> Path.join("*/*/*.m4s")
    |> Path.wildcard()
    |> Enum.reduce(nil, fn segment_path, earliest ->
      case Timestamps.parse_segment_filename(Path.basename(segment_path)) do
        {:ok, unix} when is_nil(earliest) -> unix
        {:ok, unix} -> min(unix, earliest)
        _other -> earliest
      end
    end)
  end

  defp copy_if_missing(source_path, target_path) do
    if File.exists?(target_path) do
      :ok
    else
      File.cp(source_path, target_path)
    end
  end

  defp matches_unix?(%{from: from, to: nil}, unix), do: unix >= from
  defp matches_unix?(%{from: from, to: to}, unix), do: unix >= from and unix <= to

  defp decode_to(value) when is_integer(value), do: value
  defp decode_to(_value), do: nil

  defp init_map_path(dvr_root, camera_name) do
    Path.join([dvr_root, camera_name, @init_map_filename])
  end

  defp camera_path(dvr_root, camera_name) do
    Path.join(dvr_root, camera_name)
  end

  defp init_uri(camera_name, init_file), do: "/dvr/#{camera_name}/#{init_file}"

  defp init_path(dvr_root, camera_name, init_file) do
    Path.join([dvr_root, camera_name, init_file])
  end

  defp persisted_ranges_or_empty(dvr_root, camera_name) do
    case load_persisted_ranges(dvr_root, camera_name) do
      {:ok, ranges} -> ranges
      _other -> []
    end
  end

  defp cache_persisted_ranges(path, result) do
    ensure_cache_table()

    case File.stat(path, time: :posix) do
      {:ok, %File.Stat{} = stat} ->
        cache_insert({path, cache_version(stat), result})
        :ok

      _other ->
        :ok
    end
  end

  defp ensure_cache_table do
    case :ets.whereis(@cache_table) do
      :undefined ->
        try do
          :ets.new(@cache_table, [:named_table, :public, read_concurrency: true])
        rescue
          ArgumentError -> @cache_table
        end

      _tid ->
        @cache_table
    end

    :ok
  end

  defp cache_lookup(path) do
    ensure_cache_table()

    try do
      :ets.lookup(@cache_table, path)
    rescue
      ArgumentError ->
        ensure_cache_table()
        cache_lookup_or_empty(path)
    end
  end

  defp cache_lookup_or_empty(path) do
    try do
      :ets.lookup(@cache_table, path)
    rescue
      ArgumentError -> []
    end
  end

  defp cache_insert(record) do
    ensure_cache_table()

    try do
      :ets.insert(@cache_table, record)
      :ok
    rescue
      ArgumentError ->
        ensure_cache_table()
        cache_insert_or_ignore(record)
    end
  end

  defp cache_insert_or_ignore(record) do
    try do
      :ets.insert(@cache_table, record)
      :ok
    rescue
      ArgumentError -> :ok
    end
  end

  defp cache_version(%File.Stat{mtime: mtime, ctime: ctime, size: size, inode: inode}) do
    {mtime, ctime, size, inode}
  end

  defp safe_init_filename?(value) do
    value != "" and Path.basename(value) == value and not String.contains?(value, "/")
  end
end
