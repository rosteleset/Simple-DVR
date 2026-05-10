defmodule SesameDvr.Storage.VolumeManagerTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.Storage.VolumeManager

  test "lists writable candidates in configured order" do
    config =
      config(
        [
          %Volume{id: "a", root: "/mnt/a"},
          %Volume{id: "b", root: "/mnt/b"},
          %Volume{id: "c", root: "/mnt/c"}
        ],
        %WritePolicy{type: "round_robin"}
      )

    snapshot = snapshot([status("a", true), status("b", false), status("c", true)])

    assert [
             {%Volume{id: "a"}, %{writable: true}},
             {%Volume{id: "c"}, %{writable: true}}
           ] = VolumeManager.writable_candidates(config, snapshot)
  end

  test "single policy falls back when configured volume is not writable" do
    config =
      config(
        [
          %Volume{id: "a", root: "/mnt/a"},
          %Volume{id: "b", root: "/mnt/b"}
        ],
        %WritePolicy{type: "single", volume_id: "a", fallback: "least_used"}
      )

    snapshot =
      snapshot([
        status("a", false, used_percent: 5, free_bytes: 900),
        status("b", true, used_percent: 20, free_bytes: 500)
      ])

    assert {{:ok, %Volume{id: "b"}, %{id: "b"}}, %{global: "b"}} =
             VolumeManager.pick_volume(config, snapshot)
  end

  test "weighted round-robin keeps independent cursors per camera" do
    config =
      config(
        [
          %Volume{id: "a", root: "/mnt/a", weight: 2},
          %Volume{id: "b", root: "/mnt/b", weight: 1}
        ],
        %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      )

    snapshot = snapshot([status("a", true), status("b", true)])

    assert {{:ok, %Volume{id: "a"}, _status}, cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam1")

    assert {{:ok, %Volume{id: "a"}, _status}, cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam1", cursors)

    assert {{:ok, %Volume{id: "b"}, _status}, cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam1", cursors)

    assert {{:ok, %Volume{id: "a"}, _status}, _cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam2", cursors)
  end

  test "returns error when no writable volume is available" do
    config =
      config(
        [%Volume{id: "a", root: "/mnt/a"}],
        %WritePolicy{type: "least_used"}
      )

    assert {{:error, :no_writable_volume}, %{}} =
             VolumeManager.pick_volume(config, snapshot([status("a", false)]))
  end

  defp config(volumes, policy) do
    %Config{
      storage: %Storage{
        mode: "multi_volume",
        volumes: volumes,
        write_policy: policy
      }
    }
  end

  defp snapshot(statuses), do: %{volumes: statuses}

  defp status(id, writable, opts \\ []) do
    %{
      id: id,
      writable: writable,
      usedPercent: Keyword.get(opts, :used_percent, 50),
      freeBytes: Keyword.get(opts, :free_bytes, 100)
    }
  end
end
