defmodule SesameDvr.ProfilingTest do
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias SesameDvr.Profiling

  setup do
    profiling_enabled = Application.get_env(:sesame_dvr, :profiling_enabled)

    profiling_log_threshold_ms =
      Application.get_env(:sesame_dvr, :profiling_log_threshold_ms)

    System.delete_env("SESAME_DVR_PROFILING_ENABLED")
    System.delete_env("SESAME_DVR_PROFILING_LOG_THRESHOLD_MS")

    on_exit(fn ->
      restore_app_env(:profiling_enabled, profiling_enabled)
      restore_app_env(:profiling_log_threshold_ms, profiling_log_threshold_ms)
      System.delete_env("SESAME_DVR_PROFILING_ENABLED")
      System.delete_env("SESAME_DVR_PROFILING_LOG_THRESHOLD_MS")
    end)

    :ok
  end

  test "does not evaluate lazy metadata or write logs when profiling is disabled" do
    Application.put_env(:sesame_dvr, :profiling_enabled, false)
    Application.put_env(:sesame_dvr, :profiling_log_threshold_ms, 0)

    log =
      capture_log(fn ->
        assert :ok =
                 Profiling.span(
                   "test.span",
                   fn ->
                     send(self(), :metadata_called)
                     %{camera: "cam1"}
                   end,
                   fn -> :ok end
                 )
      end)

    assert log == ""
    refute_received :metadata_called
  end

  test "writes elapsed time and reductions when profiling is enabled" do
    Application.put_env(:sesame_dvr, :profiling_enabled, true)
    Application.put_env(:sesame_dvr, :profiling_log_threshold_ms, 0)

    log =
      capture_log(fn ->
        assert :ok =
                 Profiling.span("test.span", %{camera: "cam1", window: 6}, fn ->
                   Enum.each(1..1_000, fn _value -> :ok end)
                   :ok
                 end)
      end)

    assert log =~ ~s(profile span="test.span")
    assert log =~ "result=ok"
    assert log =~ "elapsed_ms="
    assert log =~ "reductions="
    assert log =~ ~s(camera="cam1")
    assert log =~ "window=6"
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
