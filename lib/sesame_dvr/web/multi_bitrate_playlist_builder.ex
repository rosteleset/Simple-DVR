defmodule SesameDvr.Web.MultiBitratePlaylistBuilder do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.MultiBitrateStream
  alias SesameDvr.Config.MultiBitrateStream.Variant
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.SegmentIndex

  @min_sample_window 12
  @sample_window_multiplier 3

  def live_media_playlist(
        %Config{} = config,
        %MultiBitrateStream{} = stream,
        %Variant{} = variant
      ) do
    with {:ok, snapshots} <- load_snapshots(config, stream),
         {:ok, common_edge} <- common_live_edge(snapshots, config),
         {:ok, snapshot} <- snapshot_for_variant(snapshots, variant),
         {:ok, selected_entries, media_sequence} <-
           synchronized_entries(snapshot, config, common_edge),
         playlist_entries <-
           config
           |> PlaylistEntries.build(variant.stream_name, selected_entries)
           |> with_segment_discontinuities()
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

  defp with_segment_discontinuities(entries) do
    Enum.map(entries, &Map.put(&1, :discontinuity, true))
  end

  defp with_program_date_times(entries) do
    Enum.map(entries, fn entry ->
      case entry_program_date_time(entry) do
        nil -> entry
        program_date_time -> Map.put(entry, :program_date_time, program_date_time)
      end
    end)
  end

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
