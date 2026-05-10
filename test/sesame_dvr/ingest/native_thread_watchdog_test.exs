defmodule SesameDvr.Ingest.NativeThreadWatchdogTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Ingest.NativeThreadWatchdog

  test "waits for grace period before stopping orphan native thread" do
    parent = self()
    threads = [%{nativeThreadId: 101, cameraName: "cam1", nativeThreadName: "dvr:cam1"}]

    opts = [
      threads_fun: fn -> threads end,
      expected_thread_ids_fun: fn -> MapSet.new() end,
      stop_fun: fn native_thread_id ->
        send(parent, {:stop, native_thread_id})
        :ok
      end,
      log_fun: fn level, message, metadata ->
        send(parent, {:log, level, message, metadata})
        :ok
      end,
      orphan_grace_ms: 1_000,
      stop_retry_ms: 1_000,
      escalation_ms: 10_000
    ]

    state = NativeThreadWatchdog.check_once(%{}, Keyword.put(opts, :now_ms, 0))
    assert state.orphans[101].stopAttempts == 0
    refute_receive {:stop, _native_thread_id}

    state = NativeThreadWatchdog.check_once(state, Keyword.put(opts, :now_ms, 1_100))
    assert state.orphans[101].stopAttempts == 1
    assert_receive {:stop, 101}
    assert_receive {:log, :warning, message, metadata}
    assert message =~ "cooperative stop requested"
    assert metadata.event == "orphan_native_ffmpeg_thread_stop_requested"
    assert metadata.nativeThreadId == 101
  end

  test "does not stop registered native thread while runtime state still expects it" do
    parent = self()
    threads = [%{nativeThreadId: 101, cameraName: "cam1", nativeThreadName: "dvr:cam1"}]

    opts = [
      threads_fun: fn -> threads end,
      expected_thread_ids_fun: fn -> MapSet.new([101]) end,
      stop_fun: fn native_thread_id ->
        send(parent, {:stop, native_thread_id})
        :ok
      end,
      log_fun: fn level, message, metadata ->
        send(parent, {:log, level, message, metadata})
        :ok
      end,
      orphan_grace_ms: 1_000
    ]

    state = NativeThreadWatchdog.check_once(%{}, Keyword.put(opts, :now_ms, 2_000))
    assert state.orphans == %{}
    refute_receive {:stop, _native_thread_id}
    refute_receive {:log, _level, _message, _metadata}
  end

  test "logs escalation and recovery for a stopped orphan thread" do
    parent = self()
    threads = [%{nativeThreadId: 101, cameraName: "cam1", nativeThreadName: "dvr:cam1"}]

    opts = [
      threads_fun: fn -> threads end,
      expected_thread_ids_fun: fn -> MapSet.new() end,
      stop_fun: fn native_thread_id ->
        send(parent, {:stop, native_thread_id})
        :ok
      end,
      log_fun: fn level, message, metadata ->
        send(parent, {:log, level, message, metadata})
        :ok
      end,
      orphan_grace_ms: 0,
      stop_retry_ms: 1_000,
      escalation_ms: 2_000
    ]

    state = NativeThreadWatchdog.check_once(%{}, Keyword.put(opts, :now_ms, 0))
    assert_receive {:stop, 101}
    assert_receive {:log, :warning, _message, _metadata}

    state = NativeThreadWatchdog.check_once(state, Keyword.put(opts, :now_ms, 2_100))
    assert state.orphans[101].escalated == true
    assert_receive {:stop, 101}
    assert_receive {:log, :error, message, metadata}
    assert message =~ "still running"
    assert metadata.event == "orphan_native_ffmpeg_thread_still_running"

    opts = Keyword.put(opts, :threads_fun, fn -> [] end)
    state = NativeThreadWatchdog.check_once(state, Keyword.put(opts, :now_ms, 3_000))
    assert state.orphans == %{}
    assert_receive {:log, :info, message, metadata}
    assert message =~ "exited after watchdog stop"
    assert metadata.event == "orphan_native_ffmpeg_thread_exited"
  end
end
