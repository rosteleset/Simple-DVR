defmodule SesameDvr.Ingest.SegmentCommit do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Ingest.ArchiveCacheDropQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.LiveBuffer
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Storage.CameraIndex
  alias SesameDvr.Storage.CameraIndexCidx
  alias SesameDvr.Storage.HourIndex

  defstruct context: nil, live_buffer_segments: %{}

  def new(%Config{} = config) do
    %__MODULE__{context: ArchiveTargetBroker.build_config_context(config)}
  end

  def from_context(context, live_buffer_segments \\ %{}) when is_map(context) do
    %__MODULE__{context: context, live_buffer_segments: live_buffer_segments}
  end

  def register(
        %__MODULE__{} = state,
        %Camera{} = camera,
        %{volume: %Volume{} = volume} = target,
        metadata,
        unix_ms,
        duration
      )
      when is_map(target) and is_map(metadata) do
    metadata = segment_metadata(target, metadata, unix_ms, duration)

    case native_commit(camera, volume, target, metadata) do
      :ok ->
        {:ok, maybe_enqueue_cache_drop(state, target, metadata)}

      :unavailable ->
        fallback_commit(state, camera, target, metadata, unix_ms, duration)

      {:error, _reason} = error ->
        error
    end
  end

  def register(%__MODULE__{} = state, _camera, _target, _metadata, _unix_ms, _duration),
    do: {:ok, state}

  def cache_drop_required?(metadata) when is_map(metadata) do
    not native_direct_archive_cache_advised?(metadata)
  end

  def cache_drop_required?(_metadata), do: true

  defp native_commit(%Camera{name: camera_name}, %Volume{} = volume, target, metadata) do
    writer_id = HourIndex.writer_id_for_volume(volume)

    FFmpegIngest.segment_commit(
      volume.id,
      camera_name,
      target.hour_key,
      volume.root,
      writer_id,
      cidx_path(volume, camera_name, writer_id),
      target.hour_path,
      HourIndex.hidx_path(target.hour_path, hour_index_writer_id: writer_id),
      segment_id(target.segment_path, metadata),
      target.segment_path,
      unix_ms(metadata),
      duration_ms(metadata),
      bytes(metadata),
      duration_exact(metadata),
      layout_string(metadata),
      byterange_offset(metadata, :init_byterange),
      byterange_length(metadata, :init_byterange),
      byterange_offset(metadata, :segment_byterange),
      byterange_length(metadata, :segment_byterange),
      base_decode_time(metadata),
      fragment_count(metadata),
      init_signature(metadata),
      loaded_from(volume.id),
      native_hidx_generation(metadata),
      native_hidx_header(metadata),
      0,
      0,
      native_hidx_summary_count(metadata),
      native_hidx_summary_from_unix_ms(metadata),
      native_hidx_summary_to_unix_ms(metadata),
      native_hidx_summary_bytes(metadata),
      native_hidx_summary_ranges(metadata),
      not live_buffer_volume?(volume.id),
      payload_ref(metadata),
      payload_bytes(metadata),
      payload(metadata)
    )
  end

  defp fallback_commit(state, camera, target, metadata, unix_ms, duration) do
    with {:ok, live_buffer_segments} <-
           ArchiveTargetBroker.register_committed_segment(
             state.context,
             camera.name,
             target.volume_id,
             target.segment_path,
             target.relative,
             target.hour_key,
             unix_ms,
             duration,
             metadata,
             state.live_buffer_segments
           ) do
      {:ok, %{state | live_buffer_segments: live_buffer_segments}}
    end
  end

  defp segment_metadata(target, metadata, unix_ms, duration) do
    metadata
    |> Map.put(:unix_ms, unix_ms)
    |> Map.put(:relative, target.relative)
    |> Map.put(:volume_id, target.volume_id)
    |> Map.put(:layout, target.layout)
    |> Map.put_new(:duration, duration)
    |> Map.put_new(:bytes, metadata_bytes(metadata))
  end

  defp maybe_enqueue_cache_drop(
         state,
         %{volume_id: volume_id, segment_path: segment_path},
         metadata
       )
       when is_binary(segment_path) do
    if volume_id != LiveBuffer.memory_volume_id() and cache_drop_required?(metadata) do
      ArchiveCacheDropQueue.enqueue(segment_path)
    end

    state
  end

  defp maybe_enqueue_cache_drop(state, _target, _metadata), do: state

  defp cidx_path(%Volume{} = volume, camera_name, writer_id) do
    volume
    |> CameraIndex.path(camera_name, writer_id: writer_id)
    |> CameraIndexCidx.path_for_term_path()
  end

  defp live_buffer_volume?(volume_id) when is_binary(volume_id) do
    volume_id == LiveBuffer.memory_volume_id() or LiveBuffer.disk_volume?(volume_id)
  end

  defp live_buffer_volume?(_volume_id), do: false

  defp loaded_from(volume_id),
    do: if(live_buffer_volume?(volume_id), do: "live_buffer", else: "ingest")

  defp segment_id(segment_path, metadata) do
    metadata
    |> map_get(:segment_id)
    |> case do
      id when is_binary(id) and id != "" -> id
      _other -> Path.basename(segment_path)
    end
  end

  defp unix_ms(metadata), do: metadata |> map_get(:unix_ms) |> int_value(0)

  defp duration_ms(metadata) do
    case map_get(metadata, :duration_ms) do
      value when is_integer(value) -> max(value, 0)
      _other -> metadata |> map_get(:duration) |> duration_to_ms()
    end
  end

  defp bytes(metadata) do
    metadata
    |> map_get(:bytes)
    |> case do
      value when is_integer(value) and value >= 0 -> value
      _other -> metadata |> map_get(:payload_bytes) |> int_value(0)
    end
  end

  defp metadata_bytes(metadata),
    do: max(bytes(metadata), byterange_length(metadata, :segment_byterange))

  defp payload(metadata) do
    case map_get(metadata, :payload) do
      value when is_binary(value) -> value
      _other -> ""
    end
  end

  defp payload_ref(metadata) do
    case map_get(metadata, :payload_ref) do
      value when is_binary(value) -> value
      _other -> ""
    end
  end

  defp payload_bytes(metadata), do: metadata |> map_get(:payload_bytes) |> int_value(0)

  defp duration_exact(metadata) do
    case map_get(metadata, :duration_exact) do
      false -> false
      "false" -> false
      _other -> duration_ms(metadata) > 0
    end
  end

  defp layout_string(metadata) do
    case map_get(metadata, :layout) do
      :archive_fmp4 -> "archive_fmp4"
      "archive_fmp4" -> "archive_fmp4"
      :hls_passthrough -> "hls_passthrough"
      "hls_passthrough" -> "hls_passthrough"
      :mixed -> "mixed"
      "mixed" -> "mixed"
      _other -> "archive_fmp4"
    end
  end

  defp byterange_offset(metadata, key), do: byterange_part(metadata, key, :offset)
  defp byterange_length(metadata, key), do: byterange_part(metadata, key, :length)

  defp byterange_part(metadata, key, part) do
    case map_get(metadata, key) do
      %{} = range -> range |> map_get(part) |> int_value(-1)
      _other -> -1
    end
  end

  defp base_decode_time(metadata) do
    case map_get(metadata, :base_decode_time) do
      value when is_integer(value) and value >= 0 -> value
      _other -> -1
    end
  end

  defp fragment_count(metadata) do
    case map_get(metadata, :fragment_count) do
      value when is_integer(value) and value > 0 -> value
      _other -> 0
    end
  end

  defp init_signature(metadata) do
    case map_get(metadata, :init_signature) do
      value when is_binary(value) -> value
      _other -> ""
    end
  end

  defp native_hidx_generation(metadata) do
    metadata
    |> map_get(:native_hour_index, %{})
    |> map_get(:generation)
    |> int_value(0)
  end

  defp native_hidx_header(metadata) do
    metadata
    |> map_get(:native_hour_index, %{})
    |> map_get(:native_hidx_header)
  end

  defp native_hidx_summary_count(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:count)
    |> int_value(0)
  end

  defp native_hidx_summary_from_unix_ms(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:from_unix_ms)
    |> int_value(-1)
  end

  defp native_hidx_summary_to_unix_ms(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:to_unix_ms)
    |> int_value(-1)
  end

  defp native_hidx_summary_bytes(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:bytes)
    |> int_value(0)
  end

  defp native_hidx_summary_ranges(metadata) do
    metadata
    |> native_hidx_summary()
    |> map_get(:ranges, [])
    |> normalize_ranges()
  end

  defp native_hidx_summary(metadata) do
    metadata
    |> map_get(:native_hour_index, %{})
    |> map_get(:summary, %{})
  end

  defp normalize_ranges(ranges) when is_list(ranges) do
    Enum.flat_map(ranges, fn
      {from, duration} when is_number(from) and is_number(duration) ->
        [{int_value(from, 0), int_value(duration, 0)}]

      %{from: from, duration: duration} when is_number(from) and is_number(duration) ->
        [{int_value(from, 0), int_value(duration, 0)}]

      %{"from" => from, "duration" => duration} when is_number(from) and is_number(duration) ->
        [{int_value(from, 0), int_value(duration, 0)}]

      _range ->
        []
    end)
  end

  defp normalize_ranges(_ranges), do: []

  defp native_direct_archive_cache_advised?(metadata) when is_map(metadata) do
    is_map(Map.get(metadata, :init_byterange)) and is_map(Map.get(metadata, :segment_byterange))
  end

  defp duration_to_ms(value) when is_integer(value) and value >= 0, do: value * 1_000
  defp duration_to_ms(value) when is_float(value) and value > 0, do: round(value * 1_000)
  defp duration_to_ms(_value), do: 0

  defp int_value(value, _default) when is_integer(value), do: value

  defp int_value(value, default) when is_float(value) do
    if value == value and value < 9_000_000_000_000_000_000 and
         value > -9_000_000_000_000_000_000,
       do: round(value),
       else: default
  end

  defp int_value(value, default) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} -> parsed
      _other -> default
    end
  end

  defp int_value(_value, default), do: default

  defp map_get(map, key, default \\ nil)

  defp map_get(map, key, default) when is_map(map) and is_binary(key) do
    Map.get(map, key, Map.get(map, String.to_atom(key), default))
  end

  defp map_get(map, key, default) when is_map(map) do
    Map.get(map, key, Map.get(map, to_string(key), default))
  end

  defp map_get(_map, _key, default), do: default
end
