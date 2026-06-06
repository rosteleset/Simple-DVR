defmodule SesameDvr.BeamProfiler do
  @moduledoc false

  @default_duration_ms 5_000
  @max_duration_ms 60_000
  @default_limit 30
  @max_limit 200

  def profile(opts \\ []) do
    duration_ms = opts |> Keyword.get(:duration_ms, @default_duration_ms) |> clamp_duration()
    limit = opts |> Keyword.get(:limit, @default_limit) |> clamp_limit()
    include_metadata = Keyword.get(opts, :include_metadata, true)

    if include_metadata do
      detailed_profile(duration_ms, limit)
    else
      lightweight_profile(duration_ms)
    end
  end

  defp detailed_profile(duration_ms, limit) do
    started_at = System.monotonic_time(:millisecond)
    before = reduction_samples()
    Process.sleep(duration_ms)
    after_samples = reduction_samples()
    finished_at = System.monotonic_time(:millisecond)
    interval_ms = finished_at - started_at

    metadata = %{}
    deltas = reduction_deltas(before, after_samples, metadata)
    total_reductions = sum_key(deltas, :reductionsDelta)

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      intervalMs: interval_ms,
      totalReductionsDelta: total_reductions,
      totalReductionsPerSecond: per_second(total_reductions, interval_ms),
      processCount: map_size(after_samples),
      topProcesses: deltas |> top_by(:reductionsDelta, limit) |> Enum.map(&drop_pid/1),
      byInitialCall: group_profile(deltas, :initialCall, limit, total_reductions, interval_ms),
      byCurrentFunction:
        group_profile(deltas, :currentFunction, limit, total_reductions, interval_ms),
      byCamera: group_profile(deltas, :camera, limit, total_reductions, interval_ms),
      byComponentModule:
        group_profile(deltas, :componentModule, limit, total_reductions, interval_ms),
      byStage: group_profile(deltas, :stage, limit, total_reductions, interval_ms),
      byVideoCodec: group_profile(deltas, :videoCodec, limit, total_reductions, interval_ms),
      byResolution: group_profile(deltas, :resolution, limit, total_reductions, interval_ms),
      byVideoFps: group_profile(deltas, :videoFpsLabel, limit, total_reductions, interval_ms),
      byAudioMode: group_profile(deltas, :audioMode, limit, total_reductions, interval_ms),
      byMediaProfile: group_profile(deltas, :mediaProfile, limit, total_reductions, interval_ms)
    }
  end

  defp lightweight_profile(duration_ms) do
    started_at = System.monotonic_time(:millisecond)
    {before_reductions, _since_last_call} = :erlang.statistics(:reductions)
    Process.sleep(duration_ms)
    {after_reductions, _since_last_call} = :erlang.statistics(:reductions)
    finished_at = System.monotonic_time(:millisecond)
    interval_ms = finished_at - started_at
    total_reductions = max(after_reductions - before_reductions, 0)

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      intervalMs: interval_ms,
      totalReductionsDelta: total_reductions,
      totalReductionsPerSecond: per_second(total_reductions, interval_ms),
      processCount: :erlang.system_info(:process_count),
      topProcesses: [],
      byInitialCall: [],
      byCurrentFunction: [],
      byCamera: [],
      byComponentModule: [],
      byStage: [],
      byVideoCodec: [],
      byResolution: [],
      byVideoFps: [],
      byAudioMode: [],
      byMediaProfile: []
    }
  end

  defp clamp_duration(duration_ms) when is_integer(duration_ms) do
    duration_ms
    |> max(100)
    |> min(@max_duration_ms)
  end

  defp clamp_duration(_duration_ms), do: @default_duration_ms

  defp clamp_limit(limit) when is_integer(limit) do
    limit
    |> max(1)
    |> min(@max_limit)
  end

  defp clamp_limit(_limit), do: @default_limit

  defp reduction_samples do
    Process.list()
    |> Enum.reduce(%{}, fn pid, acc ->
      case process_sample(pid) do
        nil -> acc
        sample -> Map.put(acc, pid, sample)
      end
    end)
  end

  defp process_sample(pid) do
    case Process.info(pid, process_sample_keys()) do
      nil ->
        nil

      info ->
        initial_call = process_initial_call(info)
        current_function = Keyword.get(info, :current_function)
        registered_name = registered_name(Keyword.get(info, :registered_name))

        %{
          pid: pid,
          pidString: inspect(pid),
          registeredName: registered_name,
          memoryBytes: Keyword.get(info, :memory, 0),
          messageQueueLen: Keyword.get(info, :message_queue_len, 0),
          reductions: Keyword.get(info, :reductions, 0),
          initialCallMfa: initial_call,
          initialCall: mfa_to_string(initial_call),
          currentFunction: mfa_to_string(current_function),
          componentModule: component_module(initial_call, current_function, registered_name)
        }
    end
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp process_sample_keys do
    [
      :reductions,
      :memory,
      :initial_call,
      :current_function,
      :registered_name,
      :message_queue_len,
      :dictionary
    ]
  end

  defp process_initial_call(info) do
    info
    |> Keyword.get(:dictionary, [])
    |> Keyword.get(:"$initial_call")
    |> case do
      nil -> Keyword.get(info, :initial_call)
      initial_call -> initial_call
    end
  end

  defp reduction_deltas(before, after_samples, metadata) do
    after_samples
    |> Enum.flat_map(fn {pid, sample} ->
      case Map.fetch(before, pid) do
        {:ok, old_sample} ->
          delta = max(sample.reductions - old_sample.reductions, 0)

          if delta > 0 do
            meta = Map.get(metadata, pid, %{})

            [
              sample
              |> Map.drop([:initialCallMfa, :reductions])
              |> Map.merge(meta)
              |> Map.put(:reductionsDelta, delta)
            ]
          else
            []
          end

        :error ->
          []
      end
    end)
  end

  defp group_profile(items, key, limit, total_reductions, interval_ms) do
    items
    |> Enum.group_by(&group_value(&1, key))
    |> Enum.map(fn {value, group_items} ->
      reductions = sum_key(group_items, :reductionsDelta)

      %{
        key => value,
        count: length(group_items),
        reductionsDelta: reductions,
        reductionsPerSecond: per_second(reductions, interval_ms),
        percent: percent(reductions, total_reductions),
        memoryBytes: sum_key(group_items, :memoryBytes),
        messageQueueLen: sum_key(group_items, :messageQueueLen)
      }
      |> Map.merge(group_metadata(key, group_items))
    end)
    |> Enum.sort_by(& &1.reductionsDelta, :desc)
    |> Enum.take(limit)
  end

  defp group_value(item, key) do
    case Map.fetch(item, key) do
      {:ok, nil} -> "unknown"
      {:ok, value} -> value
      :error -> "unknown"
    end
  end

  defp group_metadata(_key, _group_items), do: %{}

  defp per_second(value, interval_ms) when is_integer(interval_ms) and interval_ms > 0 do
    Float.round(value * 1_000 / interval_ms, 2)
  end

  defp per_second(_value, _interval_ms), do: 0.0

  defp percent(_value, 0), do: 0.0
  defp percent(value, total), do: Float.round(value * 100 / total, 2)

  defp top_by(items, key, limit) do
    items
    |> Enum.sort_by(&(Map.get(&1, key) || 0), :desc)
    |> Enum.take(limit)
  end

  defp sum_key(items, key) do
    items
    |> Enum.map(&(Map.get(&1, key) || 0))
    |> Enum.sum()
  end

  defp drop_pid(sample), do: Map.drop(sample, [:pid])

  defp registered_name([]), do: nil
  defp registered_name(name) when is_atom(name), do: Atom.to_string(name)
  defp registered_name(name), do: inspect(name)

  defp component_module(initial_call, current_function, registered_name) do
    text =
      [mfa_to_string(initial_call), mfa_to_string(current_function), registered_name]
      |> Enum.reject(&is_nil/1)
      |> Enum.join(" ")

    cond do
      text == "" ->
        "BEAM runtime"

      String.contains?(text, "SesameDvr.Previews") ->
        "Preview"

      String.contains?(text, "SesameDvr.Archive.Export") ->
        "Export"

      String.contains?(text, "SesameDvr.Camera.FFprobe") or
          String.contains?(text, "FFprobe") ->
        "Probe"

      String.contains?(text, "SesameDvr.DiskIoScheduler") ->
        "Disk IO scheduler"

      String.contains?(text, "SesameDvr.DVR.") or
        String.contains?(text, "SegmentIndex") or
        String.contains?(text, "SesameDvr.Ingest.ArchiveCommitQueue") or
        String.contains?(text, "SesameDvr.Ingest.ArchiveIndexQueue") or
        String.contains?(text, "SesameDvr.Ingest.ArchiveCatalogQueue") or
        String.contains?(text, "SesameDvr.Ingest.ArchiveTargetBroker") or
        String.contains?(text, "SesameDvr.Storage.ArchiveIndexWriter") or
        String.contains?(text, "SesameDvr.Storage.CameraIndex") or
        String.contains?(text, "SesameDvr.Storage.HourIndex") or
        String.contains?(text, "SesameDvr.Storage.VolumeIndex") or
          String.contains?(text, "SesameDvr.Storage.VolumeManager") ->
        "DVR index/archive"

      String.contains?(text, "SesameDvr.Failover") ->
        "Failover"

      String.contains?(text, "SesameDvr.Web.Whep") or
        String.contains?(text, "WebRTC") or
          String.contains?(text, "WHEP") ->
        "WebRTC/session"

      String.contains?(text, "SesameDvr.Web.") or
        String.contains?(text, "Bandit.") or
          String.contains?(text, "Plug.") ->
        "Playback/API"

      String.contains?(text, "SesameDvr.Onvif") ->
        "ONVIF"

      String.contains?(text, "SesameDvr.Camera.") or
          String.contains?(text, "SesameDvr.Config.") ->
        "Runtime/config"

      String.contains?(text, "SesameDvr.Retention") ->
        "Retention"

      String.contains?(text, "SesameDvr.SystemMetrics") or
        String.contains?(text, "SesameDvr.EventLogStore") or
          String.contains?(text, "FFmpegLogStore") ->
        "Metrics/logs"

      true ->
        "BEAM runtime"
    end
  end

  defp mfa_to_string({module, function, arity})
       when is_atom(module) and is_atom(function) and is_integer(arity) do
    "#{Atom.to_string(module)}.#{function}/#{arity}"
  end

  defp mfa_to_string({module, function, args})
       when is_atom(module) and is_atom(function) and is_list(args) do
    "#{Atom.to_string(module)}.#{function}/#{length(args)}"
  end

  defp mfa_to_string(nil), do: nil
  defp mfa_to_string(value), do: inspect(value)
end
