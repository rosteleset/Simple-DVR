defmodule SesameDvr.Ingest.HlsPassthroughProducer do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.ArchiveSegmentCommit
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.LogRedactor

  @behaviour SesameDvr.Ingest.Producer

  @poll_ms 1_000
  @request_timeout_ms 15_000
  @seen_limit 2_048
  @default_segment_duration 4.0

  @impl true
  def name, do: "hls_passthrough"

  @impl true
  def log_source, do: "hls_passthrough"

  @impl true
  def start(%Config{} = config, %Camera{} = camera, start_unix) do
    case GenServer.start_link(__MODULE__, {config, camera, start_unix}) do
      {:ok, pid} ->
        {:ok,
         %{
           pid: pid,
           args: producer_args(camera),
           started_at_unix: start_unix
         }}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @impl true
  def stop(%{pid: pid}, timeout_ms, _signal_poll_ms) when is_pid(pid) do
    GenServer.stop(pid, :normal, timeout_ms)
  catch
    :exit, _reason -> :ok
  end

  def stop(_handle, _timeout_ms, _signal_poll_ms), do: :ok

  @impl true
  def request_stop(%{pid: pid}) when is_pid(pid) do
    send(pid, :stop)
    :ok
  end

  def request_stop(_handle), do: :ok

  @impl true
  def alive?(%{pid: pid}) when is_pid(pid), do: Process.alive?(pid)
  def alive?(_handle), do: false

  def failure_reason(%{pid: pid}) when is_pid(pid) do
    if Process.alive?(pid) do
      GenServer.call(pid, :failure_reason, 1_000)
    else
      "hls_passthrough_not_running"
    end
  catch
    :exit, _reason -> nil
  end

  def failure_reason(_handle), do: nil

  @impl true
  def runtime_info(handle), do: runtime_info(handle, [])

  def runtime_info(%{pid: pid, args: args, started_at_unix: started_at_unix}, _opts)
      when is_pid(pid) do
    stats =
      if Process.alive?(pid) do
        GenServer.call(pid, :stats, 1_000)
      else
        %{}
      end

    %{
      port: nil,
      os_pid: nil,
      args: args,
      started_at_unix: started_at_unix,
      native_thread_id: nil,
      native_thread_name: nil,
      metadata_persist_result: :skipped,
      ingest_stats: stats
    }
  catch
    :exit, _reason ->
      runtime_info(nil)
  end

  def runtime_info(_handle, _opts) do
    %{
      port: nil,
      os_pid: nil,
      args: [],
      started_at_unix: nil,
      native_thread_id: nil,
      native_thread_name: nil,
      metadata_persist_result: :skipped,
      ingest_stats: %{}
    }
  end

  @impl true
  def init({%Config{} = config, %Camera{} = camera, start_unix}) do
    _ = Application.ensure_all_started(:inets)
    source = normalize_source(camera.source)
    fallback_source = normalize_source(camera.fallback_source)

    state = %{
      config: config,
      camera: camera,
      source: source,
      fallback_source: fallback_source,
      segment_commit: ArchiveSegmentCommit.new(config),
      started_at_unix: start_unix,
      seen: MapSet.new(),
      seen_order: :queue.new(),
      generated_unix_ms: nil,
      last_error: nil,
      stats: empty_stats(fallback_source),
      timer_ref: nil
    }

    {:ok, schedule_poll(state, 0)}
  end

  @impl true
  def handle_call(:stats, _from, state), do: {:reply, state.stats, state}
  def handle_call(:failure_reason, _from, state), do: {:reply, state.last_error, state}

  @impl true
  def handle_info(:poll, state) do
    {:noreply, state |> Map.put(:timer_ref, nil) |> poll_once() |> schedule_poll()}
  end

  def handle_info(:stop, state), do: {:stop, :normal, state}
  def handle_info(_message, state), do: {:noreply, state}

  defp poll_once(%{source: nil, fallback_source: nil} = state) do
    put_error(state, "missing_hls_source")
  end

  defp poll_once(%{source: source} = state) do
    source
    |> fetch_media_playlist()
    |> consume_source_result(state, source, false)
  end

  defp fetch_media_playlist(source) do
    case http_get(source) do
      {:ok, playlist} ->
        case media_playlist(source, playlist) do
          {:ok, media_source, media_playlist} ->
            {:ok, media_source, media_playlist}

          {:error, reason} ->
            {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp consume_source_result(
         {:ok, media_source, media_playlist},
         state,
         _source,
         fallback_active?
       ) do
    state
    |> set_fallback_active(fallback_active?)
    |> clear_error()
    |> consume_playlist(media_playlist, media_source)
  end

  defp consume_source_result(
         {:error, reason},
         %{fallback_source: fallback_source} = state,
         _source,
         false
       )
       when is_binary(fallback_source) do
    state = increment_fallback_attempts(state)

    fallback_source
    |> fetch_media_playlist()
    |> case do
      {:ok, _media_source, _media_playlist} = result ->
        consume_source_result(result, state, fallback_source, true)

      {:error, fallback_reason} ->
        state
        |> set_fallback_active(false)
        |> put_error(
          "playlist_fetch_failed:primary=#{inspect(reason)} fallback=#{inspect(fallback_reason)}"
        )
    end
  end

  defp consume_source_result({:error, reason}, state, _source, _fallback_active?) do
    state
    |> set_fallback_active(false)
    |> put_error("playlist_fetch_failed:#{inspect(reason)}")
  end

  defp producer_args(%Camera{} = camera) do
    args = ["hls_passthrough", "--source", camera.source || ""]

    case normalize_source(camera.fallback_source) do
      nil -> args
      "" -> args
      fallback_source -> args ++ ["--fallback-source", fallback_source]
    end
  end

  defp consume_playlist(state, playlist, source) do
    playlist
    |> parse_playlist(source)
    |> Enum.reduce(state, &consume_segment/2)
  end

  defp consume_segment(%{uri: uri} = segment, state) do
    cond do
      MapSet.member?(state.seen, uri) ->
        state

      true ->
        case http_get(uri) do
          {:ok, body} ->
            if playlist_body?(body) do
              put_error(state, "segment_fetch_returned_playlist:#{uri}")
            else
              case write_segment(segment, body, state) do
                %{last_error: nil} = state -> remember_seen(state, uri)
                state -> state
              end
            end

          {:error, reason} ->
            put_error(state, "segment_fetch_failed:#{inspect(reason)}")
        end
    end
  end

  defp write_segment(%{program_date_time_ms: pdt_ms, duration: duration, uri: uri}, body, state) do
    {unix_ms, state} = segment_unix_ms(state, pdt_ms, duration)

    with {:ok, target} <-
           FileContract.hls_passthrough_segment_target(state.config, state.camera, unix_ms),
         metadata <- hls_segment_metadata(target, body, duration, uri),
         :ok <- maybe_write_hls_segment(target, body),
         {:ok, segment_commit} <-
           ArchiveSegmentCommit.register(
             state.segment_commit,
             state.camera,
             target,
             metadata,
             unix_ms,
             Map.get(metadata, :duration, @default_segment_duration)
           ) do
      state
      |> Map.put(:segment_commit, segment_commit)
      |> update_stats(byte_size(body), unix_ms)
      |> clear_error()
    else
      {:error, reason} ->
        put_error(state, "segment_write_failed:#{inspect(reason)}")

      other ->
        put_error(state, "segment_write_failed:#{inspect(other)}")
    end
  end

  defp write_segment(_segment, _body, state), do: put_error(state, "bad_segment")

  defp hls_segment_metadata(target, body, duration, uri) do
    target
    |> base_hls_segment_metadata(body, duration, uri)
    |> maybe_put_memory_payload(target, body)
  end

  defp base_hls_segment_metadata(_target, body, duration, uri) do
    %{
      layout: :hls_passthrough,
      bytes: byte_size(body),
      duration: duration || @default_segment_duration,
      duration_exact: true,
      source_uri: uri
    }
  end

  defp maybe_put_memory_payload(metadata, %{volume_id: volume_id}, body) when is_binary(body) do
    if volume_id == LiveBuffer.memory_volume_id() do
      Map.put(metadata, :payload, body)
    else
      metadata
    end
  end

  defp maybe_put_memory_payload(metadata, _target, _body), do: metadata

  defp maybe_write_hls_segment(%{volume_id: volume_id} = target, body) do
    if volume_id == LiveBuffer.memory_volume_id() do
      :ok
    else
      case FileContract.write_archive_segment_direct(target, body,
             register_index: false,
             io_lane: :archive_write,
             io_volume: target.volume
           ) do
        {:ok, _target} -> :ok
        {:error, _reason} = error -> error
      end
    end
  end

  defp segment_unix_ms(state, pdt_ms, _duration) when is_integer(pdt_ms) and pdt_ms >= 0,
    do: {pdt_ms, %{state | generated_unix_ms: pdt_ms}}

  defp segment_unix_ms(state, _pdt_ms, duration) do
    duration =
      case duration do
        value when is_number(value) and value > 0 -> value
        _other -> @default_segment_duration
      end

    step_ms = max(trunc(duration * 1_000), 1)

    now_ms = System.system_time(:millisecond)
    previous_ms = Map.get(state, :generated_unix_ms)

    unix_ms =
      if is_integer(previous_ms),
        do: max(now_ms, previous_ms + step_ms),
        else: now_ms

    {unix_ms, %{state | generated_unix_ms: unix_ms}}
  end

  defp parse_playlist(playlist, source) do
    playlist
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reduce({[], nil, nil}, fn line, {segments, duration, pdt_ms} ->
      line = String.trim(line)

      cond do
        String.starts_with?(line, "#EXTINF:") ->
          {segments, parse_extinf_duration(line), pdt_ms}

        String.starts_with?(line, "#EXT-X-PROGRAM-DATE-TIME:") ->
          {segments, duration, parse_program_date_time(line)}

        line == "" or String.starts_with?(line, "#") ->
          {segments, duration, pdt_ms}

        true ->
          segment = %{
            uri: resolve_uri(source, line),
            duration: duration || @default_segment_duration,
            program_date_time_ms: pdt_ms
          }

          {[segment | segments], nil, nil}
      end
    end)
    |> elem(0)
    |> Enum.reverse()
  end

  defp parse_extinf_duration("#EXTINF:" <> rest) do
    rest
    |> String.split(",", parts: 2)
    |> hd()
    |> Float.parse()
    |> case do
      {duration, _tail} when duration > 0 -> duration
      _other -> @default_segment_duration
    end
  end

  defp parse_program_date_time("#EXT-X-PROGRAM-DATE-TIME:" <> value) do
    value
    |> String.trim()
    |> DateTime.from_iso8601()
    |> case do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime, :millisecond)
      _other -> nil
    end
  end

  defp media_playlist(source, playlist), do: media_playlist(source, playlist, 0)

  defp media_playlist(_source, _playlist, depth) when depth >= 3,
    do: {:error, :master_playlist_depth_exceeded}

  defp media_playlist(source, playlist, depth) do
    case master_variant_uri(playlist) do
      nil ->
        {:ok, source, playlist}

      variant_uri ->
        media_source = resolve_uri(source, variant_uri)

        case http_get(media_source) do
          {:ok, media_playlist} -> media_playlist(media_source, media_playlist, depth + 1)
          {:error, reason} -> {:error, {:variant_fetch_failed, media_source, reason}}
        end
    end
  end

  defp master_variant_uri(playlist) when is_binary(playlist) do
    playlist
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reduce_while(false, fn line, awaiting_variant? ->
      line = String.trim(line)

      cond do
        awaiting_variant? and line != "" and not String.starts_with?(line, "#") ->
          {:halt, line}

        awaiting_variant? ->
          {:cont, awaiting_variant?}

        String.starts_with?(line, "#EXT-X-STREAM-INF") ->
          {:cont, true}

        true ->
          {:cont, false}
      end
    end)
    |> case do
      uri when is_binary(uri) -> uri
      _other -> nil
    end
  end

  defp master_variant_uri(_playlist), do: nil

  defp playlist_body?(body) when is_binary(body), do: String.starts_with?(body, "#EXTM3U")
  defp playlist_body?(_body), do: false

  defp resolve_uri(base, uri) do
    base
    |> URI.merge(uri)
    |> URI.to_string()
  rescue
    _error -> uri
  end

  defp http_get(url) when is_binary(url) and url != "" do
    request = {String.to_charlist(url), []}
    http_opts = [timeout: @request_timeout_ms, autoredirect: true]
    opts = [body_format: :binary]

    case :httpc.request(:get, request, http_opts, opts) do
      {:ok, {{_version, status, _reason}, _headers, body}} when status in 200..299 ->
        {:ok, body}

      {:ok, {{_version, status, reason}, _headers, _body}} ->
        {:error, {:http_status, status, reason}}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp http_get(_url), do: {:error, :bad_url}

  defp normalize_source(nil), do: nil
  defp normalize_source("hls://" <> rest) when rest != "", do: "https://" <> rest
  defp normalize_source("HLS://" <> rest) when rest != "", do: "https://" <> rest

  defp normalize_source(source) when is_binary(source) do
    case String.trim(source) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_source(_source), do: nil

  defp remember_seen(%{seen: seen, seen_order: order} = state, uri) do
    seen = MapSet.put(seen, uri)
    order = :queue.in(uri, order)
    trim_seen(%{state | seen: seen, seen_order: order})
  end

  defp trim_seen(%{seen: seen, seen_order: order} = state) do
    if MapSet.size(seen) <= @seen_limit do
      state
    else
      case :queue.out(order) do
        {{:value, uri}, order} ->
          trim_seen(%{state | seen: MapSet.delete(seen, uri), seen_order: order})

        {:empty, _order} ->
          state
      end
    end
  end

  defp schedule_poll(state, delay \\ @poll_ms) do
    %{state | timer_ref: Process.send_after(self(), :poll, delay)}
  end

  defp update_stats(state, bytes, unix_ms) do
    update_in(state.stats, fn stats ->
      %{
        stats
        | packetsTotal: stats.packetsTotal + 1,
          bytesIn: stats.bytesIn + bytes,
          writePacketNs: stats.writePacketNs + 1,
          lastPacketUnixMs: unix_ms
      }
    end)
  end

  defp increment_fallback_attempts(state) do
    update_in(state.stats.sourceFallbackAttempts, &((&1 || 0) + 1))
  end

  defp set_fallback_active(state, active?) do
    put_in(state.stats.sourceFallbackActive, active?)
  end

  defp clear_error(state), do: %{state | last_error: nil}

  defp put_error(state, reason) do
    reason = LogRedactor.redact_text(to_string(reason))
    Logger.debug("hls passthrough producer #{state.camera.name}: #{reason}")
    %{state | last_error: reason}
  end

  defp empty_stats(fallback_source) do
    %{
      packetsTotal: 0,
      bytesIn: 0,
      writePacketNs: 0,
      lastPacketUnixMs: nil,
      sourceFallbackConfigured: is_binary(fallback_source) and fallback_source != "",
      sourceFallbackAttempts: 0,
      sourceFallbackActive: false
    }
  end
end
