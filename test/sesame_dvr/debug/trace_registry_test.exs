defmodule SesameDvr.Debug.TraceRegistryTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Debug.TraceRegistry

  setup do
    old_debug_enabled = Application.get_env(:sesame_dvr, :debug_enabled)
    old_max_mailbox = Application.get_env(:sesame_dvr, :trace_registry_max_mailbox)
    Application.put_env(:sesame_dvr, :debug_enabled, true)

    ensure_trace_registry_started()
    TraceRegistry.clear()

    on_exit(fn ->
      restore_app_env(:debug_enabled, old_debug_enabled)
      restore_app_env(:trace_registry_max_mailbox, old_max_mailbox)
      ensure_trace_registry_started()
      TraceRegistry.clear()
    end)
  end

  test "manual traces create a trace without crashing the registry" do
    object = %{
      camera: "cam-1",
      volumeId: "hdd01",
      hourKey: "2026/06/14/10",
      path: "/tmp/cam-1/2026/06/14/10/segment.fmp4"
    }

    assert {:ok, trace} = TraceRegistry.add_manual(object)
    assert trace.type == "manual"
    assert trace.source == "manual"
    assert trace.object.camera == "cam-1"
    assert [%{stage: "manual_added"}] = trace.events

    snapshot = TraceRegistry.snapshot()
    assert snapshot.status == "ok"
    assert snapshot.enabled == true
    assert snapshot.traceCount == 1
    assert snapshot.counters.manual == 1
  end

  test "reports timeout and overload instead of pretending the registry is not running" do
    Application.put_env(:sesame_dvr, :trace_registry_max_mailbox, 1)

    assert {:ok, _rule} = TraceRegistry.capture_next(:segment, count: 1)
    pid = Process.whereis(TraceRegistry)
    assert is_pid(pid)

    :sys.suspend(pid)

    try do
      TraceRegistry.event_for_object(%{camera: "cam-1"}, :queued_first)
      TraceRegistry.event_for_object(%{camera: "cam-1"}, :dropped_second)

      assert %{status: "timeout", messageQueueLen: queue_len, maxMailbox: 1} =
               TraceRegistry.snapshot(1)

      assert queue_len >= 1
      assert {:error, {:overloaded, overloaded_queue_len}} = TraceRegistry.capture_next(:segment)
      assert overloaded_queue_len >= 1

      assert :ok = TraceRegistry.clear()
      assert eventually(fn -> restarted?(pid) end)
      assert TraceRegistry.snapshot().status == "ok"
    after
      if Process.alive?(pid) do
        :sys.resume(pid)
      end
    end
  end

  defp restarted?(old_pid) do
    case Process.whereis(TraceRegistry) do
      pid when is_pid(pid) and pid != old_pid -> true
      _other -> false
    end
  end

  defp eventually(fun, attempts \\ 50)

  defp eventually(fun, attempts) when attempts > 0 do
    if fun.() do
      true
    else
      Process.sleep(10)
      eventually(fun, attempts - 1)
    end
  end

  defp eventually(_fun, 0), do: false

  defp ensure_trace_registry_started do
    unless Process.whereis(TraceRegistry) do
      start_supervised!({TraceRegistry, []})
    end
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
