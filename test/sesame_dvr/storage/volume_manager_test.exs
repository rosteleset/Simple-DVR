defmodule SesameDvr.Storage.VolumeManagerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.Config.Storage
  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Config.Storage.WritePolicy
  alias SesameDvr.EventLogStore
  alias SesameDvr.Storage.CatalogAudit
  alias SesameDvr.Storage.VolumeManager
  alias SesameDvr.Storage.VolumeWriteState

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

  test "camera segment scope rotates volumes independently per camera" do
    config =
      config(
        [
          %Volume{id: "a", root: "/mnt/a"},
          %Volume{id: "b", root: "/mnt/b"}
        ],
        %WritePolicy{type: "round_robin", scope: "camera_segment"}
      )

    snapshot = snapshot([status("a", true), status("b", true)])

    assert {{:ok, %Volume{id: "a"}, _status}, cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam1")

    assert {{:ok, %Volume{id: "b"}, _status}, cursors} =
             VolumeManager.pick_volume(config, snapshot, "cam1", cursors)

    assert {{:ok, %Volume{id: "a"}, _status}, cursors} =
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

  test "recovers missing camera cursor from latest online catalog entry" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a"), weight: 1}
    volume_b = %Volume{id: "b", root: Path.join(root, "b"), weight: 1}

    write_segment(volume_a.root, "cam1", "2026/05/09/12", 1_778_342_400_000)
    write_segment(volume_b.root, "cam1", "2026/05/09/12", 1_778_342_404_000)

    config =
      config(
        [volume_a, volume_b],
        %WritePolicy{type: "weighted_round_robin", scope: "camera"}
      )

    status_snapshot = snapshot([status("a", true), status("b", true)])
    assert %{status: "ok"} = CatalogAudit.audit(config, status_snapshot: status_snapshot)

    cursors = VolumeManager.recover_cursors(config, status_snapshot, "cam1", %{})

    assert %{{:camera, "cam1"} => 1} = cursors

    assert {{:ok, %Volume{id: "a"}, _status}, _cursors} =
             VolumeManager.pick_volume(config, status_snapshot, "cam1", cursors)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "detects volume state transitions between snapshots" do
    previous =
      snapshot([
        status("a", true, state: "writable"),
        status("b", false, online: false, state: "offline", last_error: "missing")
      ])

    current =
      snapshot([
        status("a", false, state: "full", full: true, last_error: "full"),
        status("b", true, online: true, state: "writable", last_error: nil)
      ])

    assert [
             %{id: "a", from: "writable", to: "full", writable: false, full: true},
             %{id: "b", from: "offline", to: "writable", online: true, writable: true}
           ] = VolumeManager.volume_transitions(previous, current)
  end

  test "logs single-policy writer fallback without repeating unchanged fallback" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a"), max_usage_percent: 90}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}
    File.mkdir_p!(volume_a.root)
    File.mkdir_p!(volume_b.root)

    config =
      config(
        [volume_a, volume_b],
        %WritePolicy{type: "single", volume_id: "a", fallback: "least_used"}
      )

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      EventLogStore.clear()
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)
    EventLogStore.clear()

    :sys.replace_state(VolumeManager, fn _state ->
      %{snapshot: nil, cursors: %{}, cursors_loaded?: true, writer_fallbacks: %{}}
    end)

    volume_a_root = volume_a.root
    volume_b_root = volume_b.root

    opts = [
      mountinfo: "",
      df: fn
        ^volume_a_root ->
          {:ok, %{availableBytes: 50, usedBytes: 950, totalBytes: 1_000, usedPercent: 95}}

        ^volume_b_root ->
          {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
      end
    ]

    assert {:ok, %Volume{id: "b"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    wait_for_event("archive_writer_volume_fallback")

    assert [
             %{
               event: "archive_writer_volume_fallback",
               requestedVolumeId: "a",
               requestedState: "full",
               selectedVolumeId: "b"
             }
           ] = matching_events("archive_writer_volume_fallback")

    assert {:ok, %Volume{id: "b"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    Process.sleep(20)
    assert length(matching_events("archive_writer_volume_fallback")) == 1
  end

  test "select_volume reuses fresh status snapshot for writer path" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    File.mkdir_p!(volume_a.root)

    config = config([volume_a], %WritePolicy{type: "single", volume_id: "a"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    :sys.replace_state(VolumeManager, fn _state ->
      %{snapshot: nil, cursors: %{}, cursors_loaded?: true, writer_fallbacks: %{}}
    end)

    parent = self()
    volume_a_root = volume_a.root

    opts = [
      snapshot_ttl_ms: 60_000,
      mountinfo: "",
      df: fn ^volume_a_root ->
        send(parent, :df_called)
        {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
      end
    ]

    assert {:ok, %Volume{id: "a"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    assert_receive :df_called
    refute_receive :df_called, 20

    assert {:ok, %Volume{id: "a"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    refute_receive :df_called, 20
  end

  test "default snapshot ttl keeps status fresh long enough for polling UIs" do
    root = tmp_dir()
    volume = %Volume{id: "a", root: Path.join(root, "a")}
    File.mkdir_p!(volume.root)

    config = config([volume], %WritePolicy{type: "single", volume_id: "a"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    parent = self()
    volume_root = volume.root

    opts = [
      mountinfo: "",
      df: fn ^volume_root ->
        send(parent, :df_called)
        {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
      end
    ]

    assert {:ok, %Volume{id: "a"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    assert_receive :df_called

    :sys.replace_state(VolumeManager, fn state ->
      Map.put(state, :snapshot_cached_at_ms, System.monotonic_time(:millisecond) - 5_000)
    end)

    assert {:ok, %Volume{id: "a"}, %{state: "writable"}} =
             VolumeManager.select_volume("cam1", opts)

    refute_receive :df_called, 20
  end

  test "cached_snapshot reads the shared snapshot cache without calling the manager" do
    root = tmp_dir()
    volume = %Volume{id: "a", root: Path.join(root, "a")}
    File.mkdir_p!(volume.root)

    config = config([volume], %WritePolicy{type: "single", volume_id: "a"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> config end)

    opts = [
      mountinfo: "",
      active_writes: false,
      df: fn _root ->
        {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
      end
    ]

    assert %{volumes: [%{id: "a"}]} = VolumeManager.refresh(opts)
    assert {:ok, %{volumes: [%{id: "a"}]}} = VolumeManager.cached_snapshot(config, opts, 60_000)
  end

  test "target_snapshot falls back to config without filesystem probes when cache is cold" do
    root = tmp_dir()

    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b"), enabled: false}
    volume_c = %Volume{id: "c", root: Path.join(root, "c"), writable: false}

    config =
      config(
        [volume_a, volume_b, volume_c],
        %WritePolicy{type: "round_robin", scope: "camera_segment"}
      )

    parent = self()

    opts = [
      include_catalog_counts: false,
      active_writes: false,
      mountinfo: "",
      exists?: fn path ->
        send(parent, {:exists_called, path})
        false
      end,
      df: fn path ->
        send(parent, {:df_called, path})
        {:error, :unexpected_df}
      end
    ]

    assert {snapshot, :configured} = VolumeManager.target_snapshot(config, opts, 60_000)

    refute_receive {:exists_called, _path}, 20
    refute_receive {:df_called, _path}, 20

    assert snapshot.summary.writable == 1
    assert snapshot.summary.enabled == 2
    assert snapshot.writePolicy.type == "round_robin"

    assert [
             {%Volume{id: "a"}, %{id: "a", writable: true, state: "configured_writable"}}
           ] = VolumeManager.writable_candidates(config, snapshot)
  end

  test "select_volume can use caller-provided config without fetching store config" do
    root = tmp_dir()
    passed_volume = %Volume{id: "passed", root: Path.join(root, "passed")}
    store_volume = %Volume{id: "store", root: Path.join(root, "store")}
    File.mkdir_p!(passed_volume.root)
    File.mkdir_p!(store_volume.root)

    passed_config = config([passed_volume], %WritePolicy{type: "single", volume_id: "passed"})
    store_config = config([store_volume], %WritePolicy{type: "single", volume_id: "store"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    :sys.replace_state(Store, fn _state -> store_config end)

    :sys.replace_state(VolumeManager, fn _state ->
      %{snapshot: nil, cursors: %{}, cursors_loaded?: true, writer_fallbacks: %{}}
    end)

    passed_root = passed_volume.root
    store_root = store_volume.root

    opts = [
      snapshot_ttl_ms: 60_000,
      mountinfo: "",
      df: fn
        ^passed_root ->
          {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}

        ^store_root ->
          {:ok, %{availableBytes: 0, usedBytes: 1_000, totalBytes: 1_000, usedPercent: 100}}
      end
    ]

    assert {:ok, %Volume{id: "passed"}, %{state: "writable"}} =
             VolumeManager.select_volume(passed_config, "cam1", opts)
  end

  test "merge_cursors does not refresh the storage snapshot on the hot path" do
    root = tmp_dir()
    volume = %Volume{id: "a", root: Path.join(root, "a")}
    config = config([volume], %WritePolicy{type: "single", volume_id: "a"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)
    old_interval = Application.get_env(:sesame_dvr, :storage_volume_cursor_persist_interval_ms)

    on_exit(fn ->
      restore_env(:storage_volume_cursor_persist_interval_ms, old_interval)
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :storage_volume_cursor_persist_interval_ms, 60_000)
    :sys.replace_state(Store, fn _state -> config end)

    :sys.replace_state(VolumeManager, fn _state ->
      %{
        snapshot: nil,
        snapshot_cached_at_ms: nil,
        snapshot_cache_key: nil,
        cursors: %{},
        cursors_loaded?: true,
        cursors_dirty?: false,
        cursor_persist_timer_ref: nil,
        writer_fallbacks: %{}
      }
    end)

    VolumeManager.merge_cursors(%{{:camera, "cam1"} => "a"})

    assert eventually(fn ->
             state = :sys.get_state(VolumeManager)

             state.cursors == %{{:camera, "cam1"} => "a"} and
               state.cursors_dirty? == true and is_nil(state.snapshot)
           end)
  end

  test "select_volume debounces cursor persistence off the writer path" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}
    File.mkdir_p!(volume_a.root)
    File.mkdir_p!(volume_b.root)

    config = config([volume_a, volume_b], %WritePolicy{type: "round_robin"})

    old_config = :sys.get_state(Store)
    old_volume_manager = :sys.get_state(VolumeManager)
    old_interval = Application.get_env(:sesame_dvr, :storage_volume_cursor_persist_interval_ms)

    on_exit(fn ->
      restore_env(:storage_volume_cursor_persist_interval_ms, old_interval)
      :sys.replace_state(Store, fn _state -> old_config end)
      :sys.replace_state(VolumeManager, fn _state -> old_volume_manager end)
      File.rm_rf(root)
    end)

    Application.put_env(:sesame_dvr, :storage_volume_cursor_persist_interval_ms, 60_000)
    :sys.replace_state(Store, fn _state -> config end)

    :sys.replace_state(VolumeManager, fn _state ->
      %{
        snapshot: nil,
        cursors: %{},
        cursors_loaded?: true,
        cursors_dirty?: false,
        cursor_persist_timer_ref: nil,
        writer_fallbacks: %{}
      }
    end)

    opts = [
      snapshot_ttl_ms: 60_000,
      mountinfo: "",
      df: fn _root ->
        {:ok, %{availableBytes: 800, usedBytes: 200, totalBytes: 1_000, usedPercent: 20}}
      end
    ]

    assert {:ok, %Volume{id: "a"}, _status} = VolumeManager.select_volume("cam1", opts)
    assert {:ok, %Volume{id: "b"}, _status} = VolumeManager.select_volume("cam1", opts)

    refute File.exists?(VolumeWriteState.path(volume_a))
    refute File.exists?(VolumeWriteState.path(volume_b))

    send(Process.whereis(VolumeManager), :persist_cursors)

    assert eventually(fn ->
             File.exists?(VolumeWriteState.path(volume_a)) and
               File.exists?(VolumeWriteState.path(volume_b))
           end)

    assert {:ok, %{cursors: %{{:camera, "cam1"} => "b"}}} =
             VolumeWriteState.load_latest([volume_a, volume_b])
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
      online: Keyword.get(opts, :online, writable),
      writable: writable,
      state: Keyword.get(opts, :state),
      readOnly: Keyword.get(opts, :read_only, false),
      full: Keyword.get(opts, :full, false),
      lastError: Keyword.get(opts, :last_error),
      usedPercent: Keyword.get(opts, :used_percent, 50),
      freeBytes: Keyword.get(opts, :free_bytes, 100)
    }
  end

  defp write_segment(root, camera, hour_key, unix_ms) do
    hour_path = Path.join([root, "segments", camera | String.split(hour_key, "/")])
    File.mkdir_p!(hour_path)
    File.write!(Path.join(hour_path, "#{unix_ms}.fmp4"), "segment")
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_volume_manager_#{System.unique_integer([:positive])}")
  end

  defp wait_for_event(event_name) do
    deadline = System.monotonic_time(:millisecond) + 500
    wait_for_event(event_name, deadline)
  end

  defp wait_for_event(event_name, deadline) do
    if matching_events(event_name) != [] or System.monotonic_time(:millisecond) >= deadline do
      :ok
    else
      Process.sleep(10)
      wait_for_event(event_name, deadline)
    end
  end

  defp matching_events(event_name) do
    EventLogStore.list(50)
    |> Enum.filter(&(&1[:event] == event_name))
  end

  defp restore_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp eventually(fun, timeout_ms \\ 500) do
    deadline = System.monotonic_time(:millisecond) + timeout_ms
    eventually(fun, deadline, false)
  end

  defp eventually(fun, deadline, _last_result) do
    result = fun.()

    cond do
      result ->
        result

      System.monotonic_time(:millisecond) >= deadline ->
        result

      true ->
        Process.sleep(10)
        eventually(fun, deadline, result)
    end
  end
end
