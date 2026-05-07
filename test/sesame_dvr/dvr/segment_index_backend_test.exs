defmodule SesameDvr.DVR.SegmentIndexBackendTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps

  setup do
    previous = %{
      app_backend: Application.get_env(:sesame_dvr, :segment_index_backend),
      app_native: Application.get_env(:sesame_dvr, :segment_index_native),
      env_backend: System.get_env("SESAME_DVR_SEGMENT_INDEX_BACKEND"),
      env_native: System.get_env("SESAME_DVR_SEGMENT_INDEX_NATIVE")
    }

    Application.delete_env(:sesame_dvr, :segment_index_backend)
    Application.delete_env(:sesame_dvr, :segment_index_native)
    System.delete_env("SESAME_DVR_SEGMENT_INDEX_BACKEND")
    System.delete_env("SESAME_DVR_SEGMENT_INDEX_NATIVE")

    on_exit(fn ->
      restore_app_env(:segment_index_backend, previous.app_backend)
      restore_app_env(:segment_index_native, previous.app_native)
      restore_system_env("SESAME_DVR_SEGMENT_INDEX_BACKEND", previous.env_backend)
      restore_system_env("SESAME_DVR_SEGMENT_INDEX_NATIVE", previous.env_native)
    end)

    :ok
  end

  test "segment index backend flag overrides legacy native boolean" do
    assert SesameDvr.segment_index_backend() == :native
    assert SesameDvr.segment_index_native?() == true

    Application.put_env(:sesame_dvr, :segment_index_backend, :elixir)
    assert SesameDvr.segment_index_backend() == :elixir
    assert SesameDvr.segment_index_native?() == false

    Application.put_env(:sesame_dvr, :segment_index_backend, :native)
    assert SesameDvr.segment_index_backend() == :native
    assert SesameDvr.segment_index_native?() == true

    System.put_env("SESAME_DVR_SEGMENT_INDEX_BACKEND", "elixir")
    Application.put_env(:sesame_dvr, :segment_index_backend, :native)
    assert SesameDvr.segment_index_backend() == :elixir

    System.put_env("SESAME_DVR_SEGMENT_INDEX_BACKEND", "native")
    assert SesameDvr.segment_index_backend() == :native

    System.delete_env("SESAME_DVR_SEGMENT_INDEX_BACKEND")
    Application.delete_env(:sesame_dvr, :segment_index_backend)
    System.put_env("SESAME_DVR_SEGMENT_INDEX_NATIVE", "0")
    assert SesameDvr.segment_index_backend() == :elixir

    System.put_env("SESAME_DVR_SEGMENT_INDEX_NATIVE", "1")
    assert SesameDvr.segment_index_backend() == :native
  end

  test "native and elixir backends return equivalent SegmentIndex core helper output" do
    native = with_backend(:native, &core_helper_output/0)
    elixir = with_backend(:elixir, &core_helper_output/0)

    assert native == elixir
  end

  defp core_helper_output do
    unix_ms = 1_777_896_062_123

    %{
      hls_entry: StorageLayout.segment_entry_from_relative("2026-05-04/12/20260504_120102.m4s"),
      archive_entry: StorageLayout.segment_entry_from_relative("2026/05/04/12/#{unix_ms}.fmp4"),
      m4s_timestamp: Timestamps.parse_segment_filename("20260504_120102.m4s"),
      fmp4_timestamp: Timestamps.parse_segment_filename("#{unix_ms}.fmp4"),
      ranges:
        RangeBuilder.from_entries(
          [
            %{unix: 0},
            %{unix: 10},
            %{unix: 20},
            %{unix: 30}
          ],
          4
        )
    }
  end

  defp with_backend(backend, fun) do
    Application.put_env(:sesame_dvr, :segment_index_backend, backend)
    fun.()
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)

  defp restore_system_env(key, nil), do: System.delete_env(key)
  defp restore_system_env(key, value), do: System.put_env(key, value)
end
