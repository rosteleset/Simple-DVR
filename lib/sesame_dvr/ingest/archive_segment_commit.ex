defmodule SesameDvr.Ingest.ArchiveSegmentCommit do
  @moduledoc false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Ingest.ArchiveCacheDropQueue
  alias SesameDvr.Ingest.ArchiveTargetBroker
  alias SesameDvr.Ingest.LiveBuffer

  defstruct context: nil, live_buffer_segments: %{}

  def new(%Config{} = config) do
    %__MODULE__{context: ArchiveTargetBroker.build_config_context(config)}
  end

  def register(
        %__MODULE__{} = state,
        %Camera{} = camera,
        target,
        metadata,
        unix_ms,
        duration
      )
      when is_map(target) and is_map(metadata) do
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
      state =
        %{state | live_buffer_segments: live_buffer_segments}
        |> record_committed_segment(camera, target, metadata, unix_ms)
        |> maybe_enqueue_cache_drop(target)

      {:ok, state}
    end
  end

  def register(%__MODULE__{} = state, _camera, _target, _metadata, _unix_ms, _duration),
    do: {:ok, state}

  def cache_drop_required?(metadata) when is_map(metadata) do
    not native_direct_archive_cache_advised?(metadata)
  end

  def cache_drop_required?(_metadata), do: true

  defp record_committed_segment(
         state,
         %Camera{name: camera_name},
         %{volume_id: volume_id},
         metadata,
         unix_ms
       ) do
    if volume_id == LiveBuffer.memory_volume_id() do
      DiskFlowMetrics.record_archive_segment_metadata(camera_name, metadata, unix_ms)
    end

    state
  end

  defp maybe_enqueue_cache_drop(state, %{volume_id: volume_id, segment_path: segment_path})
       when is_binary(segment_path) do
    if volume_id != LiveBuffer.memory_volume_id() do
      ArchiveCacheDropQueue.enqueue(segment_path)
    end

    state
  end

  defp maybe_enqueue_cache_drop(state, _target), do: state

  defp native_direct_archive_cache_advised?(metadata) when is_map(metadata) do
    is_map(Map.get(metadata, :init_byterange)) and is_map(Map.get(metadata, :segment_byterange))
  end
end
