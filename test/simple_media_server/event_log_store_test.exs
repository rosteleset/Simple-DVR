defmodule SimpleMediaServer.EventLogStoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.EventLogStore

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
end
