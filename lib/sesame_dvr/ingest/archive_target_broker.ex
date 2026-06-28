defmodule SesameDvr.Ingest.ArchiveTargetBroker do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.DiskIoScheduler
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.Ingest.ArchiveCacheDropQueue
  alias SesameDvr.Ingest.FileContract
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Previews.Generator, as: PreviewGenerator
  alias SesameDvr.Previews.MemoryCache, as: PreviewMemoryCache
  alias SesameDvr.Retention.DeleteQueue
  alias SesameDvr.Storage.ArchiveStorage
  alias SesameDvr.Storage.ActualIndexState
  alias SesameDvr.Storage.HourIndex
  alias SesameDvr.Storage.HourIndexCache
  alias SesameDvr.Storage.PreviewActualIndex
  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.Timelapse.Generator, as: TimelapseGenerator
  alias SesameDvr.Timelapse.Metrics, as: TimelapseMetrics
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Storage.VolumeWriteState

  @default_config_cache_ttl_ms 1_000
  @default_shard_count 64
  @default_volume_snapshot_ttl_ms 5_000
  @default_volume_snapshot_max_stale_ms 30_000
  @volume_snapshot_opts [include_catalog_counts: false, active_writes: false]
  @default_cursor_persist_interval_ms 5_000
  @static_image_live_buffer_min_segments 30
  @target_request_drain_limit 256
  @shard_count_env :archive_target_broker_shards
  @hidx_actual_live_buffer_ttl_ms 10 * 60 * 1_000
  @cidx_actual_live_buffer_ttl_ms 10 * 60 * 1_000

  def start_link(opts \\ []) do
    name = Keyword.get(opts, :name, __MODULE__)
    GenServer.start_link(__MODULE__, opts, name: name)
  end

  def pid do
    Process.whereis(__MODULE__)
  end

  def pid(camera_name) when is_binary(camera_name) do
    camera_name
    |> shard_index(shard_count())
    |> shard_name()
    |> Process.whereis()
    |> case do
      pid when is_pid(pid) -> pid
      nil -> pid()
    end
  end

  def pid(_camera_name), do: pid()

  if Code.ensure_loaded?(Mix) and Mix.env() == :test do
    @doc false
    def mark_live_buffer_ring_pruned_for_test(entries) when is_list(entries) do
      mark_live_buffer_ring_pruned("__test__", entries, new_live_buffer_ring_prune_result())
    end
  end

  def stats(_timeout \\ 5_000) do
    shards =
      0..(shard_count() - 1)
      |> Enum.map(fn index ->
        pid = Process.whereis(shard_name(index))

        %{
          shardIndex: index,
          running: is_pid(pid) and Process.alive?(pid),
          mailboxPending: process_info_value(pid, :message_queue_len, 0),
          memory: process_info_value(pid, :memory, 0),
          currentFunction: process_info_value(pid, :current_function, nil)
        }
      end)

    %{
      running: Enum.any?(shards, & &1.running),
      shardCount: length(shards),
      mailboxPending: Enum.reduce(shards, 0, &(&1.mailboxPending + &2)),
      maxMailboxPending: shards |> Enum.map(& &1.mailboxPending) |> Enum.max(fn -> 0 end),
      memory: Enum.reduce(shards, 0, &(&1.memory + &2)),
      shards: shards
    }
  end

  def target_for(camera_name, unix_ms)
      when is_binary(camera_name) and is_integer(unix_ms) and unix_ms >= 0 do
    Store.get()
    |> build_target_context()
    |> archive_target(camera_name, unix_ms)
  end

  @impl true
  def init(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    shard_count = option_int(opts, :shard_count, shard_count(), 1)
    Process.flag(:trap_exit, shard_index == 0)

    {:ok,
     %{
       shard_index: shard_index,
       shard_count: shard_count,
       auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count),
       config_cache: nil,
       config_cache_ttl_ms:
         option_ms(opts, :config_cache_ttl_ms, @default_config_cache_ttl_ms, 0),
       volume_snapshot: nil,
       volume_snapshot_cached_at_ms: nil,
       volume_snapshot_cache_key: nil,
       volume_picker_cache: nil,
       volume_picker_cache_key: nil,
       volume_cursors: %{},
       volume_dirty_cursors: %{},
       volume_cursors_loaded?: false,
       volume_cursors_dirty?: false,
       volume_cursor_persist_timer_ref: nil
     }}
  end

  @impl true
  def handle_info({:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}, state)
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) do
    state =
      state
      |> resolve_archive_target_request(request_id, camera_name, unix_ms, nil)
      |> drain_archive_target_requests()

    {:noreply, state}
  end

  def handle_info(
        {:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms, output_mode},
        state
      )
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) and
             is_binary(output_mode) do
    state =
      state
      |> resolve_archive_target_request(request_id, camera_name, unix_ms, output_mode)
      |> drain_archive_target_requests()

    {:noreply, state}
  end

  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, duration},
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    {:noreply,
     process_committed_segment_event(
       camera_name,
       volume_id,
       segment_path,
       relative,
       hour_key,
       unix_ms,
       duration,
       %{},
       state
     )}
  end

  def handle_info(
        {:sesame_dvr_archive_segment_committed, camera_name, volume_id, segment_path, relative,
         hour_key, unix_ms, duration, metadata},
        state
      )
      when is_binary(camera_name) and is_binary(volume_id) and is_binary(segment_path) and
             is_binary(relative) and is_binary(hour_key) and is_integer(unix_ms) do
    {:noreply,
     process_committed_segment_event(
       camera_name,
       volume_id,
       segment_path,
       relative,
       hour_key,
       unix_ms,
       duration,
       metadata,
       state
     )}
  end

  def handle_info(:persist_volume_cursors, state) do
    state =
      state
      |> Map.put(:volume_cursor_persist_timer_ref, nil)
      |> flush_volume_cursor_persist()

    {:noreply, state}
  end

  def handle_info({:EXIT, pid, reason}, state) when is_pid(pid) do
    {:noreply, maybe_restart_auxiliary_shard(state, pid, reason)}
  end

  def handle_info(message, state) do
    Logger.debug("Archive target broker ignored unexpected message: #{inspect(message)}")
    {:noreply, state}
  end

  defp resolve_archive_target_request(state, request_id, camera_name, unix_ms, output_mode) do
    {context, state} = config_context(state)
    {result, state} = archive_target(context, camera_name, unix_ms, state, output_mode)
    _ = FFmpegIngest.resolve_archive_target(request_id, result)
    state
  end

  defp drain_archive_target_requests(state, remaining \\ @target_request_drain_limit)

  defp drain_archive_target_requests(state, remaining) when remaining <= 0, do: state

  defp drain_archive_target_requests(state, remaining) do
    receive do
      {:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms}
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) ->
        state
        |> resolve_archive_target_request(request_id, camera_name, unix_ms, nil)
        |> drain_archive_target_requests(remaining - 1)

      {:sesame_dvr_archive_target_request, request_id, camera_name, unix_ms, output_mode}
      when is_integer(request_id) and is_binary(camera_name) and is_integer(unix_ms) and
             is_binary(output_mode) ->
        state
        |> resolve_archive_target_request(request_id, camera_name, unix_ms, output_mode)
        |> drain_archive_target_requests(remaining - 1)
    after
      0 -> state
    end
  end

  defp archive_target(%{config: config} = context, camera_name, unix_ms, state, output_mode) do
    with {:ok, camera} <- fetch_camera(context, camera_name) do
      case archive_segment_target(config, camera, unix_ms, state) do
        {{:ok, target}, state} ->
          target = maybe_benchmark_archive_target(target, output_mode)
          target = maybe_put_preview_target(target, config, camera)

          {{:ok, archive_target_response(target)}, state}

        {{:error, _reason} = error, state} ->
          {error, state}

        {other, state} ->
          {{:error, {:unexpected_target_result, other}}, state}
      end
    else
      {:error, _reason} = error -> {error, state}
      :error -> {{:error, :camera_not_found}, state}
      other -> {{:error, {:unexpected_target_result, other}}, state}
    end
  rescue
    error ->
      {{:error, Exception.message(error)}, state}
  catch
    kind, reason ->
      {{:error, {kind, reason}}, state}
  end

  defp maybe_benchmark_archive_target(
         %{volume: %Volume{} = volume, camera: camera, hour_key: hour_key, tmp_path: tmp_path} =
           target,
         "archive_fmp4_temp_only"
       )
       when is_binary(camera) and is_binary(hour_key) and is_binary(tmp_path) do
    %{
      target
      | tmp_path:
          ArchiveStorage.ingest_archive_benchmark_tmp_path(
            volume,
            camera,
            hour_key,
            Path.basename(tmp_path)
          )
    }
  end

  defp maybe_benchmark_archive_target(target, _output_mode), do: target

  defp archive_target(%{config: config} = context, camera_name, unix_ms) do
    with {:ok, camera} <- fetch_camera(context, camera_name),
         {:ok, target} <- FileContract.archive_segment_target(config, camera, unix_ms) do
      {:ok,
       target
       |> maybe_put_preview_target(config, camera)
       |> archive_target_response()}
    else
      {:error, _reason} = error -> error
      :error -> {:error, :camera_not_found}
      other -> {:error, {:unexpected_target_result, other}}
    end
  rescue
    error ->
      {:error, Exception.message(error)}
  catch
    kind, reason ->
      {:error, {kind, reason}}
  end

  defp archive_target_response(target) when is_map(target) do
    Map.take(target, [:volume_id, :tmp_path, :segment_path, :relative, :hour_key, :preview_target])
  end

  defp maybe_put_preview_target(target, %Config{} = config, %Camera{} = camera)
       when is_map(target) do
    case PreviewGenerator.mp4_target_for_segment_target(config, camera, target) do
      %{} = preview_target -> Map.put(target, :preview_target, preview_target)
      _other -> target
    end
  end

  defp archive_segment_target(config, camera, unix_ms, state) do
    if runtime_volume_selection?(config) do
      case select_write_volume(config, camera.name, state) do
        {{:ok, %Volume{} = volume, _status}, state} ->
          {FileContract.archive_segment_target(config, camera, unix_ms, volume: volume), state}

        {{:error, _reason} = error, state} ->
          {error, state}
      end
    else
      {FileContract.archive_segment_target(config, camera, unix_ms), state}
    end
  end

  defp runtime_volume_selection?(%Config{} = config) do
    Config.storage(config).mode == "multi_volume"
  end

  defp fetch_camera(%{cameras_by_name: cameras_by_name}, camera_name) do
    case Map.fetch(cameras_by_name, camera_name) do
      {:ok, %Camera{} = camera} -> {:ok, camera}
      :error -> :error
    end
  end

  @doc false
  def register_committed_segment(
        context,
        camera_name,
        volume_id,
        segment_path,
        relative,
        hour_key,
        unix_ms,
        duration
      ) do
    register_committed_segment(
      context,
      camera_name,
      volume_id,
      segment_path,
      relative,
      hour_key,
      unix_ms,
      duration,
      %{}
    )
  end

  @doc false
  def register_committed_segment(
        context,
        camera_name,
        volume_id,
        segment_path,
        relative,
        hour_key,
        unix_ms,
        duration,
        metadata
      ) do
    case register_committed_segment(
           context,
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration,
           metadata,
           %{}
         ) do
      {:ok, _live_buffer_segments} -> :ok
      {:error, _reason} = error -> error
    end
  end

  defp process_committed_segment_event(
         camera_name,
         volume_id,
         segment_path,
         relative,
         hour_key,
         unix_ms,
         duration,
         metadata,
         state
       ) do
    state = drain_archive_target_requests(state)
    {context, state} = config_context(state)

    DiskFlowMetrics.record_archive_segment_commit(camera_name, segment_path, metadata, unix_ms)

    case register_committed_segment(
           context,
           camera_name,
           volume_id,
           segment_path,
           relative,
           hour_key,
           unix_ms,
           duration,
           metadata,
           %{}
         ) do
      {:ok, _live_buffer_segments} ->
        maybe_enqueue_cache_drop(segment_path, metadata)
        state

      {:error, reason} ->
        Logger.warning(
          "Archive target broker failed to register committed segment camera=#{camera_name} path=#{segment_path} reason=#{inspect(reason)}"
        )

        state
    end
  end

  @doc false
  def register_committed_segment(
        context,
        camera_name,
        volume_id,
        segment_path,
        relative,
        hour_key,
        unix_ms,
        duration,
        metadata,
        live_buffer_segments
      )
      when is_map(live_buffer_segments) do
    with {:ok, %Camera{} = camera} <- fetch_camera(context, camera_name),
         {:ok, %Volume{} = volume} <- fetch_volume(context, volume_id),
         layout <- segment_layout(metadata),
         target <- %{
           layout: layout,
           volume_id: volume_id,
           volume: volume,
           camera: camera_name,
           unix_ms: unix_ms,
           relative: relative,
           hour_key: hour_key,
           hour_path: Path.dirname(segment_path),
           segment_path: segment_path
         },
         segment_metadata <- segment_metadata(duration, metadata),
         {:ok, segment_metadata} <- ensure_live_buffer_payload_ref(segment_metadata, volume_id),
         segment_index_metadata <-
           segment_metadata
           |> Map.take([
             :base_decode_time,
             :duration,
             :duration_exact,
             :fragment_count,
             :init_byterange,
             :init_signature,
             :payload,
             :payload_bytes,
             :payload_ref,
             :segment_byterange
           ])
           |> Map.merge(%{
             relative: relative,
             volume_id: volume_id,
             layout: layout,
             writer_committed: true,
             unix: div(unix_ms, 1_000),
             unix_ms: unix_ms,
             hour_key: hour_key,
             full_path: segment_path
           }),
         {:ok, live_buffer_segments} <-
           register_committed_segment_for_camera(
             context,
             camera,
             volume,
             target,
             segment_metadata,
             segment_index_metadata,
             live_buffer_segments
           ) do
      {:ok, live_buffer_segments}
    else
      {:error, _reason} = error -> error
      :error -> {:error, :camera_or_volume_not_found}
      other -> {:error, {:unexpected_register_result, other}}
    end
  rescue
    error -> {:error, Exception.message(error)}
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  defp maybe_enqueue_cache_drop(segment_path, metadata) when is_binary(segment_path) do
    if cache_drop_required?(metadata) do
      ArchiveCacheDropQueue.enqueue(segment_path)
    else
      :ok
    end
  end

  defp maybe_enqueue_cache_drop(_segment_path, _metadata), do: :ok

  defp cache_drop_required?(metadata) when is_map(metadata) do
    not native_direct_archive_cache_advised?(metadata)
  end

  defp cache_drop_required?(_metadata), do: true

  defp native_direct_archive_cache_advised?(metadata) when is_map(metadata) do
    is_map(Map.get(metadata, :init_byterange)) and is_map(Map.get(metadata, :segment_byterange))
  end

  defp register_committed_segment_for_camera(
         %{config: config} = context,
         %Camera{} = camera,
         %Volume{} = volume,
         target,
         segment_metadata,
         segment_index_metadata,
         live_buffer_segments
       ) do
    if live_buffer_catalog_bypass?(camera) do
      with :ok <-
             register_live_buffer_segment_for_camera(camera, target, segment_metadata)
             |> actual_mark_result() do
        DiskIoScheduler.record(:archive_write, volume, archive_write_metrics(segment_metadata))

        maybe_notify_segment_index(
          context,
          camera.name,
          target.segment_path,
          segment_index_metadata
        )

        maybe_register_or_generate_preview(
          config,
          camera,
          segment_index_metadata,
          segment_metadata
        )

        maybe_generate_timelapse(config, camera, segment_index_metadata)

        limit = live_buffer_segment_limit(config, camera) || live_buffer_limit(config)

        {:ok,
         prune_live_buffer_ring(
           camera.name,
           target,
           segment_metadata,
           limit,
           live_buffer_segments
         )}
      end
    else
      with :ok <- register_archive_segment_for_camera(config, camera, target, segment_metadata) do
        DiskIoScheduler.record(:archive_write, volume, archive_write_metrics(segment_metadata))

        maybe_notify_segment_index(
          context,
          camera.name,
          target.segment_path,
          segment_index_metadata
        )

        maybe_register_or_generate_preview(
          config,
          camera,
          segment_index_metadata,
          segment_metadata
        )

        maybe_generate_timelapse(config, camera, segment_index_metadata)

        maybe_prune_live_buffer_archive(context, camera, target)
        {:ok, live_buffer_segments}
      end
    end
  end

  defp register_live_buffer_segment_for_camera(%Camera{} = camera, target, segment_metadata) do
    metadata =
      segment_metadata
      |> Map.put(:unix_ms, target.unix_ms)
      |> Map.put(:relative, target.relative)
      |> Map.put(:volume_id, target.volume_id)
      |> Map.put(:layout, target.layout)
      |> Map.put_new(:bytes, metadata_bytes(segment_metadata))

    ActualIndexState.live_buffer_segment_committed(
      target.volume,
      camera.name,
      target.hour_key,
      target.hour_path,
      target.segment_path,
      metadata,
      actual_index_live_buffer_opts()
    )
  end

  defp ensure_live_buffer_payload_ref(metadata, volume_id) do
    cond do
      volume_id != LiveBuffer.memory_volume_id() ->
        {:ok, metadata}

      is_binary(Map.get(metadata, :payload_ref)) ->
        {:ok, Map.delete(metadata, :payload)}

      is_binary(Map.get(metadata, :payload)) ->
        case FFmpegIngest.live_buffer_payload_put(Map.fetch!(metadata, :payload)) do
          {:ok, %{payload_ref: payload_ref, payload_bytes: payload_bytes}} ->
            {:ok,
             metadata
             |> Map.delete(:payload)
             |> Map.put(:payload_ref, payload_ref)
             |> Map.put(:payload_bytes, payload_bytes)}

          :unavailable ->
            {:ok, metadata}

          {:error, :unavailable} ->
            {:ok, metadata}

          other ->
            {:error, {:live_buffer_payload_put_failed, other}}
        end

      true ->
        {:ok, metadata}
    end
  end

  defp segment_metadata(duration, metadata) when is_number(duration) and duration > 0 do
    %{
      duration: duration,
      duration_exact: true,
      source_timing: %{source: "native_archive_fmp4_direct"},
      debug: %{writer: "archive_fmp4_direct"}
    }
    |> Map.merge(normalize_mp4_metadata(metadata))
    |> maybe_put_native_hour_index(metadata)
    |> maybe_put_preview_target_metadata(metadata)
    |> maybe_put_preview_generated_metadata(metadata)
  end

  defp segment_metadata(_duration, metadata) do
    %{
      duration_exact: false,
      source_timing: %{source: "native_archive_fmp4_direct"},
      debug: %{writer: "archive_fmp4_direct"}
    }
    |> Map.merge(normalize_mp4_metadata(metadata))
    |> maybe_put_native_hour_index(metadata)
    |> maybe_put_preview_target_metadata(metadata)
    |> maybe_put_preview_generated_metadata(metadata)
  end

  defp segment_layout(%{layout: :hls_passthrough}), do: :hls_passthrough
  defp segment_layout(%{"layout" => :hls_passthrough}), do: :hls_passthrough
  defp segment_layout(%{"layout" => "hls_passthrough"}), do: :hls_passthrough
  defp segment_layout(_metadata), do: :archive_fmp4

  defp normalize_mp4_metadata(metadata) when is_map(metadata) do
    %{}
    |> maybe_put_byterange_metadata(:init_byterange, Map.get(metadata, :init_byterange))
    |> maybe_put_byterange_metadata(:segment_byterange, Map.get(metadata, :segment_byterange))
    |> maybe_put_positive_integer_metadata(:bytes, Map.get(metadata, :bytes))
    |> maybe_put_binary_metadata(:init_signature, Map.get(metadata, :init_signature))
    |> maybe_put_binary_metadata(:payload, Map.get(metadata, :payload))
    |> maybe_put_binary_metadata(:payload_ref, Map.get(metadata, :payload_ref))
    |> maybe_put_positive_integer_metadata(:payload_bytes, Map.get(metadata, :payload_bytes))
    |> maybe_put_positive_integer_metadata(
      :base_decode_time,
      Map.get(metadata, :base_decode_time)
    )
    |> maybe_put_positive_integer_metadata(:fragment_count, Map.get(metadata, :fragment_count))
  end

  defp normalize_mp4_metadata(_metadata), do: %{}

  defp maybe_put_native_hour_index(segment_metadata, %{native_hour_index: %{} = hour_index}) do
    Map.put(segment_metadata, :native_hour_index, hour_index)
  end

  defp maybe_put_native_hour_index(segment_metadata, %{"native_hour_index" => %{} = hour_index}) do
    Map.put(segment_metadata, :native_hour_index, hour_index)
  end

  defp maybe_put_native_hour_index(segment_metadata, _metadata), do: segment_metadata

  defp maybe_put_preview_target_metadata(segment_metadata, %{preview_target: %{} = target}) do
    put_preview_target_metadata(segment_metadata, target)
  end

  defp maybe_put_preview_target_metadata(segment_metadata, %{"previewTarget" => %{} = target}) do
    put_preview_target_metadata(segment_metadata, target)
  end

  defp maybe_put_preview_target_metadata(segment_metadata, %{"preview_target" => %{} = target}) do
    put_preview_target_metadata(segment_metadata, target)
  end

  defp maybe_put_preview_target_metadata(segment_metadata, _metadata), do: segment_metadata

  defp maybe_put_preview_generated_metadata(segment_metadata, %{
         preview_generated: %{} = generated
       }) do
    put_preview_generated_metadata(segment_metadata, generated)
  end

  defp maybe_put_preview_generated_metadata(
         segment_metadata,
         %{"previewGenerated" => %{} = generated}
       ) do
    put_preview_generated_metadata(segment_metadata, generated)
  end

  defp maybe_put_preview_generated_metadata(
         segment_metadata,
         %{"preview_generated" => %{} = generated}
       ) do
    put_preview_generated_metadata(segment_metadata, generated)
  end

  defp maybe_put_preview_generated_metadata(segment_metadata, _metadata), do: segment_metadata

  defp put_preview_generated_metadata(segment_metadata, generated) do
    preview_generated = %{
      target: preview_target_value(generated, :target),
      mode: preview_target_value(generated, :mode),
      format: preview_target_value(generated, :format),
      payload: preview_target_value(generated, :payload),
      volume_id: preview_target_value(generated, :volume_id),
      volume_root: preview_target_value(generated, :volume_root),
      writer_id: preview_target_value(generated, :writer_id),
      camera: preview_target_value(generated, :camera),
      hour_key: preview_target_value(generated, :hour_key),
      preview_path: preview_target_value(generated, :preview_path),
      unix_ms: preview_target_value(generated, :unix_ms),
      source_segment_path: preview_target_value(generated, :source_segment_path),
      settings_hash: preview_target_value(generated, :settings_hash),
      size: preview_target_value(generated, :size),
      mtime: preview_target_value(generated, :mtime)
    }

    Map.put(segment_metadata, :preview_generated, preview_generated)
  end

  defp put_preview_target_metadata(segment_metadata, target) do
    preview_target = %{
      mode: preview_target_value(target, :mode),
      format: preview_target_value(target, :format),
      path: preview_target_value(target, :path),
      tmp_path: preview_target_value(target, :tmp_path),
      duration: preview_target_value(target, :duration),
      settings_hash: preview_target_value(target, :settings_hash),
      min_interval_ms: preview_target_value(target, :min_interval_ms)
    }

    Map.put(segment_metadata, :preview_target, preview_target)
  end

  defp preview_target_value(target, key) when is_map(target) do
    camel_key =
      key
      |> Atom.to_string()
      |> Macro.camelize()
      |> then(fn <<first::binary-size(1), rest::binary>> -> String.downcase(first) <> rest end)

    Map.get(target, key) ||
      Map.get(target, Atom.to_string(key)) ||
      Map.get(target, camel_key)
  end

  defp maybe_put_byterange_metadata(metadata, key, %{offset: offset, length: length})
       when is_integer(offset) and offset >= 0 and is_integer(length) and length > 0 do
    Map.put(metadata, key, %{offset: offset, length: length})
  end

  defp maybe_put_byterange_metadata(metadata, _key, _value), do: metadata

  defp maybe_put_binary_metadata(metadata, key, value)
       when is_binary(value) and byte_size(value) > 0 do
    Map.put(metadata, key, value)
  end

  defp maybe_put_binary_metadata(metadata, _key, _value), do: metadata

  defp maybe_put_positive_integer_metadata(metadata, key, value)
       when is_integer(value) and value >= 0 do
    Map.put(metadata, key, value)
  end

  defp maybe_put_positive_integer_metadata(metadata, _key, _value), do: metadata

  defp archive_write_metrics(metadata) when is_map(metadata) do
    %{
      bytes: metadata_bytes(metadata),
      files: 1,
      ops: 1
    }
  end

  defp archive_write_metrics(_metadata), do: %{files: 1, ops: 1}

  defp metadata_bytes(%{bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp metadata_bytes(%{payload_bytes: bytes}) when is_integer(bytes) and bytes > 0, do: bytes
  defp metadata_bytes(metadata), do: byterange_length(Map.get(metadata, :segment_byterange))

  defp byterange_length(%{length: length}) when is_integer(length) and length > 0, do: length
  defp byterange_length(_byterange), do: 0

  defp maybe_generate_timelapse(config, camera, segment_index_metadata) do
    if TimelapseGenerator.enabled?(camera) do
      case Task.Supervisor.start_child(SesameDvr.PreviewTaskSupervisor, fn ->
             Process.flag(:priority, :low)
             _ = TimelapseGenerator.generate(config, camera, segment_index_metadata)
             :ok
           end) do
        {:ok, _pid} ->
          TimelapseMetrics.record_generate_task_queued()
          :ok

        {:error, reason} ->
          TimelapseMetrics.record_generate_task_start_error()
          Logger.debug("failed to start timelapse task for #{camera.name}: #{inspect(reason)}")
          :ok
      end
    else
      :ok
    end
  catch
    :exit, reason ->
      Logger.debug("failed to schedule timelapse task for #{camera.name}: #{inspect(reason)}")
      :ok
  end

  defp maybe_register_or_generate_preview(config, camera, entry, segment_metadata) do
    case maybe_register_native_generated_preview(config, camera, entry, segment_metadata) do
      :registered ->
        :ok

      _other ->
        if native_preview_handled_by_ingest?(config, camera, segment_metadata) do
          :ok
        else
          maybe_generate_preview(camera, entry)
        end
    end
  end

  defp native_preview_handled_by_ingest?(
         %Config{preview_enabled: preview_enabled, preview_mp4_cache_enabled: true},
         %Camera{} = camera,
         segment_metadata
       )
       when preview_enabled != false do
    not Camera.static_image?(camera) and native_direct_segment?(segment_metadata)
  end

  defp native_preview_handled_by_ingest?(_config, _camera, _segment_metadata), do: false

  defp native_direct_segment?(%{source_timing: %{source: "native_archive_fmp4_direct"}}), do: true

  defp native_direct_segment?(%{source_timing: %{"source" => "native_archive_fmp4_direct"}}),
    do: true

  defp native_direct_segment?(_segment_metadata), do: false

  defp maybe_register_native_generated_preview(
         %Config{} = config,
         %Camera{} = camera,
         entry,
         %{preview_generated: %{} = generated} = segment_metadata
       ) do
    target = preview_target_value(generated, :target) || %{}

    mode =
      normalize_preview_mode(
        preview_target_value(generated, :mode) || preview_target_value(target, :mode)
      )

    format =
      normalize_preview_format(
        preview_target_value(generated, :format) || preview_target_value(target, :format)
      )

    cond do
      mode == :memory_live_buffer and format in [:mp4, :jpg] and
          is_binary(preview_target_value(generated, :payload)) ->
        PreviewMemoryCache.put_latest(
          camera.name,
          format,
          preview_target_value(generated, :payload),
          memory_preview_attrs(entry, segment_metadata)
        )

        :registered

      mode == :disk_live_buffer and format in [:mp4, :jpg] ->
        case register_native_live_buffer_preview(config, camera, entry, generated, target, format) do
          :ok -> :registered
          _other -> :fallback
        end

      format in [:mp4, :jpg] ->
        case register_native_archive_preview(camera, generated, target, format) do
          :ok -> :registered
          _other -> :fallback
        end

      true ->
        :fallback
    end
  rescue
    error ->
      Logger.debug(
        "native preview registration failed for #{camera.name}: #{Exception.message(error)}"
      )

      :fallback
  catch
    kind, reason ->
      Logger.debug(
        "native preview registration failed for #{camera.name}: #{inspect({kind, reason})}"
      )

      :fallback
  end

  defp maybe_register_native_generated_preview(_config, _camera, _entry, _segment_metadata),
    do: :fallback

  defp register_native_live_buffer_preview(config, camera, entry, generated, target, format) do
    preview_path = preview_path_from_generated(generated, target)

    if is_binary(preview_path) and preview_path != "" do
      PreviewActualIndex.replace_latest_preview(config, camera.name, entry, format, preview_path,
        assume_index_dir_exists: true,
        settings_hash:
          preview_target_value(generated, :settings_hash) ||
            preview_target_value(target, :settings_hash) || ""
      )
    else
      :fallback
    end
  end

  defp register_native_archive_preview(camera, generated, target, format) do
    preview_path = preview_path_from_generated(generated, target)
    unix_ms = preview_target_value(generated, :unix_ms)
    hour_key = preview_target_value(generated, :hour_key)
    volume_id = preview_target_value(generated, :volume_id)
    volume_root = preview_target_value(generated, :volume_root)

    if is_binary(preview_path) and preview_path != "" and is_integer(unix_ms) and
         is_binary(hour_key) and is_binary(volume_id) and is_binary(volume_root) do
      PreviewActualIndex.preview_generated(
        volume_id,
        volume_root,
        preview_target_value(generated, :writer_id) || "",
        preview_target_value(generated, :camera) || camera.name,
        hour_key,
        preview_path,
        unix_ms,
        format,
        preview_target_value(generated, :source_segment_path) || "",
        preview_target_value(generated, :settings_hash) ||
          preview_target_value(target, :settings_hash) || ""
      )
    else
      :fallback
    end
  end

  defp preview_path_from_generated(generated, target) do
    preview_target_value(generated, :preview_path) ||
      preview_target_value(generated, :path) ||
      preview_target_value(target, :path)
  end

  defp memory_preview_attrs(entry, segment_metadata) do
    %{
      source_path: Map.get(entry, :full_path),
      relative: Map.get(entry, :relative),
      payload_ref: Map.get(segment_metadata, :payload_ref),
      unix: Map.get(entry, :unix),
      unix_ms: Map.get(entry, :unix_ms),
      hour_key: Map.get(entry, :hour_key)
    }
  end

  defp normalize_preview_mode(value) when is_atom(value), do: value

  defp normalize_preview_mode(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.replace("-", "_")
    |> case do
      "archive" -> :archive
      "disk_live_buffer" -> :disk_live_buffer
      "memory_live_buffer" -> :memory_live_buffer
      _other -> nil
    end
  end

  defp normalize_preview_mode(_value), do: nil

  defp normalize_preview_format(value) when value in [:mp4, :jpg], do: value

  defp normalize_preview_format(value) when is_binary(value) do
    case String.downcase(String.trim(value)) do
      "mp4" -> :mp4
      "jpg" -> :jpg
      "jpeg" -> :jpg
      _other -> nil
    end
  end

  defp normalize_preview_format(_value), do: nil

  defp maybe_generate_preview(%Camera{} = camera, segment_index_metadata) do
    PreviewGenerator.generate_for_committed_segment(camera.name, segment_index_metadata)
  catch
    :exit, reason ->
      Logger.debug("failed to schedule preview task for #{camera.name}: #{inspect(reason)}")
      :ok

    kind, reason ->
      Logger.debug(
        "failed to schedule preview task for #{camera.name}: #{inspect({kind, reason})}"
      )

      :ok
  end

  defp register_archive_segment_for_camera(config, _camera, target, segment_metadata) do
    case native_hour_index_from_segment_metadata(segment_metadata, target) do
      {:ok, hour_index} ->
        register_native_hour_index_segment(config, target, segment_metadata, hour_index)

      :error ->
        mark_actual_segment_committed(target, segment_metadata)
    end
  end

  defp register_native_hour_index_segment(config, target, segment_metadata, hour_index) do
    mark_actual_native_segment_committed(target, segment_metadata, hour_index)

    index_opts =
      [segment_duration: config.segment_duration, segment_metadata: segment_metadata]
      |> Keyword.put_new(:assume_index_dir_exists, true)
      |> Keyword.put_new(:cache_loaded_index, true)
      |> Keyword.put_new(:compression_level, 0)
      |> Keyword.put_new(:clear_reader_cache, false)
      |> Keyword.put_new(:fast_summary_append, true)
      |> Keyword.put_new(:fingerprint_dir_stat, false)
      |> Keyword.put_new(:fingerprint_samples, false)
      |> Keyword.put_new(:hour_index_writer_id, HourIndex.writer_id_for_volume(target.volume))
      |> Keyword.put_new(:io_lane, :archive_index_hour)
      |> Keyword.put_new(:io_volume, target.volume)
      |> Keyword.put_new(:load_writer_only, true)
      |> Keyword.put_new(:validate_loaded_placements, false)
      |> Keyword.put_new(:validate_loaded_segments, false)
      |> Keyword.put_new(:camera, target.camera)
      |> Keyword.put_new(:hour_key, target.hour_key)
      |> Keyword.put_new(:volume_root, target.volume.root)
      |> maybe_put_native_cidx_already_enqueued(hour_index)

    HourIndex.invalidate_writer_cache(target.hour_path, index_opts)
    HourIndexCache.put_latest(target.volume_id, target.hour_path, hour_index, index_opts)
    :ok
  end

  defp mark_actual_segment_committed(target, segment_metadata) do
    metadata =
      segment_metadata
      |> Map.put(:unix_ms, target.unix_ms)
      |> Map.put(:relative, target.relative)
      |> Map.put(:volume_id, target.volume_id)
      |> Map.put(:layout, target.layout)
      |> Map.put_new(:bytes, metadata_bytes(segment_metadata))

    ActualIndexState.segment_committed(
      target.volume,
      target.camera,
      target.hour_key,
      target.hour_path,
      target.segment_path,
      metadata,
      loaded_from: :ingest
    )
    |> actual_mark_result()
  end

  defp mark_actual_native_segment_committed(target, segment_metadata, hour_index) do
    metadata =
      segment_metadata
      |> Map.put(:unix_ms, target.unix_ms)
      |> Map.put(:relative, target.relative)
      |> Map.put(:volume_id, target.volume_id)
      |> Map.put(:layout, target.layout)
      |> Map.put_new(:bytes, metadata_bytes(segment_metadata))

    ActualIndexState.segment_committed(
      target.volume,
      target.camera,
      target.hour_key,
      target.hour_path,
      target.segment_path,
      metadata,
      loaded_from: :ingest
    )
    |> actual_mark_result()

    ack_native_hidx_materialized(target, hour_index)
  end

  defp actual_mark_result(result) when result in [:ok, :unavailable], do: :ok
  defp actual_mark_result({:error, _reason} = error), do: error
  defp actual_mark_result(_other), do: :ok

  defp ack_native_hidx_materialized(
         %{volume: %Volume{} = volume, camera: camera, hour_key: hour_key},
         %{generation: generation} = hour_index
       )
       when is_binary(camera) and is_binary(hour_key) and is_integer(generation) and
              generation > 0 do
    ActualIndexState.hidx_ack_materialized(
      volume.id,
      camera,
      hour_key,
      generation,
      Map.get(hour_index, :native_hidx_header)
    )

    :ok
  end

  defp ack_native_hidx_materialized(_target, _hour_index), do: :ok

  defp native_hour_index_from_segment_metadata(%{native_hour_index: %{} = hour_index}, target),
    do: normalize_native_hour_index(hour_index, target)

  defp native_hour_index_from_segment_metadata(
         %{"native_hour_index" => %{} = hour_index},
         target
       ),
       do: normalize_native_hour_index(hour_index, target)

  defp native_hour_index_from_segment_metadata(_metadata, _target), do: :error

  defp normalize_native_hour_index(index, target) when is_map(index) do
    hour_index = %{
      version: map_get(index, :version, 1),
      camera: map_get(index, :camera),
      hour_key: map_get(index, :hour_key),
      layout: normalize_native_layout(map_get(index, :layout)),
      generation: map_get(index, :generation),
      created_at_unix: map_get(index, :created_at_unix),
      updated_at_unix: map_get(index, :updated_at_unix),
      native_cidx_enqueued?: map_get(index, :native_cidx_enqueued) == true,
      native_hidx_header: map_get(index, :native_hidx_header),
      folder_fingerprint: normalize_native_fingerprint(map_get(index, :folder_fingerprint, %{})),
      summary: normalize_native_summary(map_get(index, :summary, %{}))
    }

    if valid_native_hour_index?(hour_index, target), do: {:ok, hour_index}, else: :error
  end

  defp valid_native_hour_index?(hour_index, target) do
    hour_index.camera == target.camera and
      hour_index.hour_key == target.hour_key and
      is_integer(hour_index.generation) and
      hour_index.generation > 0 and
      is_map(hour_index.summary)
  end

  defp maybe_put_native_cidx_already_enqueued(opts, %{native_cidx_enqueued?: true}),
    do: Keyword.put(opts, :native_cidx_already_enqueued, true)

  defp maybe_put_native_cidx_already_enqueued(opts, _hour_index), do: opts

  defp normalize_native_summary(summary) when is_map(summary) do
    %{
      count: map_get(summary, :count, 0),
      from_unix_ms: map_get(summary, :from_unix_ms),
      to_unix_ms: map_get(summary, :to_unix_ms),
      ranges: normalize_native_ranges(map_get(summary, :ranges, [])),
      bytes: map_get(summary, :bytes, 0)
    }
  end

  defp normalize_native_summary(_summary),
    do: %{count: 0, from_unix_ms: nil, to_unix_ms: nil, ranges: [], bytes: 0}

  defp normalize_native_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      %{from: from, duration: duration}
      when is_integer(from) and is_number(duration) and duration > 0 ->
        [%{from: from, duration: duration}]

      %{"from" => from, "duration" => duration}
      when is_integer(from) and is_number(duration) and duration > 0 ->
        [%{from: from, duration: duration}]

      _other ->
        []
    end)
  end

  defp normalize_native_ranges(_ranges), do: []

  defp normalize_native_fingerprint(fingerprint) when is_map(fingerprint) do
    %{
      mtime: map_get(fingerprint, :mtime),
      size: map_get(fingerprint, :size),
      file_count: map_get(fingerprint, :file_count, 0),
      samples: map_get(fingerprint, :samples, [])
    }
  end

  defp normalize_native_fingerprint(_fingerprint),
    do: %{mtime: nil, size: nil, file_count: 0, samples: []}

  defp normalize_native_layout(:archive_fmp4), do: :archive_fmp4
  defp normalize_native_layout("archive_fmp4"), do: :archive_fmp4
  defp normalize_native_layout(_layout), do: nil

  defp map_get(map, key, default \\ nil) when is_map(map) and is_atom(key) do
    Map.get(map, key, Map.get(map, Atom.to_string(key), default))
  end

  defp live_buffer_catalog_bypass?(%Camera{archive_enabled: false} = camera) do
    not Camera.static_image?(camera)
  end

  defp live_buffer_catalog_bypass?(_camera), do: false

  defp live_buffer_segment_limit(%Config{} = config, %Camera{archive_enabled: true} = camera) do
    if Camera.static_image?(camera), do: static_image_live_buffer_limit(config), else: nil
  end

  defp live_buffer_segment_limit(%Config{} = config, %Camera{} = camera) do
    if Camera.static_image?(camera) do
      static_image_live_buffer_limit(config)
    else
      live_buffer_limit(config)
    end
  end

  defp live_buffer_limit(%Config{} = config), do: normalize_live_buffer_limit(config.live_window)

  defp normalize_live_buffer_limit(limit) when is_integer(limit) and limit > 0, do: limit
  defp normalize_live_buffer_limit(_limit), do: 6

  defp static_image_live_buffer_limit(%Config{} = config) do
    max(live_buffer_limit(config), @static_image_live_buffer_min_segments)
  end

  defp prune_live_buffer_ring(camera_name, target, segment_metadata, limit, live_buffer_segments) do
    limit = normalize_live_buffer_limit(limit)
    entry = live_buffer_ring_entry(target, segment_metadata)

    # Non-archive live-buffer commits arrive in recording order for a single
    # camera. Keep the ring as an append-only bounded list: full compact/sort
    # here turns every segment commit into avoidable BEAM work.
    previous_entries =
      case Map.get(live_buffer_segments, camera_name, []) do
        entries when is_list(entries) -> entries
        _other -> []
      end

    entries = previous_entries ++ [entry]

    stale_count = max(length(entries) - limit, 0)
    {stale_entries, kept_entries} = Enum.split(entries, stale_count)

    enqueue_live_buffer_ring_deletes(camera_name, stale_entries)

    if kept_entries == [] do
      Map.delete(live_buffer_segments, camera_name)
    else
      Map.put(live_buffer_segments, camera_name, kept_entries)
    end
  end

  defp live_buffer_ring_entry(target, segment_metadata) do
    %{
      segment_path: target.segment_path,
      filename: Path.basename(target.segment_path),
      hour_path: target.hour_path,
      hour_key: target.hour_key,
      unix_ms: target.unix_ms,
      volume_id: target.volume_id,
      volume_root: target.volume.root,
      memory_avio: live_buffer_memory_avio_entry?(target, segment_metadata),
      payload_ref: Map.get(segment_metadata, :payload_ref),
      bytes: metadata_bytes(segment_metadata)
    }
  end

  defp live_buffer_memory_avio_entry?(%{volume_id: volume_id}, segment_metadata) do
    volume_id == LiveBuffer.memory_volume_id() and
      (is_binary(Map.get(segment_metadata, :payload)) or
         is_binary(Map.get(segment_metadata, :payload_ref)))
  end

  defp enqueue_live_buffer_ring_deletes(_camera_name, []), do: new_live_buffer_ring_prune_result()

  defp enqueue_live_buffer_ring_deletes(camera_name, entries) do
    {memory_entries, file_entries} =
      Enum.split_with(entries, &Map.get(&1, :memory_avio, false))

    result =
      mark_live_buffer_ring_pruned(
        camera_name,
        memory_entries,
        new_live_buffer_ring_prune_result()
      )

    enqueue_live_buffer_file_deletes(camera_name, file_entries, result)
  end

  defp enqueue_live_buffer_file_deletes(_camera_name, [], result), do: result

  defp enqueue_live_buffer_file_deletes(camera_name, entries, result) do
    tasks = Enum.map(entries, &live_buffer_delete_queue_task/1)

    case DeleteQueue.enqueue_many_async(tasks, bypass_queue_limits?: true) do
      :ok ->
        mark_live_buffer_ring_pruned(camera_name, entries, result)

      {:error, reason} ->
        Logger.warning(
          "Archive target broker failed to enqueue live-buffer deletes count=#{length(tasks)} reason=#{inspect(reason)}"
        )

        result
    end
  end

  defp mark_live_buffer_ring_pruned(camera_name, entries, result) do
    Enum.reduce(entries, result, fn entry, result ->
      mark_live_buffer_ring_entry_deleted(camera_name, entry)
      release_live_buffer_payload_ref(entry)
      Map.update!(result, :deleted_segment_paths, &MapSet.put(&1, entry.segment_path))
    end)
  end

  defp mark_live_buffer_ring_entry_deleted(camera_name, entry) do
    delete_task_id = live_buffer_ring_delete_task_id(entry)

    mark_live_buffer_segment_delete_queued(
      Map.get(entry, :volume_id),
      camera_name,
      Map.get(entry, :hour_key),
      Map.get(entry, :filename),
      delete_task_id
    )

    mark_live_buffer_segment_delete_done(delete_task_id)
  end

  defp live_buffer_ring_delete_task_id(%{segment_path: path}) when is_binary(path), do: path

  defp live_buffer_ring_delete_task_id(entry), do: "live-buffer-prune:" <> inspect(entry)

  defp release_live_buffer_payload_ref(%{payload_ref: payload_ref}) when is_binary(payload_ref) do
    FFmpegIngest.live_buffer_payload_release(payload_ref)
  end

  defp release_live_buffer_payload_ref(_entry), do: :ok

  defp live_buffer_delete_queue_task(entry) do
    %{
      type: :file,
      path: entry.segment_path,
      bytes: Map.get(entry, :bytes, :unknown),
      source: :live_buffer,
      metric: :live_buffer
    }
    |> maybe_put_live_buffer_io_volume_key(entry)
  end

  defp maybe_put_live_buffer_io_volume_key(task, entry) do
    case live_buffer_ring_io_volume_key(entry) do
      nil -> task
      volume_key -> Map.put(task, :io_volume_key, volume_key)
    end
  end

  defp new_live_buffer_ring_prune_result do
    %{
      deleted_hour_keys: MapSet.new(),
      deleted_segment_paths: MapSet.new(),
      hour_updates: [],
      io_volume_key: nil
    }
  end

  defp live_buffer_ring_io_volume_key(%{volume_id: id}) when is_binary(id) and id != "" do
    {:volume, id}
  end

  defp live_buffer_ring_io_volume_key(_entry), do: nil

  defp maybe_prune_live_buffer_archive(%{config: config} = context, %Camera{} = camera, target) do
    case live_buffer_segment_limit(config, camera) do
      limit when is_integer(limit) and limit > 0 ->
        prune_live_buffer_archive(context, camera.name, target, limit)

      _other ->
        :ok
    end

    :ok
  end

  defp prune_live_buffer_archive(
         %{volumes_by_id: volumes_by_id},
         camera_name,
         keep_target,
         limit
       ) do
    volumes_by_id
    |> Map.values()
    |> Enum.each(fn volume ->
      prune_live_buffer_volume(volume, camera_name, keep_target, limit)
    end)

    :ok
  end

  defp actual_index_live_buffer_opts do
    [
      hidx_actual_ttl_ms: @hidx_actual_live_buffer_ttl_ms,
      cidx_actual_ttl_ms: @cidx_actual_live_buffer_ttl_ms
    ]
  end

  defp prune_live_buffer_volume(%Volume{} = volume, camera_name, keep_target, limit) do
    case ActualIndexState.cidx_camera_snapshot(
           volume,
           camera_name,
           actual_index_live_buffer_opts()
         ) do
      {:ok, %{hours: snapshot_hours}} when is_map(snapshot_hours) ->
        camera_hours = live_buffer_camera_hours(volume, snapshot_hours)
        result = prune_live_buffer_hours(volume, camera_name, camera_hours, keep_target, limit)

        finish_live_buffer_prune(volume, camera_name, result)

      _missing when volume.id == keep_target.volume_id ->
        result = prune_live_buffer_current_target_hour(volume, camera_name, keep_target, limit)
        finish_live_buffer_prune(volume, camera_name, result)

      _other ->
        :ok
    end
  end

  defp prune_live_buffer_current_target_hour(
         %Volume{} = volume,
         camera_name,
         keep_target,
         limit
       ) do
    placement = %{hour_path: Path.relative_to(keep_target.hour_path, volume.root)}

    prune_live_buffer_current_hour(
      volume,
      camera_name,
      keep_target.hour_key,
      [placement],
      keep_target,
      limit,
      new_prune_result(volume)
    )
  end

  defp finish_live_buffer_prune(_volume, _camera_name, _result), do: :ok

  defp live_buffer_camera_hours(%Volume{} = volume, snapshot_hours) when is_map(snapshot_hours) do
    Enum.reduce(snapshot_hours, %{}, fn {hour_key, entry}, acc ->
      case live_buffer_snapshot_hour_path(volume, Map.get(entry, :hour_path)) do
        hour_path when is_binary(hour_path) and hour_path not in ["", "."] ->
          placement = %{
            hour_path: hour_path,
            hour_index: Map.get(entry, :hour_index)
          }

          Map.put(acc, hour_key, [placement])

        _invalid ->
          acc
      end
    end)
  end

  defp live_buffer_camera_hours(_volume, _snapshot_hours), do: %{}

  defp live_buffer_snapshot_hour_path(%Volume{root: root}, hour_path) when is_binary(hour_path) do
    if Path.type(hour_path) == :absolute do
      Path.relative_to(hour_path, root)
    else
      hour_path
    end
  end

  defp live_buffer_snapshot_hour_path(_volume, _hour_path), do: ""

  defp prune_live_buffer_hours(volume, camera_name, camera_hours, keep_target, limit)
       when is_map(camera_hours) do
    Enum.reduce(camera_hours, new_prune_result(volume), fn {hour_key, placements}, result ->
      placements = List.wrap(placements)

      if volume.id == keep_target.volume_id and hour_key == keep_target.hour_key do
        prune_live_buffer_current_hour(
          volume,
          camera_name,
          hour_key,
          placements,
          keep_target,
          limit,
          result
        )
      else
        delete_live_buffer_hour(volume, camera_name, hour_key, placements, keep_target, result)
      end
    end)
  end

  defp new_prune_result(%Volume{id: id}) when is_binary(id) and id != "" do
    %{
      deleted_hour_keys: MapSet.new(),
      deleted_segment_paths: MapSet.new(),
      io_volume_key: {:volume, id}
    }
  end

  defp new_prune_result(_volume) do
    %{
      deleted_hour_keys: MapSet.new(),
      deleted_segment_paths: MapSet.new(),
      io_volume_key: nil
    }
  end

  defp prune_live_buffer_current_hour(
         volume,
         camera_name,
         hour_key,
         placements,
         keep_target,
         limit,
         result
       ) do
    Enum.reduce(placements, result, fn placement, result ->
      hour_path = placement_hour_path(volume, placement)

      if same_path?(hour_path, keep_target.hour_path) do
        keep_filename = Path.basename(keep_target.segment_path)

        case ActualIndexState.hidx_hour_snapshot(
               volume,
               camera_name,
               hour_key,
               hour_path,
               actual_index_live_buffer_opts()
             ) do
          {:ok, %{hour_index: %{segments: segments}}} when is_list(segments) ->
            keep_filenames = live_buffer_keep_filenames(segments, keep_filename, limit)

            deleted_filenames =
              segments
              |> Enum.map(&Map.get(&1, :filename))
              |> Enum.filter(&(is_binary(&1) and not MapSet.member?(keep_filenames, &1)))

            if deleted_filenames == [] do
              result
            else
              delete_live_buffer_segments(
                volume,
                camera_name,
                hour_key,
                hour_path,
                deleted_filenames,
                result
              )
            end

          _other ->
            result
        end
      else
        delete_live_buffer_hour(volume, camera_name, hour_key, [placement], keep_target, result)
      end
    end)
  end

  defp live_buffer_keep_filenames(segments, keep_filename, limit) do
    segments
    |> Enum.filter(fn segment ->
      filename = Map.get(segment, :filename)
      is_binary(filename) and String.ends_with?(filename, ".fmp4")
    end)
    |> Enum.sort_by(fn segment -> {Map.get(segment, :unix, 0), Map.get(segment, :filename)} end)
    |> Enum.take(-limit)
    |> Enum.map(&Map.get(&1, :filename))
    |> MapSet.new()
    |> MapSet.put(keep_filename)
  end

  defp delete_live_buffer_hour(volume, camera_name, hour_key, placements, keep_target, result) do
    Enum.reduce(placements, result, fn placement, result ->
      hour_path = placement_hour_path(volume, placement)

      cond do
        same_path?(hour_path, keep_target.hour_path) ->
          result

        not safe_under_root?(hour_path, volume.root) ->
          result

        true ->
          bytes = path_bytes(hour_path)

          deleted_segment_paths =
            maybe_deleted_hour_segment_paths(hour_path, hour_key, keep_target)

          case RawFileIO.rm_rf(
                 hour_path,
                 live_buffer_delete_io_opts(:delete_dir, hour_path, result)
               ) do
            :ok ->
              record_deleted_bytes(bytes)
              mark_live_buffer_hour_deleted(volume, camera_name, hour_key)
              prune_empty_parent_dirs(hour_path, Path.join([volume.root, "segments"]), result)

              result
              |> maybe_put_deleted_hour_key(hour_key, keep_target)
              |> Map.update!(:deleted_segment_paths, &MapSet.union(&1, deleted_segment_paths))

            _other ->
              result
          end
      end
    end)
  end

  defp maybe_deleted_hour_segment_paths(hour_path, hour_key, keep_target) do
    if hour_key == keep_target.hour_key do
      hour_path
      |> safe_ls()
      |> Enum.filter(&String.ends_with?(&1, ".fmp4"))
      |> Enum.map(&Path.join(hour_path, &1))
      |> MapSet.new()
    else
      MapSet.new()
    end
  end

  defp maybe_put_deleted_hour_key(result, hour_key, keep_target) do
    if hour_key == keep_target.hour_key do
      result
    else
      Map.update!(result, :deleted_hour_keys, &MapSet.put(&1, hour_key))
    end
  end

  defp delete_live_buffer_segments(volume, camera_name, hour_key, hour_path, filenames, result) do
    Enum.reduce(filenames, result, fn filename, result ->
      segment_path = Path.join(hour_path, filename)
      result = delete_live_buffer_file(volume, camera_name, hour_key, segment_path, result)
      delete_live_buffer_adjacent_previews(hour_path, filename, result)
      result
    end)
  end

  defp delete_live_buffer_file(volume, camera_name, hour_key, path, result) do
    bytes = regular_file_bytes(path)
    delete_task_id = path
    segment_id = Path.basename(path)

    mark_live_buffer_segment_delete_queued(
      volume,
      camera_name,
      hour_key,
      segment_id,
      delete_task_id
    )

    case RawFileIO.rm(path, live_buffer_delete_io_opts(:delete_file, path, result)) do
      :ok ->
        mark_live_buffer_segment_delete_done(delete_task_id)
        record_deleted_bytes(bytes)
        Map.update!(result, :deleted_segment_paths, &MapSet.put(&1, path))

      {:error, :enoent} ->
        mark_live_buffer_segment_delete_done(delete_task_id)
        result

      {:error, _reason} ->
        mark_live_buffer_segment_delete_failed(delete_task_id)
        result
    end
  end

  defp mark_live_buffer_segment_delete_queued(
         %Volume{id: volume_id},
         camera_name,
         hour_key,
         segment_id,
         delete_task_id
       )
       when is_binary(volume_id) do
    mark_live_buffer_segment_delete_queued(
      volume_id,
      camera_name,
      hour_key,
      segment_id,
      delete_task_id
    )
  end

  defp mark_live_buffer_segment_delete_queued(
         volume_id,
         camera_name,
         hour_key,
         segment_id,
         delete_task_id
       )
       when is_binary(volume_id) and is_binary(camera_name) and is_binary(hour_key) and
              is_binary(segment_id) and is_binary(delete_task_id) do
    _queued =
      ActualIndexState.mark_delete_queued(
        volume_id,
        camera_name,
        hour_key,
        [segment_id],
        delete_task_id
      )

    _active = ActualIndexState.mark_delete_active(delete_task_id)
    :ok
  end

  defp mark_live_buffer_segment_delete_queued(
         _volume,
         _camera_name,
         _hour_key,
         _segment_id,
         _delete_task_id
       ),
       do: :ok

  defp mark_live_buffer_segment_delete_done(delete_task_id) when is_binary(delete_task_id) do
    _done = ActualIndexState.mark_delete_done(delete_task_id)
    :ok
  end

  defp mark_live_buffer_segment_delete_done(_delete_task_id), do: :ok

  defp mark_live_buffer_segment_delete_failed(delete_task_id) when is_binary(delete_task_id) do
    _failed = ActualIndexState.mark_delete_failed(delete_task_id)
    :ok
  end

  defp mark_live_buffer_segment_delete_failed(_delete_task_id), do: :ok

  defp mark_live_buffer_hour_deleted(%Volume{id: volume_id}, camera_name, hour_key)
       when is_binary(volume_id) and is_binary(camera_name) and is_binary(hour_key) do
    _deleted = ActualIndexState.mark_hour_deleted(volume_id, camera_name, hour_key)
    :ok
  end

  defp mark_live_buffer_hour_deleted(_volume, _camera_name, _hour_key), do: :ok

  defp delete_live_buffer_adjacent_previews(hour_path, filename, result) do
    basename = Path.basename(filename, Path.extname(filename))
    preview_dir = Path.join(hour_path, ".previews")

    Enum.each(["mp4", "jpg"], fn extension ->
      delete_live_buffer_preview_file(
        Path.join(preview_dir, "#{basename}_preview.#{extension}"),
        result
      )
    end)

    remove_empty_dir(preview_dir, result)
  end

  defp delete_live_buffer_preview_file(path, result) do
    bytes = regular_file_bytes(path)

    case RawFileIO.rm(path, live_buffer_delete_io_opts(:delete_file, path, result)) do
      :ok -> record_deleted_bytes(bytes)
      {:error, :enoent} -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp placement_hour_path(%Volume{root: root}, %{hour_path: hour_path})
       when is_binary(hour_path),
       do: Path.expand(Path.join(root, hour_path))

  defp same_path?(left, right), do: Path.expand(left) == Path.expand(right)

  defp safe_under_root?(path, root) do
    path = Path.expand(path)
    root = Path.expand(root)
    path != root and String.starts_with?(path, root <> "/")
  end

  defp safe_ls(path) do
    case RawFileIO.ls_optional(path, source: :archive_target_broker_safe_ls) do
      {:ok, names} -> names
      {:error, _reason} -> []
    end
  end

  defp path_bytes(path) do
    case RawFileIO.stat_optional(path, source: :archive_target_broker_path_bytes) do
      {:ok, %{type: :regular, size: size}} when is_integer(size) and size > 0 ->
        size

      {:ok, %{type: :directory}} ->
        path
        |> safe_ls()
        |> Enum.reduce(0, fn name, acc -> acc + path_bytes(Path.join(path, name)) end)

      _other ->
        0
    end
  end

  defp regular_file_bytes(path) do
    case RawFileIO.stat_optional(path, source: :archive_target_broker_regular_file_bytes) do
      {:ok, %{type: :regular, size: size}} when is_integer(size) and size > 0 -> size
      {:ok, %{size: size}} when is_integer(size) and size > 0 -> size
      _other -> 0
    end
  end

  defp record_deleted_bytes(bytes) when is_integer(bytes) and bytes > 0,
    do: DiskFlowMetrics.record_deleted_bytes(bytes)

  defp record_deleted_bytes(_bytes), do: :ok

  defp live_buffer_delete_io_opts(lane, path, result) do
    volume_key = Map.get(result, :io_volume_key) || {:path, Path.expand(path)}

    # Live-buffer pruning runs from the archive target broker, close to ingest.
    # Route it through separate DiskIoScheduler lanes so dashboard/backlog
    # diagnostics do not mix no-archive live-buffer churn with retention work.
    # The lanes still map to the same NativeIoGateway delete classes, so they do
    # not bypass shared archive-write pressure.
    [io_lane: live_buffer_delete_io_lane(lane), io_volume: volume_key]
  end

  defp live_buffer_delete_io_lane(:delete_file), do: :live_buffer_delete_file
  defp live_buffer_delete_io_lane(:delete_dir), do: :live_buffer_delete_dir
  defp live_buffer_delete_io_lane(lane), do: lane

  defp remove_empty_dir(path, result) do
    opts =
      if is_map(result) do
        live_buffer_delete_io_opts(:delete_dir, path, result)
      else
        [io_lane: :delete_dir, io_volume: {:path, Path.expand(path)}]
      end

    case RawFileIO.rmdir(path, opts) do
      :ok -> :ok
      {:error, _reason} -> :ok
    end
  end

  defp prune_empty_parent_dirs(path, stop_dir, result) do
    parent = Path.dirname(Path.expand(path))
    stop_dir = Path.expand(stop_dir)

    cond do
      parent == stop_dir ->
        :ok

      not String.starts_with?(parent, stop_dir <> "/") ->
        :ok

      true ->
        remove_empty_dir(parent, result)
        prune_empty_parent_dirs(parent, stop_dir, result)
    end
  end

  defp fetch_volume(%{volumes_by_id: volumes_by_id, config: config}, volume_id) do
    case Map.get(volumes_by_id, volume_id) do
      %Volume{} = volume -> {:ok, volume}
      nil -> fetch_archive_storage_volume(config, volume_id)
    end
  end

  defp fetch_volume(%{volumes_by_id: volumes_by_id}, volume_id) do
    case Map.get(volumes_by_id, volume_id) do
      %Volume{} = volume -> {:ok, volume}
      nil -> :error
    end
  end

  defp fetch_volume(%{config: %Config{} = config}, volume_id),
    do: fetch_archive_storage_volume(config, volume_id)

  defp fetch_archive_storage_volume(%Config{} = config, volume_id) do
    case ArchiveStorage.volume(config, volume_id) do
      %Volume{} = volume -> {:ok, volume}
      nil -> :error
    end
  end

  defp maybe_notify_segment_index(
         %{segment_index_pids_by_name: pids_by_name},
         camera_name,
         path,
         metadata
       ) do
    case Map.get(pids_by_name, camera_name) do
      pid when is_pid(pid) ->
        if Process.alive?(pid) do
          SegmentIndex.segment_created_pid(pid, path, metadata)
        else
          SegmentIndex.segment_created(camera_name, path, metadata)
        end

      _other ->
        SegmentIndex.segment_created(camera_name, path, metadata)
    end
  end

  defp maybe_notify_segment_index(%{config: %Config{} = config}, _camera_name, _path, _metadata)
       when not is_nil(config.storage),
       do: :ok

  defp maybe_notify_segment_index(_context, camera_name, path, metadata) do
    SegmentIndex.segment_created(camera_name, path, metadata)
  end

  defp config_context(%{config_cache: %{cached_at_ms: cached_at_ms} = cache} = state)
       when is_integer(cached_at_ms) do
    now_ms = System.monotonic_time(:millisecond)

    if now_ms - cached_at_ms <= Map.fetch!(state, :config_cache_ttl_ms) do
      {cache, state}
    else
      refresh_config_context(state, now_ms)
    end
  end

  defp config_context(state),
    do: refresh_config_context(state, System.monotonic_time(:millisecond))

  defp refresh_config_context(state, now_ms) do
    cache =
      Store.get()
      |> build_target_context()
      |> Map.put(:cached_at_ms, now_ms)

    {cache, %{state | config_cache: cache}}
  end

  defp build_target_context(%Config{} = config) do
    %{
      config: config,
      cameras_by_name: Map.new(config.cameras, &{&1.name, &1}),
      volumes_by_id: volumes_by_id(config)
    }
  end

  @doc false
  def build_config_context(%Config{} = config) do
    context = %{
      config: config,
      cameras_by_name: Map.new(config.cameras, &{&1.name, &1}),
      volumes_by_id: volumes_by_id(config)
    }

    if not is_nil(config.storage) or SesameDvr.segment_index_sharded?() do
      context
    else
      Map.put(context, :segment_index_pids_by_name, segment_index_pids_by_name(config))
    end
  end

  defp segment_index_pids_by_name(%Config{} = config) do
    config.cameras
    |> Enum.reduce(%{}, fn %Camera{name: camera_name}, acc ->
      case SegmentIndex.pid(camera_name) do
        {:ok, pid} -> Map.put(acc, camera_name, pid)
        :error -> acc
      end
    end)
  end

  defp volumes_by_id(%Config{} = config) do
    volumes =
      config
      |> Config.storage_volumes()
      |> maybe_put_live_buffer_memory_volume(config)

    Map.new(volumes, &{&1.id, &1})
  end

  defp maybe_put_live_buffer_memory_volume(volumes, %Config{} = config) do
    if LiveBuffer.memory_mode?() do
      [LiveBuffer.memory_volume(config) | volumes]
    else
      volumes
    end
  end

  defp select_write_volume(%Config{} = config, camera_name, state) do
    {snapshot, state} = volume_snapshot(config, state)

    case sticky_camera_write_volume(config, snapshot, camera_name) do
      {:ok, %Volume{}, _status} = result ->
        {result, state}

      :pass ->
        state = maybe_load_volume_cursors(config, state)

        pick_write_volume(config, snapshot, camera_name, state)
    end
  end

  defp pick_write_volume(%Config{} = config, snapshot, camera_name, state) do
    case volume_picker(config, snapshot, state) do
      {%{type: :weighted_round_robin} = picker, state} ->
        {result, cursor_key, cursor_value} =
          pick_weighted_round_robin_volume(picker, camera_name, state)

        {result, remember_volume_cursor(state, cursor_key, cursor_value)}

      {:pass, state} ->
        {result, cursors} =
          VolumeManager.pick_volume(config, snapshot, camera_name, state.volume_cursors)

        {result, maybe_schedule_volume_cursor_persist(state, cursors)}
    end
  end

  defp sticky_camera_write_volume(%Config{} = config, snapshot, camera_name)
       when is_binary(camera_name) do
    policy = Config.storage(config).write_policy || %WritePolicy{}

    if policy.scope == "camera" and policy.type in ["round_robin", "weighted_round_robin"] do
      candidates = VolumeManager.writable_candidates(config, snapshot)
      ids = sticky_candidate_ids(candidates, policy)

      case sticky_candidate(candidates, ids, camera_name) do
        {%Volume{} = volume, status} -> {:ok, volume, status}
        nil -> :pass
      end
    else
      :pass
    end
  end

  defp sticky_camera_write_volume(_config, _snapshot, _camera_name), do: :pass

  defp sticky_candidate_ids(candidates, %WritePolicy{type: "weighted_round_robin"}) do
    Enum.flat_map(candidates, fn {%Volume{id: id, weight: weight}, _status} ->
      List.duplicate(id, normalized_weight(weight))
    end)
  end

  defp sticky_candidate_ids(candidates, _policy) do
    Enum.map(candidates, fn {%Volume{id: id}, _status} -> id end)
  end

  defp sticky_candidate(_candidates, [], _camera_name), do: nil

  defp sticky_candidate(candidates, ids, camera_name) do
    id = Enum.at(ids, :erlang.phash2(camera_name, length(ids)))

    Enum.find(candidates, fn
      {%Volume{id: ^id}, _status} -> true
      _other -> false
    end)
  end

  defp normalized_weight(weight) when is_integer(weight) and weight > 0, do: weight
  defp normalized_weight(_weight), do: 1

  defp volume_snapshot(%Config{} = config, state) do
    now_ms = System.monotonic_time(:millisecond)
    key = volume_snapshot_cache_key(config)

    cond do
      is_map(state.volume_snapshot) and state.volume_snapshot_cache_key == key and
          fresh_volume_snapshot?(state.volume_snapshot_cached_at_ms, now_ms) ->
        {state.volume_snapshot, state}

      true ->
        {snapshot, source} = cached_or_configured_volume_snapshot(config)

        state =
          if source == :configured do
            %{state | volume_snapshot: nil, volume_snapshot_cached_at_ms: nil}
          else
            %{
              state
              | volume_snapshot: snapshot,
                volume_snapshot_cached_at_ms: now_ms,
                volume_snapshot_cache_key: key,
                volume_picker_cache: nil,
                volume_picker_cache_key: nil
            }
          end

        {snapshot, state}
    end
  end

  defp volume_picker(%Config{} = config, snapshot, state) do
    key = {volume_snapshot_cache_key(config), Map.get(state, :volume_snapshot_cached_at_ms)}

    case {Map.get(state, :volume_picker_cache_key), Map.get(state, :volume_picker_cache)} do
      {^key, %{type: :weighted_round_robin} = picker} ->
        {picker, state}

      _other ->
        case build_volume_picker(config, snapshot) do
          {:ok, picker} ->
            picker = Map.put(picker, :cache_key, key)

            {picker,
             %{
               state
               | volume_picker_cache: picker,
                 volume_picker_cache_key: key
             }}

          :pass ->
            {:pass, %{state | volume_picker_cache: nil, volume_picker_cache_key: nil}}
        end
    end
  end

  defp build_volume_picker(%Config{} = config, snapshot) do
    policy = Config.storage(config).write_policy || %WritePolicy{}

    case policy do
      %WritePolicy{type: "weighted_round_robin"} ->
        weighted = weighted_round_robin_entries(config, snapshot)

        if weighted == [] do
          :pass
        else
          # Native ingest asks this GenServer for every archive segment target.
          # Rebuilding the same weighted candidate list on every 4-second
          # segment wastes BEAM reductions; keep the immutable picker alongside
          # the volume snapshot and only rebuild when that snapshot changes.
          {:ok,
           %{
             type: :weighted_round_robin,
             scope: policy.scope,
             weighted: List.to_tuple(weighted)
           }}
        end

      _other ->
        :pass
    end
  end

  defp weighted_round_robin_entries(%Config{} = config, snapshot) do
    config
    |> VolumeManager.writable_candidates(snapshot)
    |> Enum.flat_map(fn {%Volume{id: id, weight: weight} = volume, status} ->
      List.duplicate({id, volume, status}, normalized_weight(weight))
    end)
  end

  defp pick_weighted_round_robin_volume(%{weighted: weighted, scope: scope}, camera_name, state)
       when is_tuple(weighted) do
    count = tuple_size(weighted)

    if count == 0 do
      {{:error, :no_writable_volume}, nil, nil}
    else
      key = picker_cursor_key(scope, camera_name)

      next_index =
        case Map.get(state.volume_cursors, key) do
          index when is_integer(index) -> rem(index + 1, count)
          _other -> 0
        end

      {_id, %Volume{} = volume, status} = elem(weighted, next_index)
      {{:ok, volume, status}, key, next_index}
    end
  end

  defp picker_cursor_key(scope, camera_name)
       when scope in ["camera", "camera_segment"] and is_binary(camera_name) do
    {:camera, camera_name}
  end

  defp picker_cursor_key(_scope, _camera_name), do: :global

  defp remember_volume_cursor(state, nil, _value), do: state

  defp remember_volume_cursor(state, key, value) do
    if Map.get(state.volume_cursors, key) == value do
      state
    else
      # The hot weighted round-robin path advances exactly one cursor per target
      # request. Updating that key directly avoids diffing the full per-camera
      # cursor map on every segment, while still batching durable cursor writes.
      state
      |> Map.merge(%{
        volume_cursors: Map.put(state.volume_cursors, key, value),
        volume_dirty_cursors: Map.put(state.volume_dirty_cursors, key, value),
        volume_cursors_dirty?: true
      })
      |> schedule_volume_cursor_persist()
    end
  end

  defp cached_or_configured_volume_snapshot(%Config{} = config) do
    # Native ingest waits on this broker for every archive target. On a cold
    # cache, do not run mount/df/stat here; the VolumeManager refresher owns FS
    # probing and publishes target snapshots through ETS.
    VolumeManager.target_snapshot(config, @volume_snapshot_opts, volume_snapshot_max_stale_ms())
  end

  defp volume_snapshot_cache_key(%Config{} = config) do
    :erlang.phash2(Config.storage(config))
  end

  defp fresh_volume_snapshot?(cached_at_ms, now_ms)
       when is_integer(cached_at_ms) and is_integer(now_ms) do
    now_ms - cached_at_ms <= volume_snapshot_ttl_ms()
  end

  defp fresh_volume_snapshot?(_cached_at_ms, _now_ms), do: false

  defp volume_snapshot_ttl_ms do
    :sesame_dvr
    |> Application.get_env(:storage_volume_snapshot_ttl_ms, @default_volume_snapshot_ttl_ms)
    |> normalize_int(@default_volume_snapshot_ttl_ms, 0)
  end

  defp volume_snapshot_max_stale_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_target_snapshot_max_stale_ms,
      @default_volume_snapshot_max_stale_ms
    )
    |> normalize_int(@default_volume_snapshot_max_stale_ms, 0)
  end

  defp maybe_load_volume_cursors(%Config{}, %{volume_cursors_loaded?: true} = state), do: state

  defp maybe_load_volume_cursors(%Config{} = config, state) do
    case config |> Config.storage_volumes() |> VolumeWriteState.load_latest() do
      {:ok, %{cursors: cursors}} when is_map(cursors) ->
        %{state | volume_cursors: cursors, volume_cursors_loaded?: true}

      _other ->
        %{state | volume_cursors_loaded?: true}
    end
  end

  defp maybe_schedule_volume_cursor_persist(state, cursors) when is_map(cursors) do
    dirty_cursors = changed_cursors(state.volume_cursors, cursors)

    if map_size(dirty_cursors) == 0 do
      state
    else
      state
      |> Map.merge(%{
        volume_cursors: cursors,
        volume_dirty_cursors: Map.merge(state.volume_dirty_cursors, dirty_cursors),
        volume_cursors_dirty?: true
      })
      |> schedule_volume_cursor_persist()
    end
  end

  defp schedule_volume_cursor_persist(state) do
    case cursor_persist_interval_ms() do
      0 ->
        flush_volume_cursor_persist(state)

      delay_ms ->
        case state.volume_cursor_persist_timer_ref do
          nil ->
            %{
              state
              | volume_cursor_persist_timer_ref:
                  Process.send_after(self(), :persist_volume_cursors, delay_ms)
            }

          _timer_ref ->
            state
        end
    end
  end

  defp flush_volume_cursor_persist(%{volume_cursors_dirty?: true} = state) do
    if map_size(state.volume_dirty_cursors) > 0 do
      VolumeManager.merge_cursors(state.volume_dirty_cursors)
    end

    %{state | volume_cursors_dirty?: false, volume_dirty_cursors: %{}}
  end

  defp flush_volume_cursor_persist(state), do: state

  defp changed_cursors(old_cursors, new_cursors)
       when is_map(old_cursors) and is_map(new_cursors) do
    Enum.reduce(new_cursors, %{}, fn {key, value}, acc ->
      if Map.get(old_cursors, key) == value do
        acc
      else
        Map.put(acc, key, value)
      end
    end)
  end

  defp cursor_persist_interval_ms do
    :sesame_dvr
    |> Application.get_env(
      :storage_volume_cursor_persist_interval_ms,
      @default_cursor_persist_interval_ms
    )
    |> normalize_int(@default_cursor_persist_interval_ms, 0)
  end

  defp maybe_start_auxiliary_shards(opts, 0, shard_count) when shard_count > 1 do
    if Keyword.get(opts, :start_auxiliary_shards, true) do
      1..(shard_count - 1)
      |> Enum.reduce(%{}, fn index, acc ->
        case start_auxiliary_shard(index, shard_count, opts) do
          {:ok, pid} ->
            Map.put(acc, index, pid)

          {:error, reason} ->
            Logger.warning(
              "Archive target broker failed to start shard=#{index} reason=#{inspect(reason)}"
            )

            acc
        end
      end)
    else
      %{}
    end
  end

  defp maybe_start_auxiliary_shards(_opts, _shard_index, _shard_count), do: %{}

  defp start_auxiliary_shard(index, shard_count, opts) do
    shard_opts =
      opts
      |> Keyword.put(:name, shard_name(index))
      |> Keyword.put(:shard_index, index)
      |> Keyword.put(:shard_count, shard_count)
      |> Keyword.put(:start_auxiliary_shards, false)

    case GenServer.start_link(__MODULE__, shard_opts, name: shard_name(index)) do
      {:ok, pid} -> {:ok, pid}
      {:error, {:already_started, pid}} -> {:ok, pid}
      {:error, _reason} = error -> error
    end
  end

  defp maybe_restart_auxiliary_shard(%{auxiliary_shards: shards} = state, pid, reason) do
    case Enum.find(shards, fn {_index, shard_pid} -> shard_pid == pid end) do
      {index, _pid} ->
        if reason not in [:normal, :shutdown] do
          Logger.warning(
            "Archive target broker shard exited shard=#{index} reason=#{inspect(reason)}, restarting"
          )
        end

        case start_auxiliary_shard(index, state.shard_count, []) do
          {:ok, new_pid} ->
            put_in(state.auxiliary_shards[index], new_pid)

          {:error, start_reason} ->
            Logger.warning(
              "Archive target broker failed to restart shard=#{index} reason=#{inspect(start_reason)}"
            )

            update_in(state.auxiliary_shards, &Map.delete(&1, index))
        end

      nil ->
        state
    end
  end

  defp shard_count do
    :sesame_dvr
    |> Application.get_env(@shard_count_env, @default_shard_count)
    |> normalize_int(@default_shard_count, 1)
  end

  defp shard_index(camera_name, shard_count) when is_binary(camera_name) and shard_count > 1 do
    :erlang.phash2(camera_name, shard_count)
  end

  defp shard_index(_camera_name, _shard_count), do: 0

  defp shard_name(0), do: __MODULE__

  defp shard_name(index) when is_integer(index) and index > 0 do
    Module.concat(__MODULE__, "Shard#{index}")
  end

  defp option_ms(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp option_int(opts, key, default, min) do
    opts
    |> Keyword.get(key, default)
    |> normalize_int(default, min)
  end

  defp normalize_int(value, _default, min) when is_integer(value), do: max(value, min)
  defp normalize_int(_value, default, _min), do: default

  defp process_info_value(pid, key, default) when is_pid(pid) do
    case Process.info(pid, key) do
      {^key, value} -> value
      _other -> default
    end
  end

  defp process_info_value(_pid, _key, default), do: default
end
