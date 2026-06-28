defmodule SesameDvr.Failover.Repair do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Camera.Failover
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Store
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.Failover.EventStore
  alias SesameDvr.Failover.Log
  alias SesameDvr.Failover.PeerUrl
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.RawFileIO

  @request_timeout_ms 15_000
  @default_repair_attempts 3
  @default_retry_delay_ms 250
  @min_auto_repair_settle_sec 30

  def run_once(camera, opts \\ [])

  def run_once(
        %Camera{failover: %Failover{mode: "master", repair_enabled: true}} = camera,
        opts
      ) do
    config = Keyword.get(opts, :config) || Store.get()
    now_unix = Keyword.get(opts, :now_unix) || System.system_time(:second)
    failover = camera.failover
    to_unix = repair_to_unix(config, failover, now_unix, opts)
    from_unix = max(0, to_unix - failover.repair_lookback_hours * 3_600)

    result = repair_window(config, camera, failover, from_unix, to_unix, opts)
    record_result(camera.name, result)
    maybe_log_repair_result(camera.name, result, opts)
    result
  end

  def run_once(%Camera{} = camera, _opts) do
    {:error, {:repair_disabled, camera.name}}
  end

  def run_once(_camera, _opts), do: {:error, :invalid_camera}

  def plan_missing(local_entries, remote_segments)
      when is_list(local_entries) and is_list(remote_segments) do
    local_entries
    |> plan_segments(remote_segments)
    |> Map.fetch!(:missing_segments)
  end

  def plan_segments(local_entries, remote_segments)
      when is_list(local_entries) and is_list(remote_segments) do
    local_range_duration = local_segment_duration()

    local_ranges =
      local_entries
      |> Enum.flat_map(&entry_range(&1, local_range_duration))
      |> merge_ranges()

    remote_segments
    |> Enum.map(&normalize_segment/1)
    |> Enum.reject(&is_nil/1)
    |> Enum.reduce(%{missing_segments: [], overlapping_segments: []}, fn segment, acc ->
      if covered_by_local_archive?(segment, local_ranges) do
        Map.update!(acc, :overlapping_segments, &[segment | &1])
      else
        Map.update!(acc, :missing_segments, &[segment | &1])
      end
    end)
    |> Map.update!(:missing_segments, &Enum.reverse/1)
    |> Map.update!(:overlapping_segments, &Enum.reverse/1)
  end

  defp repair_window(
         %Config{} = config,
         %Camera{} = camera,
         %Failover{} = failover,
         from_unix,
         to_unix,
         opts
       ) do
    with {:ok, %PeerUrl{} = peer} <- PeerUrl.parse(failover.peer_url),
         local_entries <-
           local_entries(camera.name, coverage_from_unix(config, from_unix), to_unix),
         {:ok, remote_segments} <-
           fetch_repair_segments(peer, local_entries, from_unix, to_unix, opts) do
      remote_segments = repairable_remote_segments(remote_segments, from_unix, to_unix, opts)
      plan = plan_segments(local_entries, remote_segments)
      missing_segments = plan.missing_segments
      overlapping_segments = plan.overlapping_segments
      log_repair? = log_repair_attempt?(opts, missing_segments)

      if log_repair? do
        log_repair_started(camera.name, failover, from_unix, to_unix)
      end

      import_results =
        missing_segments
        |> Enum.map(&import_segment(config, camera, peer, &1, opts))

      overlap_results = Enum.map(overlapping_segments, &overlap_result/1)
      all_results = overlap_results ++ import_results

      if Enum.any?(import_results, &(Map.get(&1, :status) == :imported)) do
        maybe_notify_legacy_archive_changed(config, camera.name, :failover_repair_import)
      end

      if log_repair? do
        maybe_log_overlap_warning(camera.name, overlapping_segments, failover.peer_url)
      end

      summary = %{
        streamName: camera.name,
        peerUrl: PeerUrl.mask(failover.peer_url),
        from: from_unix,
        to: to_unix,
        remoteSegments: length(remote_segments),
        missingSegments: length(missing_segments),
        overlapSegments: length(overlapping_segments),
        splitBrainSuspected: log_repair? and overlapping_segments != [],
        importedSegments: count_results(all_results, :imported),
        skippedSegments: count_results(all_results, :skipped),
        failedSegments: count_results(all_results, :error),
        results: all_results
      }

      summary =
        maybe_ack_repaired_segments(
          camera.name,
          peer,
          failover,
          summary,
          missing_segments,
          import_results,
          overlapping_segments,
          opts
        )

      {:ok, summary}
    end
  end

  defp maybe_notify_legacy_archive_changed(%Config{storage: nil}, camera_name, reason)
       when is_binary(camera_name) do
    SegmentIndex.archive_changed(camera_name, reason)
  end

  defp maybe_notify_legacy_archive_changed(_config, _camera_name, _reason), do: :ok

  defp fetch_repair_segments(%PeerUrl{} = peer, local_entries, from_unix, to_unix, opts) do
    case fetch_segments(peer, from_unix, to_unix, opts) do
      {:ok, segments} ->
        {:ok, segments}

      {:error, _reason} ->
        fetch_segments_via_playback(peer, local_entries, from_unix, to_unix, opts)
    end
  end

  defp repairable_remote_segments(remote_segments, _from_unix, to_unix, opts)
       when is_list(remote_segments) do
    if auto_repair?(opts) do
      Enum.filter(remote_segments, &remote_segment_complete_before?(&1, to_unix))
    else
      remote_segments
    end
  end

  defp remote_segment_complete_before?(segment, to_unix) do
    case normalize_segment(segment) do
      %{unix: unix, duration: duration} ->
        unix + max_duration(duration) <= to_unix

      %{unix: unix} ->
        unix < to_unix

      nil ->
        false
    end
  end

  defp fetch_segments_via_playback(%PeerUrl{} = peer, local_entries, from_unix, to_unix, opts) do
    with {:ok, remote_ranges} <- fetch_remote_ranges(peer, opts),
         local_range_duration = local_segment_duration(),
         local_ranges = Enum.flat_map(local_entries, &entry_range(&1, local_range_duration)),
         missing_ranges =
           remote_ranges
           |> clip_ranges(from_unix, to_unix)
           |> subtract_ranges(local_ranges),
         {:ok, segments} <- fetch_playlist_segments_for_ranges(peer, missing_ranges, opts) do
      {:ok, segments}
    end
  end

  defp fetch_playlist_segments_for_ranges(%PeerUrl{} = peer, ranges, opts) when is_list(ranges) do
    ranges
    |> Enum.reduce_while({:ok, []}, fn {range_from, range_to}, {:ok, acc} ->
      case fetch_playlist_segments(peer, range_from, range_to, opts) do
        {:ok, playlist_segments} -> {:cont, {:ok, acc ++ playlist_segments}}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
    |> case do
      {:ok, segments} -> {:ok, dedupe_segments(segments)}
      {:error, _reason} = error -> error
    end
  end

  defp fetch_segments(%PeerUrl{} = peer, from_unix, to_unix, opts) do
    with_retry(opts, fn ->
      case Keyword.get(opts, :fetch_segments_fun) do
        fun when is_function(fun, 3) ->
          fun.(peer, from_unix, to_unix)
          |> normalize_fetch_result()

        _other ->
          peer
          |> PeerUrl.segments_url(from_unix, to_unix)
          |> http_get_json()
          |> normalize_fetch_result()
      end
    end)
  end

  defp coverage_from_unix(%Config{} = config, from_unix) do
    lookbehind_sec =
      config
      |> Map.get(:segment_duration)
      |> seconds_value()
      |> Kernel.*(3)
      |> max(@min_auto_repair_settle_sec)

    max(0, from_unix - lookbehind_sec)
  end

  defp repair_to_unix(%Config{} = config, %Failover{} = failover, now_unix, opts) do
    if auto_repair?(opts) do
      max(0, now_unix - auto_repair_settle_sec(config, failover, opts))
    else
      now_unix
    end
  end

  defp auto_repair_settle_sec(%Config{} = config, %Failover{} = failover, opts) do
    case Keyword.get(opts, :auto_repair_settle_sec) do
      value when is_integer(value) and value >= 0 ->
        value

      _other ->
        max(
          @min_auto_repair_settle_sec,
          max(
            config
            |> Map.get(:segment_duration)
            |> seconds_value()
            |> Kernel.*(3),
            failover.repair_delete_grace_sec || 0
          )
        )
    end
  end

  defp seconds_value(value) when is_integer(value) and value > 0, do: value
  defp seconds_value(value) when is_float(value) and value > 0, do: ceil(value)
  defp seconds_value(_value), do: 0

  defp fetch_remote_ranges(%PeerUrl{} = peer, opts) do
    with_retry(opts, fn ->
      case Keyword.get(opts, :fetch_recording_status_fun) do
        fun when is_function(fun, 1) ->
          fun.(peer)
          |> normalize_recording_status_result()

        _other ->
          peer
          |> PeerUrl.recording_status_url()
          |> http_get_json()
          |> normalize_recording_status_result()
      end
    end)
  end

  defp normalize_recording_status_result({:ok, status}) do
    ranges =
      status
      |> List.wrap()
      |> Enum.flat_map(fn
        %{"ranges" => ranges} when is_list(ranges) -> ranges
        %{ranges: ranges} when is_list(ranges) -> ranges
        _other -> []
      end)
      |> Enum.flat_map(&range_bounds_from_status/1)
      |> merge_ranges()

    {:ok, ranges}
  end

  defp normalize_recording_status_result({:error, _reason} = error), do: error
  defp normalize_recording_status_result(other), do: {:error, {:bad_recording_status, other}}

  defp fetch_playlist_segments(%PeerUrl{} = peer, from_unix, to_unix, opts) do
    with_retry(opts, fn ->
      case Keyword.get(opts, :fetch_playlist_fun) do
        fun when is_function(fun, 3) ->
          fun.(peer, from_unix, to_unix)
          |> normalize_playlist_result(peer)

        _other ->
          peer
          |> PeerUrl.dvr_playlist_url(from_unix, to_unix)
          |> http_get_text()
          |> normalize_playlist_result(peer)
      end
    end)
  end

  defp normalize_playlist_result({:ok, playlist}, %PeerUrl{} = peer) when is_binary(playlist) do
    {:ok, parse_hls_playlist_segments(peer, playlist)}
  end

  defp normalize_playlist_result({:error, _reason} = error, _peer), do: error
  defp normalize_playlist_result(other, _peer), do: {:error, {:bad_hls_playlist, other}}

  defp parse_hls_playlist_segments(%PeerUrl{} = peer, playlist) when is_binary(playlist) do
    playlist
    |> String.split("\n")
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.reduce({[], %{duration: nil, byterange: nil, init_byterange: nil}}, fn line,
                                                                                   {segments,
                                                                                    state} ->
      cond do
        String.starts_with?(line, "#EXTINF:") ->
          {segments, %{state | duration: parse_extinf_duration(line)}}

        String.starts_with?(line, "#EXT-X-BYTERANGE:") ->
          {segments, %{state | byterange: parse_byterange_line(line)}}

        String.starts_with?(line, "#EXT-X-MAP:") ->
          {segments, %{state | init_byterange: parse_map_byterange(line)}}

        String.starts_with?(line, "#") ->
          {segments, state}

        true ->
          case playlist_segment_from_uri(peer, line, state) do
            nil -> {segments, %{state | duration: nil, byterange: nil}}
            segment -> {[segment | segments], %{state | duration: nil, byterange: nil}}
          end
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp parse_extinf_duration(line) do
    line
    |> String.trim_leading("#EXTINF:")
    |> String.split(",", parts: 2)
    |> List.first()
    |> parse_float()
  end

  defp parse_byterange_line(line) do
    line
    |> String.trim_leading("#EXT-X-BYTERANGE:")
    |> parse_byterange_spec()
  end

  defp parse_map_byterange(line) do
    case Regex.run(~r/BYTERANGE="([^"]+)"/, line, capture: :all_but_first) do
      [range] -> parse_byterange_spec(range)
      _other -> nil
    end
  end

  defp parse_byterange_spec(spec) when is_binary(spec) do
    case String.split(spec, "@", parts: 2) do
      [length, offset] ->
        with {length, ""} <- Integer.parse(length),
             {offset, ""} <- Integer.parse(offset) do
          byterange(offset, length)
        else
          _other -> nil
        end

      [length] ->
        with {length, ""} <- Integer.parse(length) do
          byterange(0, length)
        else
          _other -> nil
        end
    end
  end

  defp parse_byterange_spec(_spec), do: nil

  defp playlist_segment_from_uri(%PeerUrl{} = peer, uri, state) do
    with {:ok, relative} <- relative_from_media_uri(peer.stream_name, uri),
         {:ok, relative_entry} <- StorageLayout.segment_entry_from_relative(relative) do
      %{
        "unix" => relative_entry.unix,
        "unixMs" => relative_entry.unix_ms,
        "duration" => state.duration,
        "relative" => relative,
        "mediaUrl" => uri,
        "initByteRange" => state.init_byterange,
        "segmentByteRange" => state.byterange
      }
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()
    else
      _other -> nil
    end
  end

  defp relative_from_media_uri(camera_name, uri) when is_binary(camera_name) and is_binary(uri) do
    path =
      uri
      |> URI.parse()
      |> Map.get(:path)

    parts =
      path
      |> to_string()
      |> String.trim_leading("/")
      |> String.split("/", trim: true)

    relative_parts =
      case parts do
        ["dvr", ^camera_name | relative] -> relative
        ["dvr", "v", _volume_id, ^camera_name | relative] -> relative
        _other -> []
      end

    case relative_parts do
      [] ->
        {:error, :invalid_hls_segment_uri}

      parts ->
        relative =
          parts
          |> Path.join()
          |> hls_segment_relative_to_archive_relative()

        if StorageLayout.segment_file?(relative) do
          {:ok, relative}
        else
          {:error, :invalid_hls_segment_uri}
        end
    end
  end

  defp relative_from_media_uri(_camera_name, _uri), do: {:error, :invalid_hls_segment_uri}

  defp hls_segment_relative_to_archive_relative(relative) do
    if String.ends_with?(relative, ".mp4") do
      String.trim_trailing(relative, ".mp4") <> ".fmp4"
    else
      relative
    end
  end

  defp range_bounds_from_status(%{} = range) do
    from = number_value(range, "from", :from)
    duration = number_value(range, "duration", :duration)
    to = number_value(range, "to", :to)

    cond do
      is_number(from) and is_number(duration) and duration > 0 ->
        [{floor(from), ceil(from + duration)}]

      is_number(from) and is_number(to) and to > from ->
        [{floor(from), ceil(to)}]

      true ->
        []
    end
  end

  defp range_bounds_from_status(_range), do: []

  defp clip_ranges(ranges, from_unix, to_unix) do
    ranges
    |> Enum.map(fn {from, to} -> {max(from, from_unix), min(to, to_unix)} end)
    |> Enum.filter(fn {from, to} -> to > from end)
    |> merge_ranges()
  end

  defp subtract_ranges(remote_ranges, local_ranges) do
    local_ranges = merge_ranges(local_ranges)

    remote_ranges
    |> merge_ranges()
    |> Enum.flat_map(fn remote_range ->
      Enum.reduce(local_ranges, [remote_range], &subtract_range_from_fragments/2)
    end)
    |> merge_ranges()
  end

  defp subtract_range_from_fragments({local_from, local_to}, fragments) do
    Enum.flat_map(fragments, fn {from, to} ->
      cond do
        local_to <= from or local_from >= to ->
          [{from, to}]

        local_from <= from and local_to >= to ->
          []

        local_from <= from ->
          [{local_to, to}]

        local_to >= to ->
          [{from, local_from}]

        true ->
          [{from, local_from}, {local_to, to}]
      end
    end)
  end

  defp merge_ranges(ranges) when is_list(ranges) do
    ranges
    |> Enum.filter(fn
      {from, to} -> is_number(from) and is_number(to) and to > from
      _other -> false
    end)
    |> Enum.map(fn {from, to} -> {floor(from), ceil(to)} end)
    |> Enum.sort_by(fn {from, to} -> {from, to} end)
    |> Enum.reduce([], fn {from, to}, acc ->
      case acc do
        [{current_from, current_to} | rest] when from <= current_to ->
          [{current_from, max(current_to, to)} | rest]

        _other ->
          [{from, to} | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp dedupe_segments(segments) do
    Enum.uniq_by(segments, fn segment ->
      Map.get(segment, "relative") || Map.get(segment, :relative) || Map.get(segment, "mediaUrl")
    end)
  end

  defp normalize_fetch_result({:ok, %{"segments" => segments}}) when is_list(segments),
    do: {:ok, segments}

  defp normalize_fetch_result({:ok, %{segments: segments}}) when is_list(segments),
    do: {:ok, segments}

  defp normalize_fetch_result({:ok, segments}) when is_list(segments), do: {:ok, segments}
  defp normalize_fetch_result({:error, _reason} = error), do: error
  defp normalize_fetch_result(other), do: {:error, {:bad_segments_manifest, other}}

  defp http_get_json(url) when is_binary(url) do
    with :ok <- ensure_http_started(),
         {:ok, {{_http, status, _reason}, _headers, body}} when status in 200..299 <-
           :httpc.request(
             :get,
             {String.to_charlist(url), []},
             [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms],
             body_format: :binary
           ),
         {:ok, decoded} <- Jason.decode(body) do
      {:ok, decoded}
    else
      {:ok, {{_http, status, reason}, _headers, body}} ->
        {:error, {:http_status, status, reason, response_error(body)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp http_get_text(url) when is_binary(url) do
    with :ok <- ensure_http_started(),
         {:ok, {{_http, status, _reason}, _headers, body}} when status in 200..299 <-
           :httpc.request(
             :get,
             {String.to_charlist(url), []},
             [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms],
             body_format: :binary
           ) do
      {:ok, body}
    else
      {:ok, {{_http, status, reason}, _headers, body}} ->
        {:error, {:http_status, status, reason, response_error(body)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp http_post_json(url, payload) when is_binary(url) and is_map(payload) do
    body = Jason.encode!(payload)

    with :ok <- ensure_http_started(),
         {:ok, {{_http, status, _reason}, _headers, response_body}} when status in 200..299 <-
           :httpc.request(
             :post,
             {String.to_charlist(url), [], ~c"application/json", body},
             [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms],
             body_format: :binary
           ) do
      {:ok, response_body}
    else
      {:ok, {{_http, status, reason}, _headers, response_body}} ->
        {:error, {:http_status, status, reason, response_error(response_body)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp local_entries(camera_name, from_unix, to_unix) do
    SegmentIndex.entries_in_range(camera_name, from_unix, to_unix)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp import_segment(%Config{} = config, %Camera{} = camera, %PeerUrl{} = peer, segment, opts) do
    with {:ok, relative_entry} <- StorageLayout.segment_entry_from_relative(segment.relative),
         {:ok, %Volume{} = volume} <- default_write_volume(config),
         full_path when is_binary(full_path) <-
           ArchiveStorage.segment_path(volume, camera.name, segment.relative) do
      import_segment_to_path(
        config,
        camera,
        peer,
        segment,
        opts,
        full_path,
        volume,
        relative_entry
      )
    else
      :ignore ->
        %{
          status: :error,
          reason: :invalid_relative,
          relative: segment.relative,
          unix: segment.unix
        }

      {:error, reason} ->
        %{status: :error, reason: inspect(reason), relative: segment.relative, unix: segment.unix}

      nil ->
        %{
          status: :error,
          reason: :invalid_destination,
          relative: segment.relative,
          unix: segment.unix
        }
    end
  end

  defp import_segment_to_path(
         %Config{} = config,
         %Camera{} = camera,
         %PeerUrl{} = peer,
         segment,
         opts,
         full_path,
         %Volume{} = volume,
         relative_entry
       ) do
    tmp_path = "#{full_path}.repair.#{System.unique_integer([:positive])}.tmp"

    with false <- RawFileIO.exists?(full_path, source: :failover_repair_import_target_exists),
         :ok <- RawFileIO.mkdir_p(Path.dirname(full_path)),
         {:ok, _bytes} <- download_segment_to_file(peer, segment, tmp_path, opts),
         :ok <- RawFileIO.rename(tmp_path, full_path),
         :ok <- register_segment(config, camera, volume, full_path, relative_entry, segment) do
      %{status: :imported, relative: segment.relative, unix: segment.unix}
    else
      true ->
        %{
          status: :skipped,
          reason: :already_exists,
          relative: segment.relative,
          unix: segment.unix
        }

      :ignore ->
        %{
          status: :error,
          reason: :invalid_relative,
          relative: segment.relative,
          unix: segment.unix
        }

      {:error, reason} ->
        _ = RawFileIO.rm(tmp_path)
        %{status: :error, reason: inspect(reason), relative: segment.relative, unix: segment.unix}

      nil ->
        _ = RawFileIO.rm(tmp_path)

        %{
          status: :error,
          reason: :invalid_destination,
          relative: segment.relative,
          unix: segment.unix
        }
    end
  end

  defp overlap_result(segment) do
    %{
      status: :skipped,
      reason: :overlaps_local_archive,
      relative: segment.relative,
      unix: segment.unix,
      unixMs: segment.unix_ms,
      duration: segment.duration
    }
  end

  defp maybe_log_overlap_warning(_camera_name, [], _peer_url), do: :ok

  defp maybe_log_overlap_warning(camera_name, overlapping_segments, peer_url) do
    Log.append(
      camera_name,
      :warning,
      "Failover repair skipped overlapping backup segments: #{camera_name}",
      %{
        event: "failover_repair_overlap_skipped",
        camera: camera_name,
        peerUrl: PeerUrl.mask(peer_url),
        overlapSegments: length(overlapping_segments),
        examples:
          overlapping_segments
          |> Enum.take(5)
          |> Enum.map(&overlap_result/1)
      }
    )

    :ok
  rescue
    _error -> :ok
  catch
    :exit, _reason -> :ok
  end

  defp maybe_ack_repaired_segments(
         _camera_name,
         _peer,
         %Failover{repair_delete_on_backup: false},
         summary,
         _missing_segments,
         _import_results,
         _overlapping_segments,
         _opts
       ) do
    Map.put(summary, :repairAckStatus, "disabled")
  end

  defp maybe_ack_repaired_segments(
         camera_name,
         %PeerUrl{} = peer,
         %Failover{repair_delete_on_backup: true} = failover,
         summary,
         missing_segments,
         import_results,
         overlapping_segments,
         opts
       ) do
    ack_overlap_segments? = ack_overlapping_segments?(opts, missing_segments)

    ranges =
      missing_segments
      |> successfully_repaired_segments(import_results)
      |> Kernel.++(if ack_overlap_segments?, do: overlapping_segments, else: [])
      |> ack_ranges_from_segments()

    cond do
      auto_repair?(opts) and missing_segments == [] and overlapping_segments != [] ->
        Map.put(summary, :repairAckStatus, "skipped_overlap_only")

      ranges == [] ->
        Map.put(summary, :repairAckStatus, "empty")

      true ->
        payload = %{
          ranges: ranges,
          deleteGraceSec: max(failover.repair_delete_grace_sec || 0, 0)
        }

        case post_repair_ack(peer, payload, opts) do
          :ok ->
            Log.append(camera_name, :info, "Failover repair ack accepted: #{camera_name}", %{
              source: "failover",
              event: "failover_repair_ack_accepted",
              camera: camera_name,
              peerUrl: PeerUrl.mask(peer.url),
              acknowledgedRanges: ranges,
              deleteGraceSec: payload.deleteGraceSec
            })

            summary
            |> Map.put(:repairAckStatus, "accepted")
            |> Map.put(:repairAckRanges, ranges)

          {:error, reason} ->
            Log.append(camera_name, :warning, "Failover repair ack failed: #{camera_name}", %{
              source: "failover",
              event: "failover_repair_ack_failed",
              camera: camera_name,
              peerUrl: PeerUrl.mask(peer.url),
              acknowledgedRanges: ranges,
              deleteGraceSec: payload.deleteGraceSec,
              reason: inspect(reason)
            })

            summary
            |> Map.put(:repairAckStatus, "failed")
            |> Map.put(:repairAckRanges, ranges)
            |> Map.put(:repairAckError, inspect(reason))
        end
    end
  rescue
    error ->
      summary
      |> Map.put(:repairAckStatus, "failed")
      |> Map.put(:repairAckError, inspect(error))
  catch
    :exit, reason ->
      summary
      |> Map.put(:repairAckStatus, "failed")
      |> Map.put(:repairAckError, inspect(reason))
  end

  defp successfully_repaired_segments(missing_segments, import_results) do
    missing_segments
    |> Enum.zip(import_results)
    |> Enum.flat_map(fn {segment, result} ->
      if repaired_result?(result), do: [segment], else: []
    end)
  end

  defp repaired_result?(%{status: :imported}), do: true
  defp repaired_result?(%{status: :skipped, reason: :already_exists}), do: true
  defp repaired_result?(_result), do: false

  defp ack_overlapping_segments?(opts, missing_segments) do
    not auto_repair?(opts) or missing_segments != []
  end

  defp ack_ranges_from_segments(segments) do
    segments
    |> Enum.flat_map(fn segment ->
      {from_unix, to_unix} = segment_range(segment)

      if to_unix > from_unix do
        [%{from: from_unix, to: to_unix}]
      else
        []
      end
    end)
    |> merge_ack_ranges()
  end

  defp merge_ack_ranges(ranges) do
    ranges
    |> Enum.sort_by(&{&1.from, &1.to})
    |> Enum.reduce([], fn range, acc ->
      case acc do
        [%{to: previous_to} = previous | rest] when range.from <= previous_to ->
          [Map.put(previous, :to, max(previous_to, range.to)) | rest]

        _other ->
          [range | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp post_repair_ack(%PeerUrl{} = peer, payload, opts) when is_map(payload) do
    case Keyword.get(opts, :post_repair_ack_fun) do
      fun when is_function(fun, 2) ->
        fun.(peer, payload)
        |> normalize_repair_ack_result()

      _other ->
        peer
        |> PeerUrl.repair_ack_url()
        |> http_post_json(payload)
        |> normalize_repair_ack_result()
    end
  end

  defp normalize_repair_ack_result(:ok), do: :ok
  defp normalize_repair_ack_result({:ok, _body}), do: :ok
  defp normalize_repair_ack_result({:error, _reason} = error), do: error
  defp normalize_repair_ack_result(other), do: {:error, {:bad_repair_ack_response, other}}

  defp default_write_volume(%Config{} = config) do
    case ArchiveStorage.default_write_volume(config) do
      %Volume{} = volume -> {:ok, volume}
      _other -> {:error, :no_write_volume}
    end
  end

  defp download_segment_to_file(%PeerUrl{} = peer, %{media_url: media_url}, tmp_path, opts) do
    url = PeerUrl.media_url(peer, media_url)

    with_retry(opts, fn ->
      offset = file_size(tmp_path)

      url
      |> download_chunk(offset, opts)
      |> write_download_chunk(tmp_path, offset)
    end)
  end

  defp with_retry(opts, fun) when is_function(fun, 0) do
    attempts =
      opts
      |> Keyword.get(:repair_attempts, @default_repair_attempts)
      |> normalize_attempts()

    delay_ms =
      opts
      |> Keyword.get(:repair_retry_delay_ms, @default_retry_delay_ms)
      |> normalize_retry_delay_ms()

    retry(fun, attempts, delay_ms)
  end

  defp retry(fun, attempts_left, delay_ms) do
    case fun.() do
      {:error, _reason} when attempts_left > 1 ->
        if delay_ms > 0, do: Process.sleep(delay_ms)
        retry(fun, attempts_left - 1, delay_ms)

      other ->
        other
    end
  end

  defp normalize_attempts(value) when is_integer(value) and value > 0, do: value
  defp normalize_attempts(_value), do: @default_repair_attempts

  defp normalize_retry_delay_ms(value) when is_integer(value) and value >= 0, do: value
  defp normalize_retry_delay_ms(_value), do: @default_retry_delay_ms

  defp download_chunk(url, offset, opts) when is_binary(url) and is_integer(offset) do
    case Keyword.get(opts, :download_fun) do
      fun when is_function(fun, 2) -> fun.(url, offset)
      fun when is_function(fun, 1) -> fun.(url)
      _other -> http_get_binary(url, offset)
    end
  end

  defp http_get_binary(url, offset) when is_binary(url) do
    headers =
      if is_integer(offset) and offset > 0 do
        [{~c"Range", String.to_charlist("bytes=#{offset}-")}]
      else
        []
      end

    with :ok <- ensure_http_started(),
         {:ok, {{_http, status, _reason}, _headers, body}} when status in 200..299 <-
           :httpc.request(
             :get,
             {String.to_charlist(url), headers},
             [timeout: @request_timeout_ms, connect_timeout: @request_timeout_ms],
             body_format: :binary
           ) do
      cond do
        offset > 0 and status == 200 ->
          {:ok, body, :replace}

        true ->
          {:ok, body}
      end
    else
      {:ok, {{_http, status, reason}, _headers, body}} ->
        {:error, {:http_status, status, reason, response_error(body)}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp write_download_chunk({:ok, body}, tmp_path, offset) when is_binary(body) do
    append_or_replace_download_body(tmp_path, body, offset, :append)
  end

  defp write_download_chunk({:ok, body, :replace}, tmp_path, _offset) when is_binary(body) do
    append_or_replace_download_body(tmp_path, body, 0, :replace)
  end

  defp write_download_chunk({:error, {:partial_body, body, reason}}, tmp_path, offset)
       when is_binary(body) do
    _ = append_or_replace_download_body(tmp_path, body, offset, :append)
    {:error, reason}
  end

  defp write_download_chunk({:error, {:partial_body, body, :replace, reason}}, tmp_path, _offset)
       when is_binary(body) do
    _ = append_or_replace_download_body(tmp_path, body, 0, :replace)
    {:error, reason}
  end

  defp write_download_chunk({:error, _reason} = error, _tmp_path, _offset), do: error

  defp append_or_replace_download_body(tmp_path, body, offset, mode)
       when is_binary(tmp_path) and is_binary(body) do
    write_mode =
      cond do
        mode == :replace -> [:write, :binary]
        offset > 0 -> [:append, :binary]
        true -> [:write, :binary]
      end

    with :ok <- RawFileIO.mkdir_p(Path.dirname(tmp_path)),
         :ok <- write_download_body(tmp_path, body, write_mode) do
      {:ok, file_size(tmp_path)}
    end
  end

  defp file_size(path) when is_binary(path) do
    case RawFileIO.stat(path) do
      {:ok, %{size: size}} when is_integer(size) and size > 0 -> size
      _other -> 0
    end
  end

  defp write_download_body(tmp_path, body, write_mode) do
    if :append in write_mode do
      RawFileIO.append(tmp_path, body, source: :failover_repair_download_append)
    else
      RawFileIO.write(tmp_path, body)
    end
  end

  defp register_segment(
         %Config{} = config,
         %Camera{} = camera,
         %Volume{} = volume,
         full_path,
         relative_entry,
         segment
       ) do
    context = ArchiveTargetBroker.build_config_context(config)
    duration = segment.duration || 0

    metadata =
      %{
        duration: duration,
        duration_exact: is_number(segment.duration),
        base_decode_time: segment.base_decode_time,
        fragment_count: segment.fragment_count,
        init_byterange: segment.init_byterange,
        segment_byterange: segment.segment_byterange
      }
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    ArchiveTargetBroker.register_committed_segment(
      context,
      camera.name,
      volume.id,
      full_path,
      relative_entry.relative,
      relative_entry.hour_key,
      relative_entry.unix_ms,
      duration,
      metadata
    )
  end

  defp normalize_segment(%{} = segment) do
    relative = value(segment, "relative", :relative)
    unix = int_value(segment, "unix", :unix)
    unix_ms = int_value(segment, "unixMs", :unixMs) || int_value(segment, "unix_ms", :unix_ms)
    duration = number_value(segment, "duration", :duration)
    media_url = value(segment, "mediaUrl", :mediaUrl) || value(segment, "media_url", :media_url)

    with true <- is_binary(relative) and relative != "",
         true <- StorageLayout.segment_file?(relative),
         true <- is_integer(unix) or is_integer(unix_ms),
         true <- is_binary(media_url) and media_url != "" do
      unix = unix || div(unix_ms, 1_000)

      %{
        relative: relative,
        unix: unix,
        unix_ms: unix_ms || unix * 1_000,
        duration: duration,
        media_url: media_url,
        base_decode_time: int_value(segment, "baseDecodeTime", :baseDecodeTime),
        fragment_count: int_value(segment, "fragmentCount", :fragmentCount),
        init_byterange: byterange_value(segment, "initByteRange", :initByteRange),
        segment_byterange: byterange_value(segment, "segmentByteRange", :segmentByteRange)
      }
    else
      _other -> nil
    end
  end

  defp normalize_segment(_segment), do: nil

  defp covered_by_local_archive?(segment, local_ranges) do
    {segment_from, segment_to} = segment_range(segment)

    subtract_ranges([{segment_from, segment_to}], local_ranges) == []
  end

  defp entry_range(%{} = entry, fallback_duration) do
    unix = int_value(entry, :unix, "unix")
    unix_ms = int_value(entry, :unix_ms, "unix_ms")
    duration = number_value(entry, :duration, "duration")

    cond do
      is_integer(unix) ->
        [{unix, unix + local_entry_duration(duration, fallback_duration)}]

      is_integer(unix_ms) ->
        unix = div(unix_ms, 1_000)
        [{unix, unix + local_entry_duration(duration, fallback_duration)}]

      true ->
        []
    end
  end

  defp entry_range(_entry, _fallback_duration), do: []

  defp segment_range(%{unix: unix, duration: duration}) do
    {unix, unix + max_duration(duration)}
  end

  defp max_duration(duration) when is_number(duration) and duration > 0, do: max(duration, 1)
  defp max_duration(_duration), do: 1

  defp local_entry_duration(duration, _fallback_duration)
       when is_number(duration) and duration > 0 do
    max(duration, 1)
  end

  defp local_entry_duration(_duration, fallback_duration), do: fallback_duration

  defp local_segment_duration do
    case Store.get().segment_duration do
      value when is_integer(value) and value > 0 -> value
      value when is_float(value) and value > 0 -> value
      _other -> 4
    end
  rescue
    _error -> 4
  catch
    :exit, _reason -> 4
  end

  defp value(map, key, fallback_key) do
    Map.get(map, key) || Map.get(map, fallback_key)
  end

  defp int_value(map, key, fallback_key) do
    case value(map, key, fallback_key) do
      value when is_integer(value) -> value
      value when is_float(value) -> trunc(value)
      value when is_binary(value) -> parse_int(value)
      _other -> nil
    end
  end

  defp parse_int(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp number_value(map, key, fallback_key) do
    case value(map, key, fallback_key) do
      value when is_integer(value) -> value * 1.0
      value when is_float(value) -> value
      value when is_binary(value) -> parse_float(value)
      _other -> nil
    end
  end

  defp parse_float(value) do
    case Float.parse(value) do
      {float, ""} -> float
      _other -> nil
    end
  end

  defp byterange_value(map, key, fallback_key) do
    case value(map, key, fallback_key) do
      %{"offset" => offset, "length" => length} -> byterange(offset, length)
      %{offset: offset, length: length} -> byterange(offset, length)
      _other -> nil
    end
  end

  defp byterange(offset, length)
       when is_integer(offset) and is_integer(length) and offset >= 0 and length > 0 do
    %{offset: offset, length: length}
  end

  defp byterange(_offset, _length), do: nil

  defp count_results(results, status), do: Enum.count(results, &(Map.get(&1, :status) == status))

  defp auto_repair?(opts), do: Keyword.get(opts, :auto, false) == true

  defp log_repair_attempt?(opts, missing_segments) do
    not auto_repair?(opts) or missing_segments != []
  end

  defp log_repair_result?(opts, {:ok, summary}) do
    not auto_repair?(opts) or
      Map.get(summary, :missingSegments, 0) > 0 or
      Map.get(summary, :importedSegments, 0) > 0 or
      Map.get(summary, :failedSegments, 0) > 0 or
      Map.get(summary, :repairAckStatus) == "failed"
  end

  defp log_repair_result?(_opts, {:error, _reason}), do: true

  defp maybe_log_repair_result(camera_name, result, opts) do
    if log_repair_result?(opts, result) do
      log_repair_result(camera_name, result)
    end
  end

  defp log_repair_started(camera_name, %Failover{} = failover, from_unix, to_unix) do
    Log.append(camera_name, :info, "Failover repair started: #{camera_name}", %{
      source: "failover",
      event: "failover_repair_started",
      camera: camera_name,
      peerUrl: PeerUrl.mask(failover.peer_url),
      from: from_unix,
      to: to_unix
    })
  end

  defp log_repair_result(camera_name, {:ok, summary}) do
    Log.append(camera_name, :info, "Failover repair completed: #{camera_name}", %{
      source: "failover",
      event: "failover_repair_completed",
      camera: camera_name,
      peerUrl: Map.get(summary, :peerUrl),
      from: Map.get(summary, :from),
      to: Map.get(summary, :to),
      remoteSegments: Map.get(summary, :remoteSegments),
      missingSegments: Map.get(summary, :missingSegments),
      overlapSegments: Map.get(summary, :overlapSegments),
      importedSegments: Map.get(summary, :importedSegments),
      skippedSegments: Map.get(summary, :skippedSegments),
      failedSegments: Map.get(summary, :failedSegments),
      repairAckStatus: Map.get(summary, :repairAckStatus),
      repairAckError: Map.get(summary, :repairAckError),
      splitBrainSuspected: Map.get(summary, :splitBrainSuspected)
    })
  end

  defp log_repair_result(camera_name, {:error, reason}) do
    Log.append(camera_name, :error, "Failover repair failed: #{camera_name}", %{
      source: "failover",
      event: "failover_repair_failed",
      camera: camera_name,
      reason: inspect(reason)
    })
  end

  defp record_result(camera_name, {:ok, summary}) do
    EventStore.record_repair(camera_name, "completed", Map.drop(summary, [:results]))
  end

  defp record_result(camera_name, {:error, reason}) do
    EventStore.record_repair(camera_name, "failed", %{reason: inspect(reason)})
  end

  defp ensure_http_started do
    with {:ok, _apps} <- Application.ensure_all_started(:inets),
         {:ok, _apps} <- Application.ensure_all_started(:ssl) do
      :ok
    else
      {:error, {:already_started, _app}} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  defp response_error(body) when is_binary(body) and byte_size(body) > 0 do
    binary_part(body, 0, min(byte_size(body), 256))
  end

  defp response_error(_body), do: nil
end
