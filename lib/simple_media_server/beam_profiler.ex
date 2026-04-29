defmodule SimpleMediaServer.BeamProfiler do
  @moduledoc false

  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config.Camera

  @default_duration_ms 5_000
  @max_duration_ms 60_000
  @default_limit 30
  @max_limit 200
  @state_get_timeout_ms 50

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

    metadata = membrane_metadata(after_samples)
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
      byRtmpPush: group_profile(deltas, :rtmpPush, limit, total_reductions, interval_ms),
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
      byRtmpPush: [],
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
        dictionary = Keyword.get(info, :dictionary, [])

        %{
          pid: pid,
          pidString: inspect(pid),
          registeredName: registered_name(Keyword.get(info, :registered_name)),
          memoryBytes: Keyword.get(info, :memory, 0),
          messageQueueLen: Keyword.get(info, :message_queue_len, 0),
          reductions: Keyword.get(info, :reductions, 0),
          initialCallMfa: initial_call,
          initialCall: mfa_to_string(initial_call),
          currentFunction: mfa_to_string(Keyword.get(info, :current_function)),
          membranePath: membrane_path(dictionary)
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

  defp membrane_path(dictionary) do
    case Keyword.get(dictionary, :membrane_path) do
      path when is_list(path) -> Enum.map(path, &to_string/1)
      _other -> []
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

  defp membrane_metadata(samples) do
    samples
    |> membrane_producers()
    |> then(fn producers ->
      path_metadata = membrane_path_metadata(samples, producers)

      Enum.reduce(producers, path_metadata, fn producer, acc ->
        acc
        |> Map.put(producer.pid, producer_metadata(producer))
        |> maybe_put_pipeline_metadata(producer)
      end)
    end)
  end

  defp membrane_path_metadata(samples, producers) do
    producers_by_pipeline_ref =
      producers
      |> Enum.flat_map(fn producer ->
        case pipeline_path_ref(producer.pipeline) do
          nil -> []
          ref -> [{ref, producer}]
        end
      end)
      |> Map.new()

    samples
    |> Enum.flat_map(fn {pid, sample} ->
      case sample.membranePath do
        [pipeline_ref | path] ->
          case Map.fetch(producers_by_pipeline_ref, pipeline_ref) do
            {:ok, producer} -> [{pid, path_metadata(producer, path)}]
            :error -> []
          end

        _other ->
          []
      end
    end)
    |> Map.new()
  end

  defp path_metadata(producer, path) do
    stage = path_stage(path)

    %{
      camera: producer.camera,
      sourceKind: producer.sourceKind,
      audioMode: producer.audioMode,
      rtmpPush: producer.rtmpPush,
      componentType: "membrane",
      componentName: List.last(path) || "pipeline",
      componentModule: module_from_path(path),
      stage: stage
    }
    |> Map.merge(media_metadata(producer))
  end

  defp pipeline_path_ref(pid) when is_pid(pid) do
    pid
    |> inspect()
    |> String.replace_prefix("#PID", "")
    |> Kernel.<>("/")
  end

  defp pipeline_path_ref(_pid), do: nil

  defp path_stage([]), do: "pipeline"

  defp path_stage(path) do
    path
    |> Enum.map(&normalize_path_part/1)
    |> Enum.join("")
  end

  defp normalize_path_part(part) when is_binary(part) do
    cond do
      String.starts_with?(part, "{:parser,") -> ":parser"
      String.starts_with?(part, "{:depayloader,") -> ":depayloader"
      String.starts_with?(part, "{:rtmp_h264_parser,") -> ":rtmp_h264_parser"
      String.starts_with?(part, "{:aac_parser,") -> ":aac_parser"
      String.starts_with?(part, "{:rtmp_tee,") -> ":rtmp_tee"
      String.starts_with?(part, "{:cmaf_muxer,") -> ":cmaf_muxer"
      true -> part
    end
  end

  defp normalize_path_part(part), do: to_string(part)

  defp module_from_path(path) do
    stage = path_stage(path)

    cond do
      String.ends_with?(stage, ":source/") -> "Membrane.RTSP.Source"
      String.ends_with?(stage, ":sink/") -> "Membrane.HTTPAdaptiveStream.SinkBin"
      String.contains?(stage, ":rtp_demuxer") -> "Membrane.RTP.Demuxer"
      String.contains?(stage, ":tcp_source") -> "Membrane.TCP.Source"
      String.contains?(stage, ":tcp_decapsulator") -> "Membrane.RTSP.TCP.Decapsulator"
      String.contains?(stage, ":demuxer") -> "Membrane.MPEG.TS.Demuxer"
      String.contains?(stage, ":rtmp_sink") -> "Membrane.RTMP.Sink"
      String.contains?(stage, ":rtmp_tee") -> "Membrane.Tee.Parallel"
      String.contains?(stage, ":rtmp_h264_parser") -> "Membrane.H264.Parser"
      String.contains?(stage, ":aac_parser") -> "Membrane.AAC.Parser"
      String.contains?(stage, ":cmaf_muxer") -> "Membrane.MP4.Muxer.CMAF"
      true -> nil
    end
  end

  defp membrane_producers(samples) do
    samples
    |> Enum.filter(fn {_pid, sample} ->
      match?({SimpleMediaServer.Ingest.MembraneProducer, :init, 1}, sample.initialCallMfa)
    end)
    |> Enum.flat_map(fn {pid, _sample} ->
      case get_state(pid) do
        %{camera: %Camera{} = camera} = state ->
          pipeline = state |> Map.get(:pipeline) |> actual_pipeline_pid()

          [
            %{
              pid: pid,
              camera: camera.name,
              sourceKind: state |> Map.get(:source_kind) |> atom_to_string(),
              pipeline: pipeline,
              audioMode: state |> Map.get(:audio_mode) |> atom_to_string(),
              rtmpPush: camera.rtmp_push_url not in [nil, ""]
            }
          ]

        _other ->
          []
      end
    end)
    |> with_ffprobe_summaries()
  end

  defp with_ffprobe_summaries(producers) do
    summaries =
      producers
      |> Enum.map(& &1.camera)
      |> FFprobeStore.summaries()

    Enum.map(producers, fn producer ->
      Map.put(producer, :ffprobeSummary, Map.get(summaries, producer.camera))
    end)
  rescue
    _error -> producers
  catch
    :exit, _reason -> producers
  end

  defp actual_pipeline_pid(pid) when is_pid(pid) do
    cond do
      pipeline_pid?(pid) ->
        pid

      true ->
        pid
        |> supervisor_child_pids()
        |> Enum.find(&pipeline_pid?/1)
    end
  end

  defp actual_pipeline_pid(_pid), do: nil

  defp pipeline_pid?(pid) when is_pid(pid) do
    match?(%{__struct__: Membrane.Core.Pipeline.State}, get_state(pid))
  end

  defp pipeline_pid?(_pid), do: false

  defp supervisor_child_pids(pid) do
    pid
    |> Supervisor.which_children()
    |> Enum.flat_map(fn
      {_id, child, _type, _modules} when is_pid(child) -> [child]
      _other -> []
    end)
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp producer_metadata(producer) do
    %{
      camera: producer.camera,
      sourceKind: producer.sourceKind,
      audioMode: producer.audioMode,
      rtmpPush: producer.rtmpPush,
      componentType: "producer",
      componentName: "producer",
      componentModule: "SimpleMediaServer.Ingest.MembraneProducer",
      stage: "producer"
    }
    |> Map.merge(media_metadata(producer))
  end

  defp maybe_put_pipeline_metadata(acc, %{pipeline: pid} = producer) when is_pid(pid) do
    walk_component(pid, producer, acc, MapSet.new())
  end

  defp maybe_put_pipeline_metadata(acc, _producer), do: acc

  defp walk_component(pid, producer, acc, seen) when is_pid(pid) do
    if MapSet.member?(seen, pid) do
      acc
    else
      seen = MapSet.put(seen, pid)

      case get_state(pid) do
        %{__struct__: Membrane.Core.Pipeline.State} = state ->
          meta = component_metadata(state, producer, "pipeline")

          acc
          |> Map.put(pid, meta)
          |> put_component_utilities(state, producer, meta)
          |> walk_children(state, producer, seen)

        %{__struct__: Membrane.Core.Bin.State} = state ->
          meta = component_metadata(state, producer, "bin")

          acc
          |> Map.put(pid, meta)
          |> put_component_utilities(state, producer, meta)
          |> walk_children(state, producer, seen)

        %{__struct__: Membrane.Core.Element.State} = state ->
          meta = component_metadata(state, producer, "element")

          acc
          |> Map.put(pid, meta)
          |> put_component_utilities(state, producer, meta)

        _other ->
          acc
      end
    end
  end

  defp walk_component(_pid, _producer, acc, _seen), do: acc

  defp walk_children(acc, %{children: children}, producer, seen) when is_map(children) do
    Enum.reduce(children, acc, fn {_name, child}, acc ->
      walk_component(Map.get(child, :pid), producer, acc, seen)
    end)
  end

  defp walk_children(acc, _state, _producer, _seen), do: acc

  defp put_component_utilities(acc, state, producer, component_meta) do
    acc =
      acc
      |> put_utility_pid(Map.get(state, :stalker), producer, component_meta, "stalker")
      |> put_utility_pid(
        Map.get(state, :resource_guard),
        producer,
        component_meta,
        "resource_guard"
      )
      |> put_utility_pid(
        Map.get(state, :subprocess_supervisor),
        producer,
        component_meta,
        "supervisor"
      )

    case get_state(Map.get(state, :subprocess_supervisor)) do
      %{children: children} when is_map(children) ->
        Enum.reduce(children, acc, fn {pid, child}, acc ->
          put_utility_pid(acc, pid, producer, component_meta, utility_name(Map.get(child, :name)))
        end)

      _other ->
        acc
    end
  end

  defp put_utility_pid(acc, pid, producer, component_meta, utility_name) when is_pid(pid) do
    Map.put(acc, pid, %{
      camera: producer.camera,
      sourceKind: producer.sourceKind,
      audioMode: producer.audioMode,
      rtmpPush: producer.rtmpPush,
      componentType: "utility",
      componentName: component_meta.componentName,
      componentModule: component_meta.componentModule,
      utilityName: utility_name,
      stage: component_meta.stage <> "/" <> utility_name
    })
  end

  defp put_utility_pid(acc, _pid, _producer, _component_meta, _utility_name), do: acc

  defp component_metadata(state, producer, component_type) do
    name = state |> Map.get(:name) |> component_name()
    module = state |> Map.get(:module) |> module_to_string()

    %{
      camera: producer.camera,
      sourceKind: producer.sourceKind,
      audioMode: producer.audioMode,
      rtmpPush: producer.rtmpPush,
      componentType: component_type,
      componentName: name,
      componentModule: module,
      stage: stage_name(component_type, name, module)
    }
    |> Map.merge(media_metadata(producer))
  end

  defp media_metadata(%{ffprobeSummary: %{status: "ok"} = summary}) do
    width = Map.get(summary, :videoWidth)
    height = Map.get(summary, :videoHeight)
    resolution = resolution(width, height)
    codec = Map.get(summary, :videoCodec)
    fps = Map.get(summary, :videoFps)
    audio_codec = Map.get(summary, :audioCodec)

    %{
      videoCodec: codec,
      videoWidth: width,
      videoHeight: height,
      resolution: resolution,
      videoFps: fps,
      videoFpsLabel: fps_label(fps),
      audioCodec: audio_codec,
      bitRate: Map.get(summary, :bitRate),
      mediaProfile: media_profile(codec, resolution, fps, audio_codec)
    }
  end

  defp media_metadata(%{ffprobeSummary: %{status: "error"} = summary}) do
    %{
      ffprobeError: Map.get(summary, :error),
      mediaProfile: "ffprobe_error"
    }
  end

  defp media_metadata(_producer), do: %{mediaProfile: "ffprobe_unknown"}

  defp resolution(width, height) when is_integer(width) and is_integer(height) do
    "#{width}x#{height}"
  end

  defp resolution(_width, _height), do: nil

  defp media_profile(codec, resolution, fps, audio_codec) do
    [
      codec || "codec_unknown",
      resolution || "resolution_unknown",
      fps_label(fps),
      "audio=#{audio_codec || "none"}"
    ]
    |> Enum.join(" ")
  end

  defp fps_label(fps) when is_float(fps), do: "fps=#{:erlang.float_to_binary(fps, decimals: 2)}"
  defp fps_label(fps) when is_integer(fps), do: "fps=#{fps}"
  defp fps_label(_fps), do: "fps=unknown"

  defp stage_name("pipeline", _name, module), do: "pipeline:" <> (module || "unknown")
  defp stage_name(type, name, module), do: "#{type}:#{name || module || "unknown"}"

  defp get_state(pid) when is_pid(pid) do
    :sys.get_state(pid, @state_get_timeout_ms)
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp get_state(_pid), do: nil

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

  defp group_metadata(:camera, group_items) do
    case Enum.find(group_items, &Map.has_key?(&1, :camera)) do
      nil ->
        %{}

      item ->
        Map.take(item, [
          :sourceKind,
          :audioMode,
          :rtmpPush,
          :videoCodec,
          :videoWidth,
          :videoHeight,
          :resolution,
          :videoFps,
          :videoFpsLabel,
          :audioCodec,
          :bitRate,
          :ffprobeError,
          :mediaProfile
        ])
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

  defp atom_to_string(value) when is_atom(value), do: Atom.to_string(value)
  defp atom_to_string(value), do: value

  defp module_to_string(module) when is_atom(module), do: Atom.to_string(module)
  defp module_to_string(value) when is_binary(value), do: value
  defp module_to_string(nil), do: nil
  defp module_to_string(value), do: inspect(value)

  defp component_name({:parser, _ref}), do: "parser"
  defp component_name({:depayloader, _ref}), do: "depayloader"
  defp component_name({:rtmp_h264_parser, _ref}), do: "rtmp_h264_parser"
  defp component_name({:aac_parser, _track}), do: "aac_parser"
  defp component_name({:rtmp_tee, _track}), do: "rtmp_tee"
  defp component_name({:cmaf_muxer, _track}), do: "cmaf_muxer"
  defp component_name(nil), do: nil
  defp component_name(value) when is_binary(value), do: value
  defp component_name(value) when is_atom(value), do: Atom.to_string(value)
  defp component_name(value), do: inspect(value)

  defp utility_name({Membrane.Core.SubprocessSupervisor, name}),
    do: "supervisor:" <> component_name(name)

  defp utility_name(module) when is_atom(module), do: module_to_string(module)
  defp utility_name(value), do: component_name(value)
end
