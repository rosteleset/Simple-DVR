defmodule SimpleMediaServer.DVR.PlaylistBuilder do
  @moduledoc false

  def build(camera, segments, mode, segment_duration, media_sequence \\ 0) do
    header =
      """
      #EXTM3U
      #EXT-X-VERSION:7
      #EXT-X-TARGETDURATION:#{target_duration(segment_duration)}
      #EXT-X-MAP:URI="/dvr/#{camera}/init.mp4"
      """
      |> maybe_append_mode(mode, media_sequence)

    body =
      segments
      |> Enum.map_join("\n", fn segment ->
        "#EXTINF:#{extinf_duration(segment_duration)},\n/dvr/#{camera}/#{segment}"
      end)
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

  defp target_duration(value) when is_integer(value), do: Integer.to_string(value)
  defp target_duration(value) when is_float(value), do: :erlang.float_to_binary(value, [:compact])

  defp extinf_duration(value) do
    value
    |> Kernel./(1)
    |> :erlang.float_to_binary(decimals: 3)
  end
end
