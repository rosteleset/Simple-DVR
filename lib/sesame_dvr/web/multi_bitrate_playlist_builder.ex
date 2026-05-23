defmodule SesameDvr.Web.MultiBitratePlaylistBuilder do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.ArchiveStorage

  @min_sample_window 12
  @sample_window_multiplier 3

  def live_media_playlist(
        %Config{} = config,
        %MultiBitrateStream{} = stream,
        %Variant{} = variant,
        opts \\ []
      ) do
    with {:ok, snapshots} <- load_snapshots(config, stream),
         {:ok, common_edge} <- common_live_edge(snapshots, config),
         {:ok, snapshot} <- snapshot_for_variant(snapshots, variant),
         {:ok, selected_entries, fallback_media_sequence} <-
           synchronized_entries(snapshot, config, common_edge),
         {:ok, anchor_ms} <- playlist_anchor_ms(selected_entries, Keyword.get(opts, :anchor_ms)),
         media_sequence <-
           anchored_media_sequence(
             snapshot.entries,
             selected_entries,
             anchor_ms,
             fallback_media_sequence
           ),
         fragment_sequence <-
           fragment_sequence_base(config, variant, snapshot.entries, selected_entries, anchor_ms),
         playlist_entries <-
           config
           |> PlaylistEntries.build(variant.stream_name, selected_entries)
           |> with_segment_proxy_uris(stream, variant, anchor_ms, fragment_sequence)
           |> with_program_date_times(),
         {:ok, playlist} <-
           PlaylistBuilder.build_entries_checked(
             playlist_entries,
             :live,
             segment_duration(config),
             media_sequence
           ) do
      {:ok, insert_program_date_times(playlist, playlist_entries)}
    end
  end

  def live_media_anchors(%Config{} = config, %MultiBitrateStream{} = stream) do
    with {:ok, snapshots} <- load_snapshots(config, stream),
         {:ok, common_edge} <- common_live_edge(snapshots, config) do
      snapshots
      |> Enum.reduce_while({:ok, []}, fn snapshot, {:ok, acc} ->
        with {:ok, selected_entries, _media_sequence} <-
               synchronized_entries(snapshot, config, common_edge),
             {:ok, anchor_ms} <- playlist_anchor_ms(selected_entries, nil) do
          {:cont, {:ok, [{snapshot.variant.name, anchor_ms} | acc]}}
        else
          {:error, reason} -> {:halt, {:error, reason}}
        end
      end)
      |> case do
        {:ok, anchors} -> {:ok, common_anchor_map(anchors)}
        {:error, _reason} = error -> error
      end
    end
  end

  defp common_anchor_map(anchors) do
    common_anchor =
      anchors
      |> Enum.map(&elem(&1, 1))
      |> Enum.min()

    Map.new(anchors, fn {variant_name, _anchor_ms} -> {variant_name, common_anchor} end)
  end

  defp with_program_date_times(entries) do
    Enum.map(entries, fn entry ->
      case entry_program_date_time(entry) do
        nil -> entry
        program_date_time -> Map.put(entry, :program_date_time, program_date_time)
      end
    end)
  end

  defp with_segment_proxy_uris(
         entries,
         %MultiBitrateStream{} = stream,
         %Variant{} = variant,
         anchor_ms,
         fragment_sequence
       ) do
    entries
    |> Enum.map_reduce(fragment_sequence, fn entry, next_fragment_sequence ->
      base_time_us = segment_base_time_us(entry, anchor_ms)
      fragment_count = entry_fragment_count(entry)

      entry =
        case segment_proxy_uri(
               stream.name,
               variant.name,
               entry,
               base_time_us,
               next_fragment_sequence
             ) do
          nil ->
            entry

          segment_uri ->
            entry
            |> Map.put(:segment_uri, segment_uri)
            |> put_proxy_init_uri(segment_uri)
        end

      {entry, next_fragment_sequence + fragment_count}
    end)
    |> elem(0)
  end

  defp segment_proxy_uri(
         stream_name,
         variant_name,
         %{relative: relative} = entry,
         base_time_us,
         fragment_sequence
       )
       when is_binary(relative) and is_integer(base_time_us) and is_integer(fragment_sequence) do
    path =
      [
        "",
        encode_path_segment(stream_name),
        "hls-segment",
        encode_path_segment(variant_name),
        hls_relative(relative)
      ]
      |> Enum.join("/")

    query =
      [
        {"base_us", Integer.to_string(base_time_us)},
        {"frag_seq", Integer.to_string(fragment_sequence)}
      ]
      |> maybe_add_volume_query(entry)
      |> URI.encode_query()

    path <> "?" <> query
  end

  defp segment_proxy_uri(_stream_name, _variant_name, _entry, _base_time_us, _fragment_sequence),
    do: nil

  defp anchored_media_sequence(entries, selected_entries, anchor_ms, fallback_media_sequence)
       when is_integer(anchor_ms) and anchor_ms >= 0 do
    with first_entry when not is_nil(first_entry) <- List.first(selected_entries),
         first_ms when is_integer(first_ms) and first_ms >= anchor_ms <-
           entry_unix_ms(first_entry) do
      entries
      |> Enum.count(fn entry ->
        case entry_unix_ms(entry) do
          unix_ms when is_integer(unix_ms) -> unix_ms >= anchor_ms and unix_ms < first_ms
          _other -> false
        end
      end)
    else
      _other -> fallback_media_sequence
    end
  end

  defp anchored_media_sequence(_entries, _selected_entries, _anchor_ms, fallback_media_sequence),
    do: fallback_media_sequence

  defp fragment_sequence_base(config, variant, entries, selected_entries, anchor_ms)
       when is_integer(anchor_ms) and anchor_ms >= 0 do
    with first_entry when not is_nil(first_entry) <- List.first(selected_entries),
         first_ms when is_integer(first_ms) and first_ms >= anchor_ms <-
           entry_unix_ms(first_entry) do
      entries
      |> Enum.filter(fn entry ->
        case entry_unix_ms(entry) do
          unix_ms when is_integer(unix_ms) -> unix_ms >= anchor_ms and unix_ms < first_ms
          _other -> false
        end
      end)
      |> Enum.reduce(0, fn entry, acc ->
        acc + entry_fragment_count(config, variant, entry)
      end)
    else
      _other -> 0
    end
  end

  defp fragment_sequence_base(_config, _variant, _entries, _selected_entries, _anchor_ms), do: 0

  defp entry_fragment_count(%{fragment_count: fragment_count})
       when is_integer(fragment_count) and fragment_count > 0 do
    fragment_count
  end

  defp entry_fragment_count(_entry), do: 1

  defp entry_fragment_count(config, %Variant{} = variant, entry) do
    case entry_segment_path(config, variant, entry) do
      path when is_binary(path) ->
        case MP4SegmentInfo.for_file(path) do
          {:ok, %{fragment_count: fragment_count}}
          when is_integer(fragment_count) and fragment_count > 0 ->
            fragment_count

          _other ->
            1
        end

      _other ->
        1
    end
  end

  defp entry_segment_path(%Config{} = config, %Variant{stream_name: stream_name}, %{
         relative: relative,
         volume_id: volume_id
       })
       when is_binary(relative) and is_binary(volume_id) do
    case ArchiveStorage.volume(config, volume_id) do
      nil -> nil
      volume -> ArchiveStorage.segment_path(volume, stream_name, relative)
    end
  end

  defp entry_segment_path(%Config{} = config, %Variant{stream_name: stream_name}, %{
         relative: relative
       })
       when is_binary(relative) do
    Path.join([ArchiveStorage.segments_root(config), stream_name, relative])
  end

  defp entry_segment_path(_config, _variant, _entry), do: nil

  defp segment_base_time_us(entry, anchor_ms) when is_integer(anchor_ms) and anchor_ms >= 0 do
    case entry_unix_ms(entry) do
      unix_ms when is_integer(unix_ms) and unix_ms >= anchor_ms -> (unix_ms - anchor_ms) * 1_000
      unix_ms when is_integer(unix_ms) and unix_ms >= 0 -> 0
      _other -> 0
    end
  end

  defp segment_base_time_us(_entry, _anchor_ms), do: 0

  defp playlist_anchor_ms(_entries, anchor_ms) when is_integer(anchor_ms) and anchor_ms >= 0 do
    {:ok, anchor_ms}
  end

  defp playlist_anchor_ms(entries, _anchor_ms) do
    entries
    |> List.first()
    |> entry_unix_ms()
    |> case do
      anchor_ms when is_integer(anchor_ms) and anchor_ms >= 0 -> {:ok, anchor_ms}
      _other -> {:error, :variant_not_ready}
    end
  end

  defp entry_unix_ms(%{unix_ms: unix_ms}) when is_integer(unix_ms), do: unix_ms

  defp entry_unix_ms(%{unix: unix}) when is_integer(unix), do: unix * 1_000

  defp entry_unix_ms(%{unix: unix}) when is_float(unix), do: round(unix * 1_000)

  defp entry_unix_ms(%{relative: relative}) when is_binary(relative) do
    relative
    |> Path.basename()
    |> Timestamps.parse_segment_filename_unix_ms()
    |> case do
      {:ok, unix_ms} -> unix_ms
      {:error, _reason} -> nil
    end
  end

  defp entry_unix_ms(_entry), do: nil

  defp hls_relative(relative) do
    relative
    |> Path.split()
    |> Enum.map(&encode_path_segment/1)
    |> Enum.join("/")
    |> String.replace_suffix(".fmp4", ".mp4")
  end

  defp maybe_add_volume_query(params, %{volume_id: volume_id}) when is_binary(volume_id) do
    [{"volume", volume_id} | params]
  end

  defp maybe_add_volume_query(params, _entry), do: params

  defp put_proxy_init_uri(%{init_uri: init_uri} = entry, segment_uri) when is_binary(init_uri) do
    Map.put(entry, :init_uri, segment_uri <> "&init=1")
  end

  defp put_proxy_init_uri(entry, _segment_uri), do: entry

  defp encode_path_segment(segment), do: URI.encode(segment, &URI.char_unreserved?/1)

  defp entry_program_date_time(%{unix_ms: unix_ms}) when is_integer(unix_ms) and unix_ms >= 0 do
    format_program_date_time(unix_ms, :millisecond)
  end

  defp entry_program_date_time(%{unix: unix}) when is_integer(unix) and unix >= 0 do
    format_program_date_time(unix, :second)
  end

  defp entry_program_date_time(%{unix: unix}) when is_float(unix) and unix >= 0 do
    unix
    |> Kernel.*(1_000)
    |> round()
    |> format_program_date_time(:millisecond)
  end

  defp entry_program_date_time(_entry), do: nil

  defp format_program_date_time(value, unit) do
    case DateTime.from_unix(value, unit) do
      {:ok, date_time} -> DateTime.to_iso8601(date_time)
      {:error, _reason} -> nil
    end
  end

  defp insert_program_date_times(playlist, entries) when is_binary(playlist) do
    if String.contains?(playlist, "#EXT-X-PROGRAM-DATE-TIME:") do
      playlist
    else
      program_date_times = Enum.map(entries, &Map.get(&1, :program_date_time))

      {lines, _remaining_program_date_times} =
        playlist
        |> String.split("\n")
        |> Enum.map_reduce(program_date_times, fn
          "#EXTINF:" <> _ = line, [program_date_time | rest]
          when is_binary(program_date_time) ->
            {["#EXT-X-PROGRAM-DATE-TIME:" <> program_date_time, line], rest}

          "#EXTINF:" <> _ = line, [_missing | rest] ->
            {line, rest}

          line, remaining ->
            {line, remaining}
        end)

      lines
      |> List.flatten()
      |> Enum.join("\n")
    end
  end

  defp load_snapshots(%Config{} = config, %MultiBitrateStream{variants: variants}) do
    variants
    |> Enum.reduce_while({:ok, []}, fn %Variant{} = variant, {:ok, acc} ->
      case variant_snapshot(config, variant) do
        {:ok, snapshot} -> {:cont, {:ok, [snapshot | acc]}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, []} -> {:error, :no_variants}
      {:ok, snapshots} -> {:ok, Enum.reverse(snapshots)}
      {:error, _reason} = error -> error
    end
  end

  defp variant_snapshot(config, %Variant{stream_name: stream_name} = variant) do
    with {:ok, %Camera{}} <- Config.fetch_camera(config, stream_name),
         %{entries: entries, total_count: total_count} when is_list(entries) <-
           safe_live_entries(stream_name, sample_window(config)) do
      {:ok,
       %{
         variant: variant,
         entries: entries,
         total_count: total_count
       }}
    else
      :error -> {:error, :variant_stream_not_found}
      _other -> {:error, :variant_not_ready}
    end
  end

  defp safe_live_entries(stream_name, window) do
    SegmentIndex.live_entries(stream_name, window)
  rescue
    _error -> :error
  catch
    :exit, _reason -> :error
  end

  defp common_live_edge(snapshots, config) do
    snapshots
    |> Enum.map(&latest_entry_end(&1.entries, config))
    |> Enum.reduce_while({:ok, nil}, fn
      nil, _acc -> {:halt, {:error, :variant_not_ready}}
      edge, {:ok, nil} -> {:cont, {:ok, edge}}
      edge, {:ok, acc} -> {:cont, {:ok, min(edge, acc)}}
    end)
  end

  defp latest_entry_end([], _config), do: nil

  defp latest_entry_end(entries, config) do
    entries
    |> Enum.filter(&valid_entry_unix?/1)
    |> Enum.max_by(&entry_unix/1, fn -> nil end)
    |> case do
      nil -> nil
      entry -> entry_end(entry, config)
    end
  end

  defp snapshot_for_variant(snapshots, %Variant{name: variant_name}) do
    case Enum.find(snapshots, &(&1.variant.name == variant_name)) do
      nil -> {:error, :variant_not_found}
      snapshot -> {:ok, snapshot}
    end
  end

  defp synchronized_entries(%{entries: entries, total_count: total_count}, config, common_edge) do
    window_start = max(common_edge - target_window_seconds(config), 0.0)
    base_sequence = max(total_count - length(entries), 0)

    selected =
      entries
      |> Enum.with_index()
      |> Enum.filter(fn {entry, _index} ->
        entry_overlaps_window?(entry, config, window_start, common_edge)
      end)

    case selected do
      [] ->
        {:error, :variant_not_ready}

      selected ->
        media_sequence =
          selected
          |> List.first()
          |> elem(1)
          |> Kernel.+(base_sequence)

        {:ok, Enum.map(selected, &elem(&1, 0)), media_sequence}
    end
  end

  defp entry_overlaps_window?(entry, config, window_start, common_edge) do
    entry_start = entry_unix(entry)
    entry_end = entry_end(entry, config)

    is_number(entry_start) and is_number(entry_end) and entry_end > window_start and
      entry_start < common_edge
  end

  defp entry_end(entry, config) do
    case entry_unix(entry) do
      start when is_number(start) and start >= 0 -> start + entry_duration(entry, config)
      _other -> nil
    end
  end

  defp valid_entry_unix?(entry) do
    case entry_unix(entry) do
      unix when is_number(unix) and unix >= 0 -> true
      _other -> false
    end
  end

  defp entry_unix(%{unix: unix}) when is_integer(unix), do: unix * 1.0
  defp entry_unix(%{unix: unix}) when is_float(unix), do: unix
  defp entry_unix(_entry), do: nil

  defp entry_duration(%{duration: duration}, _config) when is_number(duration) and duration > 0 do
    duration * 1.0
  end

  defp entry_duration(_entry, config), do: segment_duration(config)

  defp sample_window(config) do
    live_window = live_window(config)
    max(live_window * @sample_window_multiplier, live_window + @min_sample_window)
  end

  defp target_window_seconds(config), do: live_window(config) * segment_duration(config)

  defp live_window(%Config{live_window: live_window})
       when is_integer(live_window) and live_window > 0 do
    live_window
  end

  defp live_window(_config), do: 1

  defp segment_duration(%Config{segment_duration: duration})
       when is_number(duration) and duration > 0 do
    duration * 1.0
  end

  defp segment_duration(_config), do: 1.0
end
