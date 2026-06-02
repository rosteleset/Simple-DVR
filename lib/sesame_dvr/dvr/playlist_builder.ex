defmodule SesameDvr.DVR.PlaylistBuilder do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Profiling
  alias SesameDvr.Version

  def build(camera, segments, mode, segment_duration, media_sequence \\ 0) do
    init_uri = "/dvr/#{camera}/init.mp4"

    entries =
      Enum.map(segments, fn segment ->
        %{segment_uri: "/dvr/#{camera}/#{segment}", init_uri: init_uri}
      end)

    build_entries(entries, mode, segment_duration, media_sequence)
  end

  def build_entries(entries, mode, segment_duration, media_sequence \\ 0) do
    build_entries_profiled(entries, mode, media_sequence, fn ->
      build_entries_elixir(entries, mode, segment_duration, media_sequence)
    end)
  end

  def build_entries_checked(entries, mode, segment_duration) do
    build_entries_checked(entries, mode, segment_duration, 0, [])
  end

  def build_entries_checked(entries, mode, segment_duration, media_sequence)
      when is_integer(media_sequence) do
    build_entries_checked(entries, mode, segment_duration, media_sequence, [])
  end

  def build_entries_checked(entries, mode, segment_duration, media_sequence, opts)
      when is_integer(media_sequence) and is_list(opts) do
    build_entries_profiled(entries, mode, media_sequence, fn ->
      native_builder =
        Keyword.get(opts, :native_builder, &FFmpegIngest.hls_playlist_build_entries/4)

      case native_builder.(
             entries,
             mode,
             segment_duration,
             media_sequence
           ) do
        {:ok, playlist} ->
          {:ok, playlist}

        {:error, reason} ->
          hls_playlist_native_fallback_or_error(
            reason,
            entries,
            mode,
            segment_duration,
            media_sequence
          )

        :unavailable ->
          hls_playlist_native_fallback_or_error(
            "hls_playlist_native_unavailable",
            entries,
            mode,
            segment_duration,
            media_sequence
          )
      end
    end)
  end

  defp build_entries_profiled(entries, mode, media_sequence, fun) when is_function(fun, 0) do
    Profiling.span(
      "dvr.playlist_builder.build_entries",
      fn ->
        %{
          entries_count: length(entries),
          media_sequence: media_sequence,
          mode: mode
        }
      end,
      fun
    )
  end

  defp build_entries_elixir(entries, mode, segment_duration, media_sequence) do
    IO.iodata_to_binary([
      "#EXTM3U\n",
      "#EXT-X-VERSION:7\n",
      "#EXT-X-TARGETDURATION:",
      target_duration(entries, segment_duration),
      "\n",
      mode_line(mode, media_sequence),
      live_discontinuity_sequence_line(mode, entries, media_sequence),
      build_entry_lines(entries, segment_duration),
      endlist_line(mode)
    ])
  end

  defp hls_playlist_native_fallback_or_error(
         reason,
         entries,
         mode,
         segment_duration,
         media_sequence
       ) do
    if FFmpegIngest.license_error?(reason) or protected_runtime?() do
      {:error, reason}
    else
      {:ok, build_entries_elixir(entries, mode, segment_duration, media_sequence)}
    end
  end

  defp protected_runtime? do
    Version.protected?()
  end

  defp mode_line(:live, media_sequence),
    do: ["#EXT-X-MEDIA-SEQUENCE:", Integer.to_string(media_sequence), "\n"]

  defp mode_line(:event, media_sequence),
    do: [
      "#EXT-X-PLAYLIST-TYPE:EVENT\n",
      "#EXT-X-MEDIA-SEQUENCE:",
      Integer.to_string(media_sequence),
      "\n"
    ]

  defp mode_line(_mode, _media_sequence), do: "#EXT-X-PLAYLIST-TYPE:VOD\n"

  defp endlist_line(:live), do: []
  defp endlist_line(:event), do: []
  defp endlist_line(_mode), do: "#EXT-X-ENDLIST"

  defp build_entry_lines([], _segment_duration), do: []

  defp build_entry_lines(entries, segment_duration) do
    Profiling.span(
      "dvr.playlist_builder.build_entry_lines",
      fn -> %{entries_count: length(entries)} end,
      fn ->
        full_file_self_initializing_playlist? =
          full_file_self_initializing_playlist?(entries)

        {chunks, _previous_map, _previous_discontinuity_key} =
          Enum.reduce(entries, {[], :first, :first}, fn entry,
                                                        {acc, previous_map,
                                                         previous_discontinuity_key} ->
            requested_map = map_spec(entry)
            discontinuity_key = discontinuity_key(entry, requested_map)

            discontinuity_line? =
              discontinuity_line?(previous_discontinuity_key, discontinuity_key, entry)

            full_file_segment? =
              full_file_self_initializing_segment?(
                discontinuity_line?,
                discontinuity_key,
                full_file_self_initializing_playlist?
              )

            requested_map = if full_file_segment?, do: nil, else: requested_map

            segment_byterange =
              if full_file_segment?, do: nil, else: Map.get(entry, :segment_byterange)

            {map, next_map} =
              effective_map(
                previous_map,
                previous_discontinuity_key,
                requested_map,
                discontinuity_key,
                Map.get(entry, :discontinuity) == true
              )

            acc =
              acc
              |> prepend_discontinuity_chunks(
                previous_discontinuity_key,
                discontinuity_key,
                entry
              )
              |> prepend_map_chunks(previous_map, map)
              |> prepend_entry_chunks(
                entry.segment_uri,
                entry_duration(entry, segment_duration),
                segment_byterange,
                Map.get(entry, :program_date_time)
              )

            {acc, next_map, discontinuity_key}
          end)

        Enum.reverse(chunks)
      end
    )
  end

  defp full_file_self_initializing_playlist?(entries) do
    entries
    |> Enum.reduce_while(:first, fn entry, previous_discontinuity_key ->
      requested_map = map_spec(entry)
      discontinuity_key = discontinuity_key(entry, requested_map)

      if discontinuity_line?(previous_discontinuity_key, discontinuity_key, entry) and
           self_initializing_key?(discontinuity_key) do
        {:halt, true}
      else
        {:cont, discontinuity_key}
      end
    end)
    |> case do
      true -> true
      _previous_discontinuity_key -> false
    end
  end

  defp full_file_self_initializing_segment?(
         _discontinuity_line?,
         discontinuity_key,
         true = _full_file_self_initializing_playlist?
       ) do
    # EXT-X-MAP is sticky until another map appears. Once a self-initializing
    # segment after EXT-X-DISCONTINUITY must be served whole for VLC, the whole
    # self-initializing window must avoid EXT-X-MAP/BYTERANGE so players do not
    # prepend an old init map and then read a second moov from the full segment.
    self_initializing_key?(discontinuity_key)
  end

  defp full_file_self_initializing_segment?(true, discontinuity_key, _playlist?) do
    # VLC closes the MP4 demuxer at EXT-X-DISCONTINUITY. If the next
    # self-initializing .fmp4 is still advertised as a media byte-range, VLC can
    # open that range without applying EXT-X-MAP and fail on "no moov before
    # mdat". Serving the whole file after the discontinuity gives every reset
    # demuxer its own ftyp/moov header.
    self_initializing_key?(discontinuity_key)
  end

  defp full_file_self_initializing_segment?(
         _discontinuity_line?,
         _discontinuity_key,
         _playlist?
       ),
       do: false

  defp effective_map(:first, _previous_key, requested_map, _current_key, _discontinuity?),
    do: {requested_map, requested_map}

  defp effective_map(nil, _previous_key, requested_map, _current_key, _discontinuity?),
    do: {requested_map, requested_map}

  defp effective_map(previous_map, previous_key, requested_map, current_key, discontinuity?) do
    if self_initializing_key?(current_key) and previous_key == current_key and
         not discontinuity? and not is_nil(requested_map) do
      {previous_map, previous_map}
    else
      {requested_map, requested_map}
    end
  end

  defp self_initializing_key?(:self_initializing_fmp4), do: true

  defp self_initializing_key?(key) when is_binary(key) do
    String.starts_with?(key, "self_initializing_fmp4")
  end

  defp self_initializing_key?(_key), do: false

  defp discontinuity_line?(:first, _current_key, _entry), do: false

  defp discontinuity_line?(previous_key, current_key, entry) do
    Map.get(entry, :discontinuity) == true or previous_key != current_key
  end

  defp live_discontinuity_sequence_line(:live, entries, media_sequence)
       when is_integer(media_sequence) and media_sequence > 0 do
    if continuous_live_discontinuities?(entries) do
      ["#EXT-X-DISCONTINUITY-SEQUENCE:", Integer.to_string(media_sequence), "\n"]
    else
      []
    end
  end

  defp live_discontinuity_sequence_line(_mode, _entries, _media_sequence), do: []

  defp continuous_live_discontinuities?([_entry | rest]) when rest != [] do
    Enum.all?(rest, &(Map.get(&1, :discontinuity) == true))
  end

  defp continuous_live_discontinuities?(_entries), do: false

  defp prepend_discontinuity_chunks(acc, :first, _current_key, _entry), do: acc

  defp prepend_discontinuity_chunks(acc, previous_key, current_key, entry) do
    if Map.get(entry, :discontinuity) == true or previous_key != current_key do
      [["#EXT-X-DISCONTINUITY\n"] | acc]
    else
      acc
    end
  end

  defp prepend_map_chunks(acc, :first, nil), do: acc
  defp prepend_map_chunks(acc, :first, map), do: [[map_line(map), "\n"] | acc]
  defp prepend_map_chunks(acc, map, map), do: acc
  defp prepend_map_chunks(acc, _previous_map, nil), do: acc
  defp prepend_map_chunks(acc, _previous_map, map), do: [[map_line(map), "\n"] | acc]

  defp prepend_entry_chunks(acc, segment_uri, duration, nil, program_date_time) do
    [
      [segment_uri, "\n"],
      ["#EXTINF:", extinf_duration(duration), ",\n"]
    ]
    |> append_program_date_time_chunk(program_date_time)
    |> Kernel.++(acc)
  end

  defp prepend_entry_chunks(acc, segment_uri, duration, byterange, program_date_time) do
    [
      [segment_uri, "\n"],
      [byterange_line(byterange), "\n"],
      ["#EXTINF:", extinf_duration(duration), ",\n"]
    ]
    |> append_program_date_time_chunk(program_date_time)
    |> Kernel.++(acc)
  end

  defp append_program_date_time_chunk(chunks, value)
       when is_binary(value) and byte_size(value) > 0 do
    chunks ++ [["#EXT-X-PROGRAM-DATE-TIME:", value, "\n"]]
  end

  defp append_program_date_time_chunk(chunks, _value), do: chunks

  defp map_spec(%{init_uri: nil}), do: nil

  defp map_spec(%{init_uri: init_uri, init_byterange: range}),
    do: %{uri: init_uri, byterange: range}

  defp map_spec(%{init_uri: init_uri}) when is_binary(init_uri),
    do: %{uri: init_uri, byterange: nil}

  defp map_spec(_entry), do: nil

  defp discontinuity_key(%{init_discontinuity_key: key}, _map), do: key
  defp discontinuity_key(_entry, map), do: map

  defp map_line(%{uri: uri, byterange: nil}), do: ~s(#EXT-X-MAP:URI="#{uri}")

  defp map_line(%{uri: uri, byterange: byterange}) do
    ~s(#EXT-X-MAP:URI="#{uri}",BYTERANGE="#{byterange_value(byterange)}")
  end

  defp byterange_line(byterange), do: "#EXT-X-BYTERANGE:#{byterange_value(byterange)}"

  defp byterange_value(%{length: length, offset: offset}) do
    "#{length}@#{offset}"
  end

  defp byterange_value(%{length: length}) do
    Integer.to_string(length)
  end

  defp byterange_value({length, offset}), do: "#{length}@#{offset}"
  defp byterange_value(length) when is_integer(length), do: Integer.to_string(length)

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
