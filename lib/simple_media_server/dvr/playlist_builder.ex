defmodule SimpleMediaServer.DVR.PlaylistBuilder do
  @moduledoc false

  def build(camera, segments, mode, segment_duration, media_sequence \\ 0) do
    init_uri = "/dvr/#{camera}/init.mp4"

    entries =
      Enum.map(segments, fn segment ->
        %{segment_uri: "/dvr/#{camera}/#{segment}", init_uri: init_uri}
      end)

    build_entries(entries, mode, segment_duration, media_sequence)
  end

  def build_entries(entries, mode, segment_duration, media_sequence \\ 0) do
    header =
      """
      #EXTM3U
      #EXT-X-VERSION:7
      #EXT-X-TARGETDURATION:#{target_duration(segment_duration)}
      """
      |> maybe_append_mode(mode, media_sequence)

    body =
      entries
      |> build_entry_lines(segment_duration)
      |> Enum.join("\n")
      |> maybe_append_endlist(mode)

    header <> "\n" <> body
  end

  defp maybe_append_mode(header, :live, media_sequence) do
    header <> "#EXT-X-MEDIA-SEQUENCE:#{media_sequence}\n"
  end

  defp maybe_append_mode(header, _mode, _media_sequence) do
    header <> "#EXT-X-PLAYLIST-TYPE:VOD\n"
  end

  defp maybe_append_endlist(body, :live), do: body
  defp maybe_append_endlist(body, _mode), do: body <> "\n#EXT-X-ENDLIST"

  defp build_entry_lines([], _segment_duration), do: []

  defp build_entry_lines(entries, segment_duration) do
    {lines, _previous_init_uri} =
      Enum.reduce(entries, {[], nil}, fn entry, {acc, previous_init_uri} ->
        init_lines =
          cond do
            previous_init_uri == nil ->
              [map_line(entry.init_uri)]

            previous_init_uri == entry.init_uri ->
              []

            true ->
              ["#EXT-X-DISCONTINUITY", map_line(entry.init_uri)]
          end

        entry_lines = [
          "#EXTINF:#{extinf_duration(segment_duration)},",
          entry.segment_uri
        ]

        {acc ++ init_lines ++ entry_lines, entry.init_uri}
      end)

    lines
  end

  defp map_line(init_uri), do: ~s(#EXT-X-MAP:URI="#{init_uri}")

  defp target_duration(value) when is_integer(value), do: Integer.to_string(value)
  defp target_duration(value) when is_float(value), do: :erlang.float_to_binary(value, [:compact])

  defp extinf_duration(value) do
    value
    |> Kernel./(1)
    |> :erlang.float_to_binary(decimals: 3)
  end
end
