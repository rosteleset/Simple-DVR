defmodule SesameDvr.Debug.TraceRegistry do
  @moduledoc false

  use GenServer

  @enabled_key {__MODULE__, :enabled}
  @default_max_traces 256
  @default_max_events_per_trace 128
  @default_trace_ttl_ms 6 * 60 * 60 * 1_000
  @default_max_mailbox 10_000
  @drop_stats_table __MODULE__.DropStats
  @drop_stats_key :global
  @valid_capture_kinds MapSet.new([:segment, :delete_file, :delete_dir, :delete_any])

  alias SesameDvr.RuntimeEnv

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  def enabled? do
    SesameDvr.debug_enabled?() and :persistent_term.get(@enabled_key, false)
  end

  def snapshot(timeout \\ 1_000) do
    call(:snapshot, timeout, not_running_snapshot(), timeout_snapshot())
  end

  def capture_next(kind, opts \\ []) do
    with :ok <- ensure_debug_enabled(),
         :ok <- ensure_not_overloaded() do
      call({:capture_next, kind, opts}, 1_000, {:error, :not_running}, {:error, :timeout})
    end
  end

  def add_manual(object, opts \\ []) when is_map(object) do
    with :ok <- ensure_debug_enabled(),
         :ok <- ensure_not_overloaded() do
      call({:add_manual, object, opts}, 1_000, {:error, :not_running}, {:error, :timeout})
    end
  end

  def delete(trace_id) when is_binary(trace_id) do
    with :ok <- ensure_debug_enabled(),
         :ok <- ensure_not_overloaded() do
      call({:delete, trace_id}, 1_000, {:error, :not_running}, {:error, :timeout})
    end
  end

  def clear do
    case Process.whereis(__MODULE__) do
      nil ->
        {:error, :not_running}

      pid ->
        if overloaded?(pid) do
          # A clogged registry cannot process a trailing clear call. Restarting
          # the supervised GenServer is the recovery path that drops the mailbox.
          Process.exit(pid, :kill)
          reset_drop_stats()
          :ok
        else
          call(:clear, 1_000, {:error, :not_running}, {:error, :timeout})
        end
    end
  end

  def capture_or_event(kind, object, stage, attrs \\ %{}) do
    if enabled?() do
      cast({:capture_or_event, kind, object, stage, attrs})
    else
      :ok
    end
  end

  def event_for_path(path, stage, attrs \\ %{})

  def event_for_path(path, stage, attrs) when is_binary(path) do
    if enabled?() do
      cast({:event_for_path, path, stage, attrs})
    else
      :ok
    end
  end

  def event_for_path(_path, _stage, _attrs), do: :ok

  def event_for_object(object, stage, attrs \\ %{})

  def event_for_object(%{} = object, stage, attrs) do
    if enabled?() do
      cast({:event_for_object, object, stage, attrs})
    else
      :ok
    end
  end

  def event_for_object(_object, _stage, _attrs), do: :ok

  def event_for_archive_registrations(registrations, stage, attrs \\ %{})

  def event_for_archive_registrations(registrations, stage, attrs) when is_list(registrations) do
    if enabled?() do
      cast({:archive_registrations_event, registrations, stage, attrs})
    else
      :ok
    end
  end

  def event_for_archive_registrations(_registrations, _stage, _attrs), do: :ok

  @impl true
  def init(opts) do
    state = %{
      max_traces: option_int(opts, :max_traces, @default_max_traces, 1),
      max_events_per_trace:
        option_int(opts, :max_events_per_trace, @default_max_events_per_trace, 1),
      trace_ttl_ms: option_int(opts, :trace_ttl_ms, @default_trace_ttl_ms, 1),
      traces: %{},
      trace_order: [],
      path_index: %{},
      key_index: %{},
      capture_rules: [],
      counters: %{
        created: 0,
        events: 0,
        captured: 0,
        manual: 0,
        dropped: 0,
        pruned: 0
      }
    }

    publish_enabled(state)
    {:ok, state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    now_ms = now_ms()
    state = prune_state(state, now_ms)
    {:reply, snapshot_from_state(state, now_ms), state}
  end

  def handle_call({:capture_next, kind, opts}, _from, state) do
    now_ms = now_ms()

    case normalize_capture_kind(kind) do
      {:ok, kind} ->
        count = option_int(opts, :count, option_int(opts, "count", 1, 1), 1)
        probability = option_float(opts, :probability, option_float(opts, "probability", 1.0))
        probability = min(max(probability, 0.0), 1.0)

        rule = %{
          id: new_id("cap"),
          kind: kind,
          remaining: count,
          probability: probability,
          createdAtMs: now_ms
        }

        state = %{state | capture_rules: state.capture_rules ++ [rule]} |> publish_enabled()
        {:reply, {:ok, json_safe(rule)}, state}

      {:error, reason} ->
        {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:add_manual, object, opts}, _from, state) do
    now_ms = now_ms()
    kind = normalize_kind(Map.get(object, "type") || Map.get(object, :type) || :manual)

    {state, trace} =
      create_trace(
        state,
        kind,
        object,
        :manual_added,
        Keyword.get(opts, :attrs, %{}),
        now_ms,
        source: :manual
      )

    state =
      state
      |> update_in([:counters, :manual], &(&1 + 1))
      |> prune_state(now_ms)
      |> publish_enabled()

    {:reply, {:ok, snapshot_trace(trace)}, state}
  end

  def handle_call({:delete, trace_id}, _from, state) do
    state =
      state
      |> delete_trace(trace_id)
      |> publish_enabled()

    {:reply, :ok, state}
  end

  def handle_call(:clear, _from, state) do
    reset_drop_stats()

    state =
      %{state | traces: %{}, trace_order: [], path_index: %{}, key_index: %{}, capture_rules: []}
      |> publish_enabled()

    {:reply, :ok, state}
  end

  @impl true
  def handle_cast({:capture_or_event, kind, object, stage, attrs}, state) do
    if SesameDvr.debug_enabled?() do
      now_ms = now_ms()
      kind = normalize_kind(kind)
      object = normalize_object(object)

      state =
        state
        |> record_event_for_object(object, stage, attrs, now_ms)
        |> maybe_capture_object(kind, object, stage, attrs, now_ms)
        |> prune_state(now_ms)
        |> publish_enabled()

      {:noreply, state}
    else
      {:noreply, publish_enabled(state)}
    end
  end

  def handle_cast({:event_for_path, path, stage, attrs}, state) do
    if SesameDvr.debug_enabled?() do
      now_ms = now_ms()
      object = %{path: path}

      state =
        state
        |> record_event_for_object(object, stage, attrs, now_ms)
        |> prune_state(now_ms)
        |> publish_enabled()

      {:noreply, state}
    else
      {:noreply, publish_enabled(state)}
    end
  end

  def handle_cast({:event_for_object, object, stage, attrs}, state) do
    if SesameDvr.debug_enabled?() do
      now_ms = now_ms()
      object = normalize_object(object)

      state =
        state
        |> record_event_for_object(object, stage, attrs, now_ms)
        |> prune_state(now_ms)
        |> publish_enabled()

      {:noreply, state}
    else
      {:noreply, publish_enabled(state)}
    end
  end

  def handle_cast({:archive_registrations_event, registrations, stage, attrs}, state) do
    if SesameDvr.debug_enabled?() do
      now_ms = now_ms()

      state =
        Enum.reduce(registrations, state, fn registration, state ->
          object =
            registration
            |> archive_registration_object()
            |> normalize_object()

          record_event_for_object(state, object, stage, attrs, now_ms)
        end)
        |> prune_state(now_ms)
        |> publish_enabled()

      {:noreply, state}
    else
      {:noreply, publish_enabled(state)}
    end
  end

  defp call(message, timeout, fallback, timeout_fallback) do
    case Process.whereis(__MODULE__) do
      nil ->
        fallback

      pid ->
        GenServer.call(pid, message, timeout)
    end
  catch
    :exit, {:timeout, _call} -> timeout_fallback
    :exit, _reason -> fallback
  end

  defp cast(message) do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      pid ->
        if overloaded?(pid) do
          record_drop(:mailbox_overflow, message_queue_len(pid))
          :ok
        else
          GenServer.cast(pid, message)
        end
    end
  end

  defp ensure_not_overloaded do
    case Process.whereis(__MODULE__) do
      nil ->
        :ok

      pid ->
        if overloaded?(pid) do
          {:error, {:overloaded, message_queue_len(pid)}}
        else
          :ok
        end
    end
  end

  defp ensure_debug_enabled do
    if SesameDvr.debug_enabled?(), do: :ok, else: {:error, :debug_disabled}
  end

  defp overloaded?(pid) when is_pid(pid) do
    max_mailbox = trace_registry_max_mailbox()

    max_mailbox > 0 and
      case message_queue_len(pid) do
        queue_len when is_integer(queue_len) -> queue_len >= max_mailbox
        _other -> false
      end
  end

  defp message_queue_len(pid) when is_pid(pid) do
    case Process.info(pid, :message_queue_len) do
      {:message_queue_len, queue_len} -> queue_len
      _other -> nil
    end
  end

  defp self_message_queue_len do
    case Process.info(self(), :message_queue_len) do
      {:message_queue_len, queue_len} -> queue_len
      _other -> nil
    end
  end

  defp trace_registry_max_mailbox do
    RuntimeEnv.app_env_int(:trace_registry_max_mailbox, @default_max_mailbox, 0)
  end

  defp record_drop(reason, queue_len) do
    table = ensure_drop_stats_table()
    now_ms = now_ms()

    stats =
      drop_stats()
      |> Map.update(:dropped, 1, &(&1 + 1))
      |> Map.update(:overloadDropped, 1, &(&1 + 1))
      |> Map.put(:lastReason, reason)
      |> Map.put(:lastQueueLen, queue_len)
      |> Map.put(:lastDroppedAtMs, now_ms)

    :ets.insert(table, {@drop_stats_key, stats})
    :ok
  end

  defp drop_stats do
    table = ensure_drop_stats_table()

    case :ets.lookup(table, @drop_stats_key) do
      [{@drop_stats_key, stats}] when is_map(stats) -> stats
      _other -> default_drop_stats()
    end
  end

  defp reset_drop_stats do
    :ets.insert(ensure_drop_stats_table(), {@drop_stats_key, default_drop_stats()})
    :persistent_term.put(@enabled_key, false)
    :ok
  end

  defp ensure_drop_stats_table do
    case :ets.whereis(@drop_stats_table) do
      :undefined ->
        try do
          :ets.new(@drop_stats_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> @drop_stats_table
        end

      _tid ->
        @drop_stats_table
    end
  end

  defp default_drop_stats do
    %{dropped: 0, overloadDropped: 0, lastReason: nil, lastQueueLen: nil, lastDroppedAtMs: nil}
  end

  defp record_event_for_object(state, object, stage, attrs, now_ms) do
    ids = trace_ids_for_object(state, object)

    Enum.reduce(ids, state, fn trace_id, state ->
      add_trace_event(state, trace_id, stage, attrs, now_ms)
    end)
  end

  defp maybe_capture_object(state, kind, object, stage, attrs, now_ms) do
    case take_capture_rule(state.capture_rules, kind) do
      {:none, rules} ->
        %{state | capture_rules: rules}

      {{rule, rules}, capture?} ->
        state = %{state | capture_rules: rules}

        if capture? do
          {state, _trace} =
            create_trace(state, kind, object, stage, attrs, now_ms,
              source: :capture_next,
              captureRuleId: rule.id
            )

          state
          |> update_in([:counters, :captured], &(&1 + 1))
        else
          state
        end
    end
  end

  defp take_capture_rule([], _kind), do: {:none, []}

  defp take_capture_rule([rule | rest], kind) do
    cond do
      not capture_rule_matches?(rule, kind) ->
        case take_capture_rule(rest, kind) do
          {:none, rules} -> {:none, [rule | rules]}
          {{matched, rules}, capture?} -> {{matched, [rule | rules]}, capture?}
        end

      not sample_rule?(rule) ->
        {{rule, [rule | rest]}, false}

      true ->
        remaining = max(Map.get(rule, :remaining, 1) - 1, 0)
        rules = if remaining > 0, do: [%{rule | remaining: remaining} | rest], else: rest
        {{rule, rules}, true}
    end
  end

  defp capture_rule_matches?(%{kind: :delete_any}, kind), do: kind in [:delete_file, :delete_dir]
  defp capture_rule_matches?(%{kind: kind}, kind), do: true
  defp capture_rule_matches?(_rule, _kind), do: false

  defp sample_rule?(%{probability: probability})
       when is_number(probability) and probability < 1.0 do
    :rand.uniform() <= probability
  end

  defp sample_rule?(_rule), do: true

  defp create_trace(state, kind, object, stage, attrs, now_ms, opts) do
    id = new_id("trc")

    trace = %{
      id: id,
      type: kind_name(kind),
      source: opts |> Keyword.get(:source, :system) |> kind_name(),
      status: "active",
      object: json_safe(object),
      createdAtMs: now_ms,
      updatedAtMs: now_ms,
      events: [],
      paths: object_paths(object),
      keys: object_keys(object)
    }

    trace =
      trace
      |> add_event_to_trace(stage, Map.merge(Map.new(opts), attrs || %{}), now_ms, state)

    state =
      state
      |> put_trace(trace)
      |> update_in([:counters, :created], &(&1 + 1))

    {state, trace}
  end

  defp put_trace(state, trace) do
    state =
      if Map.has_key?(state.traces, trace.id) do
        state
      else
        %{state | trace_order: state.trace_order ++ [trace.id]}
      end

    %{state | traces: Map.put(state.traces, trace.id, trace)}
    |> rebuild_indexes()
  end

  defp add_trace_event(state, trace_id, stage, attrs, now_ms) do
    case Map.fetch(state.traces, trace_id) do
      {:ok, trace} ->
        trace = add_event_to_trace(trace, stage, attrs, now_ms, state)

        %{state | traces: Map.put(state.traces, trace_id, trace)}
        |> update_in([:counters, :events], &(&1 + 1))

      :error ->
        state
    end
  end

  defp add_event_to_trace(trace, stage, attrs, now_ms, state) do
    stage = stage_name(stage)

    event = %{
      atMs: now_ms,
      stage: stage,
      attrs: json_safe(attrs || %{})
    }

    events =
      [event | Map.get(trace, :events, [])]
      |> Enum.take(state.max_events_per_trace)

    status =
      cond do
        stage == "delete_queue_deleted" ->
          "completed"

        String.ends_with?(stage, "_failed") ->
          "error"

        true ->
          Map.get(trace, :status, "active")
      end

    %{trace | events: events, updatedAtMs: now_ms, status: status}
  end

  defp trace_ids_for_object(state, object) do
    path_ids =
      object
      |> object_paths()
      |> Enum.flat_map(fn path ->
        state.path_index
        |> Map.get(path, MapSet.new())
        |> MapSet.to_list()
      end)

    key_ids =
      object
      |> object_keys()
      |> Enum.flat_map(fn key ->
        state.key_index
        |> Map.get(key, MapSet.new())
        |> MapSet.to_list()
      end)

    (path_ids ++ key_ids)
    |> Enum.uniq()
  end

  defp delete_trace(state, trace_id) do
    %{
      state
      | traces: Map.delete(state.traces, trace_id),
        trace_order: Enum.reject(state.trace_order, &(&1 == trace_id))
    }
    |> rebuild_indexes()
  end

  defp prune_state(state, now_ms) do
    cutoff_ms = now_ms - state.trace_ttl_ms

    kept_order =
      state.trace_order
      |> Enum.filter(fn id ->
        case Map.get(state.traces, id) do
          %{updatedAtMs: updated_at_ms} when is_integer(updated_at_ms) ->
            updated_at_ms >= cutoff_ms

          _other ->
            false
        end
      end)
      |> drop_excess_ids(state.max_traces)

    pruned_count = max(length(state.trace_order) - length(kept_order), 0)
    traces = Map.take(state.traces, kept_order)

    %{
      state
      | traces: traces,
        trace_order: kept_order,
        counters: Map.update!(state.counters, :pruned, &(&1 + pruned_count))
    }
    |> rebuild_indexes()
  end

  defp drop_excess_ids(ids, max_count) when length(ids) > max_count do
    Enum.drop(ids, length(ids) - max_count)
  end

  defp drop_excess_ids(ids, _max_count), do: ids

  defp rebuild_indexes(state) do
    path_index =
      Enum.reduce(state.traces, %{}, fn {trace_id, trace}, acc ->
        trace
        |> Map.get(:paths, [])
        |> Enum.reduce(acc, fn path, acc ->
          Map.update(acc, path, MapSet.new([trace_id]), &MapSet.put(&1, trace_id))
        end)
      end)

    key_index =
      Enum.reduce(state.traces, %{}, fn {trace_id, trace}, acc ->
        trace
        |> Map.get(:keys, [])
        |> Enum.reduce(acc, fn key, acc ->
          Map.update(acc, key, MapSet.new([trace_id]), &MapSet.put(&1, trace_id))
        end)
      end)

    %{state | path_index: path_index, key_index: key_index}
  end

  defp snapshot_from_state(state, now_ms) do
    drop_stats = drop_stats()

    %{
      status: "ok",
      enabled: enabled?(),
      debugEnabled: SesameDvr.debug_enabled?(),
      traces: Enum.map(state.trace_order, &snapshot_trace(Map.fetch!(state.traces, &1))),
      traceCount: map_size(state.traces),
      pathCount: map_size(state.path_index),
      keyCount: map_size(state.key_index),
      pendingCaptureRules: Enum.map(state.capture_rules, &json_safe/1),
      maxTraces: state.max_traces,
      maxEventsPerTrace: state.max_events_per_trace,
      traceTtlMs: state.trace_ttl_ms,
      maxMailbox: trace_registry_max_mailbox(),
      messageQueueLen: self_message_queue_len(),
      dropStats: drop_stats,
      counters:
        state.counters
        |> Map.put(:overloadDropped, Map.get(drop_stats, :overloadDropped, 0))
        |> Map.put(:externalDropped, Map.get(drop_stats, :dropped, 0)),
      nowMs: now_ms
    }
  end

  defp snapshot_trace(trace) do
    trace
    |> Map.update(:events, [], &Enum.reverse/1)
    |> json_safe()
  end

  defp not_running_snapshot do
    drop_stats = drop_stats()

    %{
      status: "not_running",
      enabled: false,
      traces: [],
      traceCount: 0,
      pendingCaptureRules: [],
      maxMailbox: trace_registry_max_mailbox(),
      messageQueueLen: nil,
      dropStats: drop_stats,
      counters: %{externalDropped: Map.get(drop_stats, :dropped, 0)}
    }
  end

  defp timeout_snapshot do
    pid = Process.whereis(__MODULE__)
    queue_len = if is_pid(pid), do: message_queue_len(pid), else: nil
    drop_stats = drop_stats()

    %{
      status: "timeout",
      enabled: enabled?(),
      debugEnabled: SesameDvr.debug_enabled?(),
      traces: [],
      traceCount: 0,
      pendingCaptureRules: [],
      maxMailbox: trace_registry_max_mailbox(),
      messageQueueLen: queue_len,
      dropStats: drop_stats,
      counters: %{externalDropped: Map.get(drop_stats, :dropped, 0)},
      error: "trace_registry_call_timeout"
    }
  end

  defp publish_enabled(state) do
    :persistent_term.put(@enabled_key, SesameDvr.debug_enabled?() and enabled_state?(state))
    state
  end

  defp enabled_state?(state) do
    map_size(state.traces) > 0 or state.capture_rules != []
  end

  defp archive_registration_object({target, _opts}), do: archive_registration_object(target)

  defp archive_registration_object(%{} = target) do
    %{
      path: map_get(target, :segment_path) || map_get(target, :path),
      camera: map_get(target, :camera),
      volumeId: map_get(target, :volume_id),
      hourKey: map_get(target, :hour_key),
      hourPath: map_get(target, :hour_path),
      relative: map_get(target, :relative),
      unixMs: map_get(target, :unix_ms),
      layout: map_get(target, :layout)
    }
    |> drop_nil_values()
  end

  defp archive_registration_object(_registration), do: %{}

  defp normalize_object(%{} = object), do: object
  defp normalize_object(object) when is_binary(object), do: %{path: object}
  defp normalize_object(object), do: %{value: inspect_limited(object)}

  defp object_paths(%{} = object) do
    [
      map_get(object, :path),
      map_get(object, :segmentPath),
      map_get(object, :segment_path),
      map_get(object, :finalPath),
      map_get(object, :final_path),
      map_get(object, :tmpPath),
      map_get(object, :tmp_path)
    ]
    |> Enum.filter(&is_binary/1)
    |> Enum.map(&Path.expand/1)
    |> Enum.uniq()
  end

  defp object_paths(_object), do: []

  defp object_keys(%{} = object) do
    volume_id = map_get(object, :volumeId) || map_get(object, :volume_id)
    camera = map_get(object, :camera)
    hour_key = map_get(object, :hourKey) || map_get(object, :hour_key)

    [
      logical_key(:volume_camera_hour, [volume_id, camera, hour_key]),
      logical_key(:volume_camera, [volume_id, camera])
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
  end

  defp object_keys(_object), do: []

  defp logical_key(kind, parts) do
    if Enum.all?(parts, &is_binary/1) do
      List.to_tuple([kind | parts])
    end
  end

  defp normalize_capture_kind(kind) do
    kind = normalize_kind(kind)

    if MapSet.member?(@valid_capture_kinds, kind) do
      {:ok, kind}
    else
      {:error, :invalid_trace_kind}
    end
  end

  defp normalize_kind(kind) when is_atom(kind), do: kind

  defp normalize_kind(kind) when is_binary(kind) do
    case kind |> String.trim() |> String.replace("-", "_") |> Macro.underscore() do
      "segment" -> :segment
      "delete_file" -> :delete_file
      "file" -> :delete_file
      "delete_dir" -> :delete_dir
      "dir" -> :delete_dir
      "directory" -> :delete_dir
      "delete_any" -> :delete_any
      "delete" -> :delete_any
      "manual" -> :manual
      "" -> :unknown
      _other -> :manual
    end
  end

  defp normalize_kind(_kind), do: :unknown

  defp kind_name(kind) when is_atom(kind), do: Atom.to_string(kind)
  defp kind_name(kind) when is_binary(kind), do: kind
  defp kind_name(kind), do: inspect_limited(kind)

  defp stage_name(stage), do: kind_name(stage)

  defp map_get(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp drop_nil_values(map) do
    map
    |> Enum.reject(fn {_key, value} -> is_nil(value) end)
    |> Map.new()
  end

  defp json_safe(value) when is_map(value) do
    value
    |> Enum.map(fn {key, value} -> {json_key(key), json_safe(value)} end)
    |> Map.new()
  end

  defp json_safe(value) when is_list(value), do: Enum.map(value, &json_safe/1)

  defp json_safe(value) when is_tuple(value), do: inspect_limited(value)

  defp json_safe(value) when is_atom(value), do: Atom.to_string(value)

  defp json_safe(value) when is_binary(value) do
    if byte_size(value) > 1_000 do
      String.slice(value, 0, 1_000) <> "...<truncated>"
    else
      value
    end
  end

  defp json_safe(value) when is_number(value) or is_boolean(value) or is_nil(value), do: value
  defp json_safe(value), do: inspect_limited(value)

  defp json_key(key) when is_atom(key), do: key
  defp json_key(key) when is_binary(key), do: key
  defp json_key(key), do: inspect_limited(key)

  defp inspect_limited(value) do
    value
    |> inspect(limit: 20, printable_limit: 1_000)
    |> String.slice(0, 1_000)
  end

  defp option_int(opts, key, default, min_value) when is_list(opts) do
    opts
    |> list_option(key, default)
    |> normalize_int(default, min_value)
  end

  defp option_int(opts, key, default, min_value) when is_map(opts) do
    opts
    |> Map.get(key, Map.get(opts, to_string(key), default))
    |> normalize_int(default, min_value)
  end

  defp option_int(_opts, _key, default, _min_value), do: default

  defp option_float(opts, key, default) when is_list(opts) do
    opts
    |> list_option(key, default)
    |> normalize_float(default)
  end

  defp option_float(opts, key, default) when is_map(opts) do
    opts
    |> Map.get(key, Map.get(opts, to_string(key), default))
    |> normalize_float(default)
  end

  defp option_float(_opts, _key, default), do: default

  defp list_option(opts, key, default) when is_atom(key), do: Keyword.get(opts, key, default)

  defp list_option(opts, key, default) when is_binary(key) do
    atom_key =
      try do
        String.to_existing_atom(key)
      rescue
        ArgumentError -> nil
      end

    cond do
      atom_key && Keyword.has_key?(opts, atom_key) -> Keyword.get(opts, atom_key)
      true -> default
    end
  end

  defp list_option(_opts, _key, default), do: default

  defp normalize_int(value, _default, min_value) when is_integer(value), do: max(value, min_value)

  defp normalize_int(value, default, min_value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> max(int, min_value)
      _other -> default
    end
  end

  defp normalize_int(_value, default, _min_value), do: default

  defp normalize_float(value, _default) when is_float(value), do: value
  defp normalize_float(value, _default) when is_integer(value), do: value / 1

  defp normalize_float(value, default) when is_binary(value) do
    case Float.parse(value) do
      {float, ""} -> float
      _other -> default
    end
  end

  defp normalize_float(_value, default), do: default

  defp new_id(prefix) do
    "#{prefix}-" <> Base.url_encode64(:crypto.strong_rand_bytes(9), padding: false)
  end

  defp now_ms, do: System.system_time(:millisecond)
end
