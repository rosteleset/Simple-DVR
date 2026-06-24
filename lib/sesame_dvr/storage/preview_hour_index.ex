defmodule SesameDvr.Storage.PreviewHourIndex do
  @moduledoc false

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.IndexNaming
  alias SesameDvr.Storage.IndexWriteBudget
  alias SesameDvr.Storage.PreviewIndexCache
  alias SesameDvr.Storage.RawFileIO

  @version 1
  @filename ".preview_index.term"
  @filename_prefix ".preview_index."
  @filename_suffix ".term"
  @preview_filename_regex ~r/^(\d+)_preview\.(mp4|jpg)$/

  def filename(opts \\ []), do: filename_for_writer_id(Keyword.get(opts, :writer_id))

  def path(preview_dir, opts \\ []) when is_binary(preview_dir) do
    Path.join(preview_dir, filename(opts))
  end

  def paths(preview_dir) when is_binary(preview_dir) do
    PreviewIndexCache.get_or_list_paths(:preview_hour_index_paths, preview_dir, fn ->
      preview_dir
      |> safe_ls()
      |> Enum.map(&Path.join(preview_dir, &1))
      |> Enum.filter(&preview_index_term_path?/1)
      |> Enum.sort_by(&index_path_sort_key/1)
    end)
  end

  def load(preview_dir, opts \\ []) when is_binary(preview_dir) do
    preview_dir
    |> paths()
    |> Enum.flat_map(fn index_path ->
      case load_index_path(index_path, opts) do
        {:ok, index} -> [{index_path, index}]
        :error -> []
      end
    end)
    |> case do
      [] -> :error
      [{_path, index}] -> {:ok, index}
      loaded_indexes -> {:ok, merge_loaded_indexes(loaded_indexes, opts)}
    end
  end

  def save(preview_dir, index, opts \\ []) when is_binary(preview_dir) and is_map(index) do
    writer_id = Keyword.get(opts, :writer_id)

    index =
      index
      |> Map.put(:version, @version)
      |> Map.put(:writer_id, writer_id)
      |> Map.put_new(:updated_at_unix, System.system_time(:second))

    index_path = path(preview_dir, writer_id: writer_id)
    tmp_path = RawFileIO.tmp_path(index_path)
    payload = encode(index, Keyword.get(opts, :compression_level, 6))
    raw_opts = raw_source_opts(opts, :preview_hour_index_save)

    with :ok <- IndexWriteBudget.charge(opts, :preview_hour_index, byte_size(payload)),
         :ok <- write_tmp_index(preview_dir, tmp_path, payload, raw_opts),
         :ok <- RawFileIO.rename(tmp_path, index_path, raw_opts) do
      PreviewIndexCache.put_loaded(index_path, {:ok, index}, raw_opts)

      PreviewIndexCache.remember_listed_path(
        :preview_hour_index_paths,
        preview_dir,
        index_path,
        raw_opts
      )

      {:ok, index}
    else
      {:error, _reason} = error ->
        _ = RawFileIO.rm(tmp_path, raw_opts)
        error
    end
  end

  def build(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(preview_dir) do
    writer_id =
      Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)

    previews =
      preview_dir
      |> safe_ls()
      |> Enum.flat_map(&preview_entry_from_filename(volume, preview_dir, &1))
      |> Enum.sort_by(&{&1.unix_ms, Atom.to_string(&1.format), &1.path})

    %{
      version: @version,
      volume_id: volume.id,
      writer_id: writer_id,
      camera: camera_name,
      hour_key: hour_key,
      updated_at_unix: System.system_time(:second),
      preview_dir: Path.relative_to(preview_dir, volume.root),
      counts: counts_by_format(previews),
      from_unix_ms: previews_from_unix_ms(previews),
      to_unix_ms: previews_to_unix_ms(previews),
      latest_by_format: latest_by_format(previews),
      previews: previews
    }
  end

  def rebuild(%Volume{} = volume, camera_name, hour_key, preview_dir, opts \\ []) do
    index = build(volume, camera_name, hour_key, preview_dir, opts)

    save(
      preview_dir,
      index,
      opts |> Keyword.put_new(:writer_id, index.writer_id) |> raw_io_opts(volume)
    )
  end

  def upsert_preview(%Volume{} = volume, camera_name, hour_key, preview_path, attrs, opts \\ [])
      when is_binary(camera_name) and is_binary(hour_key) and is_binary(preview_path) and
             is_map(attrs) do
    preview_dir = Path.dirname(preview_path)

    writer_id =
      Keyword.get_lazy(opts, :writer_id, fn -> HourIndex.writer_id_for_volume(volume) end)

    index =
      case load(preview_dir, opts) do
        {:ok, index} ->
          index

        :error ->
          build(
            volume,
            camera_name,
            hour_key,
            preview_dir,
            Keyword.put(opts, :writer_id, writer_id)
          )
      end

    entry = preview_entry(volume, preview_path, attrs)

    previews =
      index
      |> Map.get(:previews, [])
      |> Enum.reject(&preview_same_identity?(&1, entry))
      |> Kernel.++([entry])
      |> Enum.sort_by(&{&1.unix_ms, Atom.to_string(&1.format), &1.path})

    index =
      index
      |> Map.put(:volume_id, volume.id)
      |> Map.put(:writer_id, writer_id)
      |> Map.put(:camera, camera_name)
      |> Map.put(:hour_key, hour_key)
      |> Map.put(:updated_at_unix, System.system_time(:second))
      |> Map.put(:preview_dir, Path.relative_to(preview_dir, volume.root))
      |> Map.put(:counts, counts_by_format(previews))
      |> Map.put(:from_unix_ms, previews_from_unix_ms(previews))
      |> Map.put(:to_unix_ms, previews_to_unix_ms(previews))
      |> Map.put(:latest_by_format, latest_by_format(previews))
      |> Map.put(:previews, previews)

    save(preview_dir, index,
      writer_id: writer_id,
      compression_level: Keyword.get(opts, :compression_level, 0),
      index_write_budget: Keyword.get(opts, :index_write_budget),
      io_lane: Keyword.get(opts, :io_lane, :preview),
      io_volume: Keyword.get(opts, :io_volume, volume)
    )
  end

  defp raw_io_opts(opts, volume) do
    opts
    |> Keyword.put_new(:io_lane, :preview)
    |> Keyword.put_new(:io_volume, volume)
  end

  defp preview_entry_from_filename(%Volume{} = volume, preview_dir, filename) do
    case Regex.run(@preview_filename_regex, filename, capture: :all_but_first) do
      [unix_ms, extension] ->
        with {unix_ms, ""} <- Integer.parse(unix_ms),
             {:ok, stat} <-
               RawFileIO.stat_optional(Path.join(preview_dir, filename),
                 source: :preview_hour_index_entry_stat
               ),
             {:ok, format} <- preview_format(extension) do
          [
            %{
              unix_ms: unix_ms,
              format: format,
              path: Path.relative_to(Path.join(preview_dir, filename), volume.root),
              size: stat.size,
              mtime: stat.mtime,
              status: :ready
            }
          ]
        else
          _other -> []
        end

      _other ->
        []
    end
  end

  defp preview_entry(%Volume{} = volume, preview_path, attrs) do
    stat =
      case RawFileIO.stat_optional(preview_path, source: :preview_hour_index_preview_stat) do
        {:ok, stat} -> stat
        {:error, _reason} -> nil
        _missing -> nil
      end

    %{
      unix_ms: Map.fetch!(attrs, :unix_ms),
      format: Map.fetch!(attrs, :format),
      path: Path.relative_to(preview_path, volume.root),
      source_segment_unix_ms: Map.get(attrs, :source_segment_unix_ms),
      source_segment_path: Map.get(attrs, :source_segment_path),
      settings_hash: Map.get(attrs, :settings_hash),
      size: if(stat, do: stat.size),
      mtime: if(stat, do: stat.mtime),
      status: :ready
    }
    |> drop_nil_values()
  end

  defp preview_same_identity?(left, right) do
    Map.get(left, :unix_ms) == Map.get(right, :unix_ms) and
      Map.get(left, :format) == Map.get(right, :format)
  end

  defp preview_format("mp4"), do: {:ok, :mp4}
  defp preview_format("jpg"), do: {:ok, :jpg}
  defp preview_format(_extension), do: :error

  defp counts_by_format(previews) do
    %{
      mp4: Enum.count(previews, &(&1.format == :mp4)),
      jpg: Enum.count(previews, &(&1.format == :jpg))
    }
  end

  defp latest_by_format(previews) do
    previews
    |> Enum.group_by(& &1.format)
    |> Map.new(fn {format, entries} ->
      {format, Enum.max_by(entries, & &1.unix_ms)}
    end)
  end

  defp previews_from_unix_ms(previews) do
    previews |> Enum.map(& &1.unix_ms) |> Enum.min(fn -> nil end)
  end

  defp previews_to_unix_ms(previews) do
    previews |> Enum.map(& &1.unix_ms) |> Enum.max(fn -> nil end)
  end

  defp merge_loaded_indexes(loaded_indexes, _opts) do
    indexes = Enum.map(loaded_indexes, fn {_path, index} -> index end)

    previews =
      indexes
      |> Enum.flat_map(&Map.get(&1, :previews, []))
      |> Enum.reduce(%{}, fn entry, acc ->
        Map.put(acc, {entry.unix_ms, entry.format}, entry)
      end)
      |> Map.values()
      |> Enum.sort_by(&{&1.unix_ms, Atom.to_string(&1.format), &1.path})

    base = List.first(indexes) || %{}

    base
    |> Map.put(:version, @version)
    |> Map.put(:updated_at_unix, System.system_time(:second))
    |> Map.put(:counts, counts_by_format(previews))
    |> Map.put(:from_unix_ms, previews_from_unix_ms(previews))
    |> Map.put(:to_unix_ms, previews_to_unix_ms(previews))
    |> Map.put(:latest_by_format, latest_by_format(previews))
    |> Map.put(:previews, previews)
  end

  defp preview_index_term_path?(path) do
    name = Path.basename(path)

    name == @filename or
      (String.starts_with?(name, @filename_prefix) and String.ends_with?(name, @filename_suffix))
  end

  defp index_path_sort_key(path) do
    case Path.basename(path) do
      @filename -> {0, @filename}
      name -> {1, name}
    end
  end

  defp load_index_path(index_path, opts) do
    with {:ok, index} <-
           PreviewIndexCache.get_or_load(
             index_path,
             fn ->
               with {:ok, body} <-
                      RawFileIO.read(index_path, source: :preview_hour_index_load),
                    {:ok, index} <- decode(body) do
                 {:ok, index}
               else
                 _other -> :error
               end
             end,
             opts
           ),
         :ok <- validate(index) do
      {:ok, index}
    else
      _other -> :error
    end
  end

  defp validate(%{previews: previews}) when is_list(previews), do: :ok
  defp validate(_index), do: :error

  defp filename_for_writer_id(writer_id),
    do: IndexNaming.filename(@filename, @filename_prefix, @filename_suffix, writer_id)

  defp encode(index, compression_level)
       when is_integer(compression_level) and compression_level > 0,
       do: :erlang.term_to_binary(index, compressed: min(compression_level, 9))

  defp encode(index, _compression_level), do: :erlang.term_to_binary(index)

  defp write_tmp_index(preview_dir, tmp_path, payload, opts) do
    if Keyword.get(opts, :assume_index_dir_exists, false) do
      write_tmp_index_assuming_dir(preview_dir, tmp_path, payload, opts)
    else
      with :ok <- RawFileIO.mkdir_p(preview_dir, opts) do
        RawFileIO.write(tmp_path, payload, opts)
      end
    end
  end

  defp write_tmp_index_assuming_dir(preview_dir, tmp_path, payload, opts) do
    case RawFileIO.write(tmp_path, payload, opts) do
      :ok ->
        :ok

      {:error, :enoent} ->
        with :ok <- RawFileIO.mkdir_p(preview_dir, opts) do
          RawFileIO.write(tmp_path, payload, opts)
        end

      {:error, _reason} = error ->
        error
    end
  end

  defp decode(body) do
    case :erlang.binary_to_term(body) do
      %{version: @version} = index -> {:ok, index}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :preview_hour_index_safe_ls) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp raw_source_opts(opts, source) do
    Keyword.put_new(opts, :source, source)
  end

  defp drop_nil_values(map), do: Map.reject(map, fn {_key, value} -> is_nil(value) end)
end
