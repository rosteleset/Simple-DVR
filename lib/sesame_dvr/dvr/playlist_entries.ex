defmodule SesameDvr.DVR.PlaylistEntries do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.DVR.InitMap
  alias SesameDvr.DVR.MP4SegmentInfo
  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Storage.ArchiveStorage

  def build(config, camera_name, segment_entries, opts \\ []) when is_binary(camera_name) do
    segments_root = ArchiveStorage.segments_root(config)
    init_resolver = InitMap.resolver(segments_root, camera_name)

    segment_entries
    |> Enum.flat_map(&playlist_entry(config, camera_name, segments_root, init_resolver, &1, opts))
    |> normalize_playlist_durations(config.segment_duration)
    |> mark_discontinuities(config.segment_duration)
  end

  def build_from_segments_root(
        segments_root,
        segment_duration,
        camera_name,
        segment_entries,
        opts \\ []
      )
      when is_binary(segments_root) and is_binary(camera_name) do
    init_resolver = InitMap.resolver(segments_root, camera_name)

    segment_entries
    |> Enum.flat_map(&playlist_entry(nil, camera_name, segments_root, init_resolver, &1, opts))
    |> normalize_playlist_durations(segment_duration)
    |> mark_discontinuities(segment_duration)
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

  defp playlist_entry(config, camera_name, segments_root, init_resolver, entry, opts) do
    relative = Map.fetch!(entry, :relative)
    segment_uri = segment_uri(config, camera_name, relative, entry)

    entry
    |> Map.take([
      :base_decode_time,
      :duration,
      :duration_exact,
      :init_byterange,
      :init_signature,
      :segment_byterange,
      :unix
    ])
    |> Map.put(:segment_uri, segment_uri)
    |> put_duration(config, camera_name, segments_root, init_resolver, entry, opts)
    |> put_init(config, camera_name, segments_root, init_resolver, entry, segment_uri, opts)
    |> List.wrap()
  end

  defp put_duration(
         playlist_entry,
         config,
         camera_name,
         segments_root,
         init_resolver,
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

      Map.get(entry, :layout) == :hls_fmp4_m4s or
          String.ends_with?(String.downcase(entry.relative), ".m4s") ->
        init_path =
          Map.get(entry, :init_path) || InitMap.init_path_for_segment(init_resolver, entry.unix)

        put_duration_from_media_fragment(playlist_entry, full_path, init_path)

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

  defp put_duration_from_media_fragment(playlist_entry, full_path, init_path) do
    case MP4SegmentInfo.duration(full_path, init_path) do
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
         init_resolver,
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
      init_uri =
        Map.get(entry, :init_uri) || InitMap.init_uri_for_segment(init_resolver, entry.unix)

      Map.put(playlist_entry, :init_uri, init_uri)
    end
  end

  defp put_self_initializing_init(
         %{init_byterange: init_byterange, segment_byterange: segment_byterange} =
           playlist_entry,
         _config,
         _camera_name,
         _segments_root,
         _entry,
         segment_uri,
         _opts
       )
       when is_map(init_byterange) and is_map(segment_byterange) do
    playlist_entry
    |> Map.put(:init_uri, segment_uri)
    |> Map.put(:init_discontinuity_key, self_initializing_init_key(playlist_entry))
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
    legacy_segment_uri(camera_name, relative)
    |> hls_segment_uri(entry)
  end

  defp legacy_segment_uri(camera_name, relative), do: "/dvr/#{camera_name}/#{relative}"

  defp hls_segment_uri(uri, entry) do
    if StorageLayout.self_initializing?(entry) and
         String.ends_with?(String.downcase(uri), ".fmp4") do
      String.replace_suffix(uri, ".fmp4", ".m4s")
    else
      uri
    end
  end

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
