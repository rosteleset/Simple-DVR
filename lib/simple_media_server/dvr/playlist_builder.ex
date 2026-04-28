defmodule SimpleMediaServer.DVR.PlaylistBuilder do
  @moduledoc false

  alias SimpleMediaServer.Profiling

  def build(camera, segments, mode, segment_duration, media_sequence \\ 0) do
    init_uri = "/dvr/#{camera}/init.mp4"

    entries =
      Enum.map(segments, fn segment ->
        %{segment_uri: "/dvr/#{camera}/#{segment}", init_uri: init_uri}
      end)

    build_entries(entries, mode, segment_duration, media_sequence)
  end

  def build_entries(entries, mode, segment_duration, media_sequence \\ 0) do
    Profiling.span(
      "dvr.playlist_builder.build_entries",
      fn ->
        %{
          entries_count: length(entries),
          media_sequence: media_sequence,
          mode: mode
        }
      end,
      fn ->
        IO.iodata_to_binary([
          "#EXTM3U\n",
          "#EXT-X-VERSION:7\n",
          "#EXT-X-TARGETDURATION:",
          target_duration(entries, segment_duration),
          "\n",
          mode_line(mode, media_sequence),
          build_entry_lines(entries, segment_duration),
          endlist_line(mode)
        ])
      end
    )
  end

  defp mode_line(:live, media_sequence),
    do: ["#EXT-X-MEDIA-SEQUENCE:", Integer.to_string(media_sequence), "\n"]

  defp mode_line(_mode, _media_sequence), do: "#EXT-X-PLAYLIST-TYPE:VOD\n"

  defp endlist_line(:live), do: []
  defp endlist_line(_mode), do: "#EXT-X-ENDLIST"

  defp build_entry_lines([], _segment_duration), do: []

  defp build_entry_lines(entries, segment_duration) do
    Profiling.span(
      "dvr.playlist_builder.build_entry_lines",
      fn -> %{entries_count: length(entries)} end,
      fn ->
        {chunks, _previous_init_uri} =
          Enum.reduce(entries, {[], :first}, fn entry, {acc, previous_init_uri} ->
            acc =
              acc
              |> prepend_init_chunks(previous_init_uri, entry.init_uri)
              |> prepend_entry_chunks(entry.segment_uri, entry_duration(entry, segment_duration))

            {acc, entry.init_uri}
          end)

        Enum.reverse(chunks)
      end
    )
  end

  defp prepend_init_chunks(acc, :first, nil), do: acc
  defp prepend_init_chunks(acc, :first, init_uri), do: [[map_line(init_uri), "\n"] | acc]
  defp prepend_init_chunks(acc, nil, nil), do: acc
  defp prepend_init_chunks(acc, init_uri, init_uri), do: acc

  defp prepend_init_chunks(acc, _previous_init_uri, nil) do
    [["#EXT-X-DISCONTINUITY\n"] | acc]
  end

  defp prepend_init_chunks(acc, nil, init_uri) do
    [[map_line(init_uri), "\n"], ["#EXT-X-DISCONTINUITY\n"] | acc]
  end

  defp prepend_init_chunks(acc, _previous_init_uri, init_uri) do
    [[map_line(init_uri), "\n"], ["#EXT-X-DISCONTINUITY\n"] | acc]
  end

  defp prepend_entry_chunks(acc, segment_uri, duration) do
    [
      [segment_uri, "\n"],
      ["#EXTINF:", extinf_duration(duration), ",\n"]
      | acc
    ]
  end

  defp map_line(init_uri), do: ~s(#EXT-X-MAP:URI="#{init_uri}")

  defp target_duration(entries, fallback_duration) do
    entries
    |> Enum.map(&entry_duration(&1, fallback_duration))
    |> Enum.max(fn -> fallback_duration end)
    |> ceil_number()
    |> max(1)
    |> Integer.to_string()
  end

  defp extinf_duration(value) do
    value
    |> Kernel./(1)
    |> :erlang.float_to_binary(decimals: 3)
  end

  defp entry_duration(%{duration: duration}, _fallback_duration)
       when is_number(duration) and duration > 0 do
    duration
  end

  defp entry_duration(_entry, fallback_duration)
       when is_number(fallback_duration) and fallback_duration > 0,
       do: fallback_duration

  defp entry_duration(_entry, _fallback_duration), do: 1

  defp ceil_number(value) when is_integer(value), do: value
  defp ceil_number(value) when is_float(value), do: ceil(value)
end
