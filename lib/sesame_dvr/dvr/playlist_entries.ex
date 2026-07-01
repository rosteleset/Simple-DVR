defmodule SesameDvr.DVR.PlaylistEntries do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Storage.ArchiveStorage

  def build(config, camera_name, segment_entries, opts \\ []) when is_binary(camera_name) do
    segments_root = ArchiveStorage.segments_root(config)

    segment_entries
    |> Enum.flat_map(&playlist_entry(config, camera_name, segments_root, &1, opts))
    |> normalize_playlist_durations(config.segment_duration)
    |> mark_discontinuities(config.segment_duration, opts)
    |> maybe_put_continuous_self_initializing_fmp4_timeline(config.segment_duration, opts)
  end

  def build_from_segments_root(
        segments_root,
        segment_duration,
        camera_name,
        segment_entries,
        opts \\ []
      )
      when is_binary(segments_root) and is_binary(camera_name) do
    segment_entries
    |> Enum.flat_map(&playlist_entry(nil, camera_name, segments_root, &1, opts))
    |> normalize_playlist_durations(segment_duration)
    |> mark_discontinuities(segment_duration, opts)
    |> maybe_put_continuous_self_initializing_fmp4_timeline(segment_duration, opts)
  end

  defp normalize_playlist_durations(entries, segment_duration) do
    inferred_entries =
      entries
      |> Enum.map(&Map.delete(&1, :duration))
      |> RangeBuilder.with_inferred_durations(segment_duration)

    entries
    |> Enum.zip(inferred_entries)
    |> Enum.map(fn {entry, inferred_entry} ->
      inferred_duration = Map.get(inferred_entry, :duration)

      if replace_duration_with_inferred?(entry, inferred_duration, segment_duration) do
        Map.put(entry, :duration, inferred_duration)
      else
        Map.put_new(entry, :duration, inferred_duration)
      end
    end)
  end

  defp playlist_entry(config, camera_name, segments_root, entry, opts) do
    relative = Map.fetch!(entry, :relative)
    segment_uri = segment_uri(config, camera_name, relative, entry)

    entry
    |> Map.take([
      :base_decode_time,
      :duration,
      :duration_exact,
      :duration_from_wall_clock,
      :fragment_count,
      :init_byterange,
      :init_signature,
      :relative,
      :segment_byterange,
      :unix,
      :unix_ms,
      :volume_id
    ])
    |> put_unix_ms(relative)
    |> Map.put(:segment_uri, segment_uri)
    |> put_duration(config, camera_name, segments_root, entry, opts)
    |> put_init(config, camera_name, segments_root, entry, segment_uri, opts)
    |> List.wrap()
  end

  defp put_unix_ms(%{unix_ms: unix_ms} = playlist_entry, _relative)
       when is_integer(unix_ms) and unix_ms >= 0 do
    playlist_entry
  end

  defp put_unix_ms(playlist_entry, relative) do
    case Timestamps.parse_segment_filename_unix_ms(Path.basename(relative)) do
      {:ok, unix_ms} -> Map.put(playlist_entry, :unix_ms, unix_ms)
      {:error, _reason} -> playlist_entry
    end
  end

  defp put_duration(
         playlist_entry,
         config,
         camera_name,
         segments_root,
         entry,
         opts
       ) do
    full_path = segment_full_path(config, camera_name, segments_root, entry)

    cond do
      Map.get(playlist_entry, :duration_exact) == true ->
        playlist_entry

      not hydrate_media_metadata?(opts) ->
        playlist_entry

      StorageLayout.self_initializing?(entry) ->
        put_duration_from_self_initializing(playlist_entry, full_path)

      true ->
        playlist_entry
    end
  end

  defp put_duration_from_self_initializing(playlist_entry, full_path) do
    case MP4SegmentInfo.duration(full_path) do
      {:ok, duration} ->
        playlist_entry
        |> Map.put(:duration, duration)
        |> Map.put(:duration_exact, true)

      {:error, _reason} ->
        playlist_entry
    end
  end

  defp put_init(
         playlist_entry,
         config,
         camera_name,
         segments_root,
         entry,
         segment_uri,
         opts
       ) do
    if StorageLayout.self_initializing?(entry) do
      put_self_initializing_init(
        playlist_entry,
        config,
        camera_name,
        segments_root,
        entry,
        segment_uri,
        opts
      )
    else
      playlist_entry
    end
  end

  defp put_self_initializing_init(
         %{init_byterange: init_byterange, segment_byterange: segment_byterange} =
           playlist_entry,
         config,
         camera_name,
         segments_root,
         entry,
         segment_uri,
         opts
       )
       when is_map(init_byterange) and is_map(segment_byterange) do
    playlist_entry
    |> Map.put(:init_uri, segment_uri)
    |> Map.put(:init_discontinuity_key, self_initializing_init_key(playlist_entry))
    |> maybe_put_missing_fragment_count(config, camera_name, segments_root, entry, opts)
  end

  defp put_self_initializing_init(
         playlist_entry,
         config,
         camera_name,
         segments_root,
         entry,
         segment_uri,
         opts
       ) do
    if hydrate_media_metadata?(opts) do
      full_path = segment_full_path(config, camera_name, segments_root, entry)

      case MP4SegmentInfo.for_file(full_path) do
        {:ok, info} ->
          playlist_entry
          |> Map.put(:init_uri, segment_uri)
          |> Map.put(:init_byterange, info.init)
          |> Map.put(:segment_byterange, info.media)
          |> Map.put(:init_discontinuity_key, self_initializing_init_key(info))
          |> maybe_put_exact_duration(info)
          |> maybe_put_base_decode_time(info.base_decode_time)
          |> maybe_put_fragment_count(info.fragment_count)

        {:error, _reason} ->
          nil
      end
    else
      nil
    end
  end

  defp hydrate_media_metadata?(opts) do
    Keyword.get(opts, :hydrate_media_metadata, true)
  end

  defp segment_uri(%Config{} = config, camera_name, relative, entry) do
    uri =
      case entry_volume(config, entry) do
        nil -> legacy_segment_uri(camera_name, relative)
        volume -> ArchiveStorage.volume_media_url(volume, camera_name, relative)
      end

    hls_segment_uri(uri, entry)
  end

  defp segment_uri(_config, camera_name, relative, entry) do
    camera_name
    |> legacy_segment_uri(relative)
    |> hls_segment_uri(entry)
  end

  defp hls_segment_uri(uri, %{layout: :archive_fmp4}) when is_binary(uri) do
    if String.ends_with?(uri, ".fmp4") do
      String.trim_trailing(uri, ".fmp4") <> ".mp4"
    else
      uri
    end
  end

  defp hls_segment_uri(uri, _entry), do: uri

  defp legacy_segment_uri(camera_name, relative), do: "/dvr/#{camera_name}/#{relative}"

  defp segment_full_path(%Config{} = config, camera_name, segments_root, entry) do
    case entry_volume(config, entry) do
      nil ->
        Path.join([segments_root, camera_name, entry.relative])

      volume ->
        ArchiveStorage.segment_path(volume, camera_name, entry.relative) ||
          Path.join([segments_root, camera_name, entry.relative])
    end
  end

  defp segment_full_path(_config, camera_name, segments_root, entry) do
    Path.join([segments_root, camera_name, entry.relative])
  end

  defp entry_volume(%Config{} = config, %{volume_id: volume_id}) when is_binary(volume_id) do
    ArchiveStorage.volume(config, volume_id)
  end

  defp entry_volume(_config, _entry), do: nil

  defp replace_duration_with_inferred?(entry, inferred_duration, segment_duration)
       when is_number(inferred_duration) and inferred_duration > 0 do
    if Map.get(entry, :duration_exact) == true do
      false
    else
      case Map.get(entry, :duration) do
        duration when is_number(duration) and duration > 0 ->
          stale_fallback_duration?(duration, inferred_duration, segment_duration)

        _duration ->
          true
      end
    end
  end

  defp replace_duration_with_inferred?(_entry, _inferred_duration, _segment_duration), do: false

  defp stale_fallback_duration?(duration, inferred_duration, segment_duration)
       when is_number(segment_duration) and segment_duration > 0 do
    duration <= segment_duration * 1.25 and
      inferred_duration >= max(duration * 1.5, segment_duration * 1.5)
  end

  defp stale_fallback_duration?(_duration, _inferred_duration, _segment_duration), do: false

  defp maybe_put_base_decode_time(entry, nil), do: entry

  defp maybe_put_base_decode_time(entry, base_decode_time) when is_integer(base_decode_time) do
    Map.put(entry, :base_decode_time, base_decode_time)
  end

  defp maybe_put_fragment_count(entry, fragment_count)
       when is_integer(fragment_count) and fragment_count > 0 do
    Map.put(entry, :fragment_count, fragment_count)
  end

  defp maybe_put_fragment_count(entry, _fragment_count), do: entry

  defp maybe_put_missing_fragment_count(
         %{fragment_count: fragment_count} = entry,
         _config,
         _camera_name,
         _segments_root,
         _source_entry,
         _opts
       )
       when is_integer(fragment_count) and fragment_count > 0 do
    entry
  end

  defp maybe_put_missing_fragment_count(
         entry,
         config,
         camera_name,
         segments_root,
         source_entry,
         opts
       ) do
    if hydrate_media_metadata?(opts) do
      full_path = segment_full_path(config, camera_name, segments_root, source_entry)

      case MP4SegmentInfo.for_file(full_path) do
        {:ok, info} -> maybe_put_fragment_count(entry, info.fragment_count)
        {:error, _reason} -> entry
      end
    else
      entry
    end
  end

  defp self_initializing_init_key(%{init_signature: signature})
       when is_binary(signature) and byte_size(signature) > 0 do
    "self_initializing_fmp4:#{signature}"
  end

  defp self_initializing_init_key(_info), do: :self_initializing_fmp4

  defp maybe_put_exact_duration(entry, %{duration: duration})
       when is_number(duration) and duration > 0 do
    entry
    |> Map.put(:duration, duration)
    |> Map.put(:duration_exact, true)
  end

  defp maybe_put_exact_duration(entry, _info), do: entry

  defp mark_discontinuities(entries, segment_duration, opts) do
    {marked, _previous} =
      Enum.map_reduce(entries, nil, fn entry, previous ->
        entry =
          if discontinuity?(previous, entry, segment_duration, opts) do
            Map.put(entry, :discontinuity, true)
          else
            entry
          end

        {entry, entry}
      end)

    marked
  end

  defp discontinuity?(nil, _entry, _segment_duration, _opts), do: false

  defp discontinuity?(previous, entry, segment_duration, opts) do
    archive_gap?(previous, entry, segment_duration) or timeline_reset?(previous, entry) or
      self_initializing_fmp4_continuation?(previous, entry, opts)
  end

  defp self_initializing_fmp4_continuation?(previous, entry, opts) do
    if continuous_self_initializing_fmp4_timeline?(opts) do
      false
    else
      discontinuous_self_initializing_fmp4_continuation?(previous, entry)
    end
  end

  defp discontinuous_self_initializing_fmp4_continuation?(previous, entry) do
    # Archive .fmp4 files are self-initializing and remain playable as
    # standalone files. Treating consecutive files as one continuous HLS fMP4
    # timeline makes VLC expect a single global mfhd sequence and breaks sliding
    # live windows when the first visible file starts mid-ingest. Mark every
    # following self-initializing file as a new timeline instead.
    self_initializing_key?(Map.get(previous, :init_discontinuity_key)) and
      self_initializing_key?(Map.get(entry, :init_discontinuity_key))
  end

  defp maybe_put_continuous_self_initializing_fmp4_timeline(entries, segment_duration, opts) do
    if continuous_self_initializing_fmp4_timeline?(opts) and
         Keyword.get(opts, :self_initializing_fmp4_rewrite_query) == true do
      initial_base_time_us = non_negative_integer_opt(opts, :self_initializing_fmp4_base_us, 0)

      initial_fragment_sequence =
        non_negative_integer_opt(opts, :self_initializing_fmp4_frag_seq, 0)

      {entries, _state} =
        Enum.map_reduce(entries, {initial_base_time_us, initial_fragment_sequence, :first}, fn
          entry, {media_cursor_us, fragment_sequence, previous_key} ->
            current_key = Map.get(entry, :init_discontinuity_key)

            # Live compatibility mode: rewrite media byte ranges at the /dvr route
            # so the current sliding playlist has a window-relative mfhd/tfdt
            # timeline. The direct-archive writer still commits a stable native
            # timeline into the file, but that writer-global timeline grows for as
            # long as ingest runs. VLC can join a long-running live stream with that
            # large tfdt and classify fresh packets as late, so live HLS must rebase
            # the visible window while archive playback/export use the committed
            # file timeline.
            {entry_media_cursor_us, entry_fragment_sequence} =
              if hls_timeline_reset?(previous_key, current_key, entry) do
                {0, 0}
              else
                {media_cursor_us, fragment_sequence}
              end

            hls_session = Keyword.get(opts, :self_initializing_fmp4_hls_session)

            entry =
              maybe_put_self_initializing_rewrite_query(
                entry,
                entry_media_cursor_us,
                entry_fragment_sequence,
                hls_session
              )

            duration_us =
              entry
              |> entry_duration(segment_duration)
              |> duration_to_us()

            fragment_count = entry_fragment_count(entry)

            {entry,
             {entry_media_cursor_us + duration_us, entry_fragment_sequence + fragment_count,
              current_key}}
        end)

      entries
    else
      entries
    end
  end

  defp non_negative_integer_opt(opts, key, default) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value >= 0 -> value
      _other -> default
    end
  end

  defp hls_timeline_reset?(:first, _current_key, _entry), do: false

  defp hls_timeline_reset?(previous_key, current_key, entry) do
    Map.get(entry, :discontinuity) == true or previous_key != current_key
  end

  defp maybe_put_self_initializing_rewrite_query(
         %{segment_uri: segment_uri, segment_byterange: segment_byterange} = entry,
         base_time_us,
         fragment_sequence,
         hls_session
       )
       when is_binary(segment_uri) and is_map(segment_byterange) and is_integer(base_time_us) and
              is_integer(fragment_sequence) do
    if self_initializing_key?(Map.get(entry, :init_discontinuity_key)) do
      Map.put(
        entry,
        :segment_uri,
        append_query_params(
          segment_uri,
          rewrite_query_params(base_time_us, fragment_sequence, hls_session)
        )
      )
    else
      entry
    end
  end

  defp maybe_put_self_initializing_rewrite_query(
         entry,
         _base_time_us,
         _fragment_sequence,
         _hls_session
       ),
       do: entry

  defp rewrite_query_params(base_time_us, fragment_sequence, hls_session) do
    [
      {"base_us", Integer.to_string(base_time_us)},
      {"frag_seq", Integer.to_string(fragment_sequence)}
    ]
    |> maybe_append_hls_session(hls_session)
  end

  defp maybe_append_hls_session(params, hls_session)
       when is_binary(hls_session) and byte_size(hls_session) > 0 do
    params ++ [{"hls_session", hls_session}]
  end

  defp maybe_append_hls_session(params, _hls_session), do: params

  defp append_query_params(uri, params) when is_binary(uri) and is_list(params) do
    separator = if String.contains?(uri, "?"), do: "&", else: "?"
    uri <> separator <> URI.encode_query(params)
  end

  defp continuous_self_initializing_fmp4_timeline?(opts) do
    Keyword.get(opts, :self_initializing_fmp4_timeline) == :continuous
  end

  defp duration_to_us(duration) when is_number(duration) and duration > 0 do
    duration
    |> Kernel.*(1_000_000)
    |> round()
  end

  defp duration_to_us(_duration), do: 0

  defp entry_fragment_count(%{fragment_count: fragment_count})
       when is_integer(fragment_count) and fragment_count > 0 do
    fragment_count
  end

  defp entry_fragment_count(_entry), do: 1

  defp self_initializing_key?(:self_initializing_fmp4), do: true

  defp self_initializing_key?(key) when is_binary(key) do
    String.starts_with?(key, "self_initializing_fmp4")
  end

  defp self_initializing_key?(_key), do: false

  defp archive_gap?(previous, entry, segment_duration) do
    previous_end = previous.unix + entry_duration(previous, segment_duration)
    gap = entry.unix - previous_end
    allowed_gap = max(max(entry_duration(entry, segment_duration), segment_duration) * 0.5, 2)
    gap > allowed_gap
  end

  defp timeline_reset?(%{base_decode_time: previous}, %{base_decode_time: current})
       when is_integer(previous) and is_integer(current) do
    current <= previous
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
