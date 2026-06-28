defmodule SesameDvr.Previews.SchedulerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Camera
  alias SesameDvr.Previews.Scheduler

  test "limits camera latest lookups per scan and advances cursor" do
    cameras = cameras(5)
    parent = self()

    latest_preview_entry = fn camera ->
      send(parent, {:lookup, camera.name})
      nil
    end

    assert {[], 3,
            %{
              camera_inspected: 2,
              camera_total: 5,
              camera_scan_limited: true,
              camera_candidate_limited: false
            }} =
             Scheduler.preview_candidates_from_latest_for_test(
               cameras,
               %{},
               %{},
               1_000,
               60_000,
               1,
               latest_preview_entry,
               10,
               2
             )

    assert_lookup_messages(["cam2", "cam3"])
  end

  test "checks throttle before expensive latest lookup" do
    cameras = cameras(3)
    parent = self()

    latest_preview_entry = fn camera ->
      send(parent, {:lookup, camera.name})
      nil
    end

    assert {[], 0,
            %{
              camera_inspected: 3,
              camera_total: 3,
              camera_scan_limited: false,
              camera_candidate_limited: false
            }} =
             Scheduler.preview_candidates_from_latest_for_test(
               cameras,
               %{},
               %{"cam1" => 900, "cam2" => 900},
               1_000,
               60_000,
               0,
               latest_preview_entry,
               10,
               10
             )

    assert_lookup_messages(["cam3"])
  end

  defp cameras(count) do
    for index <- 1..count do
      %Camera{name: "cam#{index}", enabled: true}
    end
  end

  defp assert_lookup_messages(expected) do
    actual = collect_lookup_messages([])
    assert Enum.sort(actual) == Enum.sort(expected)
  end

  defp collect_lookup_messages(acc) do
    receive do
      {:lookup, camera_name} -> collect_lookup_messages([camera_name | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end
end
