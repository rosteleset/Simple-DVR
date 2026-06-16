defmodule SesameDvr.EventLogStoreTest do
  use ExUnit.Case, async: false

  alias SesameDvr.EventLogStore
  alias SesameDvr.FallbackJournal

  setup do
    EventLogStore.clear()
    :ok
  end

  test "stores bounded global events in chronological order" do
    EventLogStore.append(:info, "first event", %{source: "test", camera: "cam1"})
    EventLogStore.append(:warning, "second event", %{source: "test"})

    assert [
             %{level: "info", message: "first event", source: "test", camera: "cam1"},
             %{level: "warning", message: "second event", source: "test"}
           ] = EventLogStore.list(10)
  end

  test "normalizes invalid limits" do
    EventLogStore.append(:info, "sample event")

    assert [%{message: "sample event"}] = EventLogStore.list("bad")
  end

  test "runtime toggle disables appends and reads" do
    previous = Application.fetch_env(:sesame_dvr, :event_log_store_enabled)
    Application.put_env(:sesame_dvr, :event_log_store_enabled, false)

    on_exit(fn ->
      restore_app_env(:event_log_store_enabled, previous)
      EventLogStore.clear()
    end)

    EventLogStore.append(:info, "disabled event")

    assert [] = EventLogStore.list(10)
    assert %{entries: []} = :sys.get_state(EventLogStore)
  end

  test "throttles repeated events by key" do
    EventLogStore.append_throttled(
      :warning,
      "fallback once",
      %{source: "test"},
      {:fallback, :a},
      60_000
    )

    EventLogStore.append_throttled(
      :warning,
      "fallback twice",
      %{source: "test"},
      {:fallback, :a},
      60_000
    )

    EventLogStore.append_throttled(
      :warning,
      "fallback other",
      %{source: "test"},
      {:fallback, :b},
      60_000
    )

    assert [
             %{message: "fallback once", source: "test"},
             %{message: "fallback other", source: "test"}
           ] = EventLogStore.list(10)
  end

  test "fallback journal captures lightweight process snapshots" do
    snapshot = FallbackJournal.process_snapshot(self())

    assert snapshot.alive == true
    assert snapshot.pid == inspect(self())
    assert is_integer(snapshot.messageQueueLen)
    assert is_integer(snapshot.memoryBytes)
    assert is_integer(snapshot.reductions)
    assert is_binary(snapshot.currentFunction)
    assert is_binary(snapshot.status)

    assert FallbackJournal.process_snapshot(nil) == %{alive: false}
  end

  test "bounds stored events by byte size" do
    message = String.duplicate("x", 4_000)

    for index <- 1..1_000 do
      EventLogStore.append(:info, "#{index}:#{message}")
    end

    %{entries: entries, bytes: bytes} = :sys.get_state(EventLogStore)

    assert length(entries) < 700
    assert bytes <= 2_000_000
  end

  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
end
