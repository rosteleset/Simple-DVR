defmodule SesameDvr.RuntimePathsTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Store

  setup do
    old_store = Store.get()
    old_onvif_events_env = System.get_env("SESAME_DVR_ONVIF_EVENTS_DIR")
    old_onvif_events_app = Application.fetch_env(:sesame_dvr, :onvif_events_dir)
    old_dvr_root_app = Application.fetch_env(:sesame_dvr, :dvr_root)

    System.delete_env("SESAME_DVR_ONVIF_EVENTS_DIR")
    Application.delete_env(:sesame_dvr, :onvif_events_dir)
    Application.delete_env(:sesame_dvr, :dvr_root)

    on_exit(fn ->
      :sys.replace_state(Store, fn _state -> old_store end)
      restore_env("SESAME_DVR_ONVIF_EVENTS_DIR", old_onvif_events_env)
      restore_app_env(:onvif_events_dir, old_onvif_events_app)
      restore_app_env(:dvr_root, old_dvr_root_app)
    end)

    :ok
  end

  test "stores ONVIF events under the runtime DVR root by default" do
    :sys.replace_state(Store, fn _state -> %Config{dvr_root: "/mnt/dvr"} end)

    assert SesameDvr.onvif_events_dir() == "/mnt/dvr/onvif-events"
  end

  test "allows explicit ONVIF events directory override" do
    System.put_env("SESAME_DVR_ONVIF_EVENTS_DIR", "/custom/onvif-events")
    :sys.replace_state(Store, fn _state -> %Config{dvr_root: "/mnt/dvr"} end)

    assert SesameDvr.onvif_events_dir() == "/custom/onvif-events"
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)

  defp restore_app_env(key, :error), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, {:ok, value}), do: Application.put_env(:sesame_dvr, key, value)
end
