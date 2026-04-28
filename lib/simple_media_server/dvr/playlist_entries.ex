defmodule SimpleMediaServer.DVR.PlaylistEntries do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.DVR.InitMap
  alias SimpleMediaServer.DVR.MP4SegmentInfo
  alias SimpleMediaServer.DVR.StorageLayout

  def build(config, camera_name, segment_entries) when is_binary(camera_name) do
    segments_root = Config.segments_root(config)
    init_resolver = InitMap.resolver(segments_root, camera_name)

    segment_entries
    |> Enum.map(&playlist_entry(camera_name, segments_root, init_resolver, &1))
    |> mark_discontinuities(config.segment_duration)
  end

  defp playlist_entry(camera_name, segments_root, init_resolver, entry) do
    relative = Map.fetch!(entry, :relative)
    segment_uri = "/dvr/#{camera_name}/#{relative}"

    entry
    |> Map.take([:duration, :unix])
    |> Map.put(:segment_uri, segment_uri)
    |> put_init(camera_name, segments_root, init_resolver, entry, segment_uri)
  end

  defp put_init(playlist_entry, camera_name, segments_root, init_resolver, entry, segment_uri) do
    if StorageLayout.self_initializing?(entry) do
      full_path = Path.join([segments_root, camera_name, entry.relative])

      case MP4SegmentInfo.for_file(full_path) do
        {:ok, info} ->
          playlist_entry
          |> Map.put(:init_uri, segment_uri)
          |> Map.put(:init_byterange, info.init)
          |> Map.put(:segment_byterange, info.media)
          |> Map.put(:init_discontinuity_key, :self_initializing_fmp4)
          |> maybe_put_base_decode_time(info.base_decode_time)

        {:error, _reason} ->
          Map.put(playlist_entry, :init_uri, nil)
      end
    else
      init_uri = InitMap.init_uri_for_segment(init_resolver, entry.unix)
      Map.put(playlist_entry, :init_uri, init_uri)
    end
  end

  defp maybe_put_base_decode_time(entry, nil), do: entry

  defp maybe_put_base_decode_time(entry, base_decode_time) when is_integer(base_decode_time) do
    Map.put(entry, :base_decode_time, base_decode_time)
  end

  defp mark_discontinuities(entries, segment_duration) do
    {marked, _previous} =
      Enum.map_reduce(entries, nil, fn entry, previous ->
        entry =
          if discontinuity?(previous, entry, segment_duration) do
            Map.put(entry, :discontinuity, true)
          else
            entry
          end

        {entry, entry}
      end)

    marked
  end

  defp discontinuity?(nil, _entry, _segment_duration), do: false

  defp discontinuity?(previous, entry, segment_duration) do
    archive_gap?(previous, entry, segment_duration) or timeline_reset?(previous, entry)
  end

  defp archive_gap?(previous, entry, segment_duration) do
    previous_end = previous.unix + entry_duration(previous, segment_duration)
    gap = entry.unix - previous_end
    allowed_gap = max(max(entry_duration(entry, segment_duration), segment_duration) * 0.5, 2)
    gap > allowed_gap
  end

  defp timeline_reset?(%{base_decode_time: previous}, %{base_decode_time: current})
       when is_integer(previous) and is_integer(current) do
    current < previous
  end

  defp timeline_reset?(_previous, _entry), do: false

  defp entry_duration(%{duration: duration}, _segment_duration)
       when is_number(duration) and duration > 0 do
    duration
  end

  defp entry_duration(_entry, segment_duration)
       when is_number(segment_duration) and segment_duration > 0 do
    segment_duration
  end

  defp entry_duration(_entry, _segment_duration), do: 1
end
