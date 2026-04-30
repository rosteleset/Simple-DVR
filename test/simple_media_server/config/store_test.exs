defmodule SimpleMediaServer.Config.StoreTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store

  setup do
    old_config = Store.get()

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_config end)
    end)

    :ok
  end

  test "fetches cameras and camera name set from the in-memory index" do
    camera = %Camera{name: "cam-a", source: "rtsp://example.invalid/a"}

    :sys.replace_state(Store, fn _state ->
      %Config{cameras: [camera]}
    end)

    assert {:ok, ^camera} = Store.fetch_camera("cam-a")
    assert :error = Store.fetch_camera("missing")
    assert MapSet.equal?(Store.camera_names_set(), MapSet.new(["cam-a"]))

    refute Map.has_key?(Store.get(), :camera_by_name)
    refute Map.has_key?(Store.get(), :camera_names_set)
  end

  test "rebuilds the camera index after direct state replacement" do
    camera_a = %Camera{name: "cam-a", source: "rtsp://example.invalid/a"}
    camera_b = %Camera{name: "cam-b", source: "rtsp://example.invalid/b"}

    :sys.replace_state(Store, fn _state ->
      %Config{cameras: [camera_a]}
    end)

    assert {:ok, ^camera_a} = Store.fetch_camera("cam-a")

    :sys.replace_state(Store, fn state ->
      %{state | cameras: [camera_b]}
    end)

    assert :error = Store.fetch_camera("cam-a")
    assert {:ok, ^camera_b} = Store.fetch_camera("cam-b")
    assert MapSet.equal?(Store.camera_names_set(), MapSet.new(["cam-b"]))
  end
end
