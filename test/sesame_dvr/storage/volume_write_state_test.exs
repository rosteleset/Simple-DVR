defmodule SesameDvr.Storage.VolumeWriteStateTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.Storage.Volume
  alias SesameDvr.Storage.VolumeWriteState

  test "saves and loads cursor state atomically" do
    root = tmp_dir()
    volume = %Volume{id: "a", root: root}
    cursors = %{:global => "a", {:camera, "cam1"} => 2}

    assert :ok = VolumeWriteState.save_all([volume], cursors)
    assert {:ok, state} = VolumeWriteState.load(volume)
    assert state.cursors == cursors
    assert is_integer(state.updated_at_unix_ms)

    on_exit(fn -> File.rm_rf(root) end)
  end

  test "loads newest cursor state from configured volumes" do
    root = tmp_dir()
    volume_a = %Volume{id: "a", root: Path.join(root, "a")}
    volume_b = %Volume{id: "b", root: Path.join(root, "b")}

    assert :ok =
             VolumeWriteState.save(volume_a, %{
               updated_at_unix_ms: 1,
               cursors: %{global: "a"}
             })

    assert :ok =
             VolumeWriteState.save(volume_b, %{
               updated_at_unix_ms: 2,
               cursors: %{global: "b"}
             })

    assert {:ok, %{cursors: %{global: "b"}}} =
             VolumeWriteState.load_latest([volume_a, volume_b])

    on_exit(fn -> File.rm_rf(root) end)
  end

  defp tmp_dir do
    Path.join(System.tmp_dir!(), "sms_volume_write_state_#{System.unique_integer([:positive])}")
  end
end
