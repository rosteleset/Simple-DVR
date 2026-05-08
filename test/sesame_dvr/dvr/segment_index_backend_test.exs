defmodule SesameDvr.DVR.SegmentIndexBackendTest do
  use ExUnit.Case, async: false

  alias SesameDvr.DVR.RangeBuilder
  alias SesameDvr.DVR.StorageLayout
  alias SesameDvr.DVR.Timestamps
  alias SesameDvr.Native.SegmentIndex, as: NativeSegmentIndex

  setup do
    previous = %{
      app_backend: Application.get_env(:sesame_dvr, :segment_index_backend),
      app_native: Application.get_env(:sesame_dvr, :segment_index_native),
      app_protected_runtime: Application.get_env(:sesame_dvr, :protected_runtime),
      env_backend: System.get_env("SESAME_DVR_SEGMENT_INDEX_BACKEND"),
      env_native: System.get_env("SESAME_DVR_SEGMENT_INDEX_NATIVE"),
      env_protected_runtime: System.get_env("SESAME_DVR_PROTECTED_RUNTIME")
    }

    Application.delete_env(:sesame_dvr, :segment_index_backend)
    Application.delete_env(:sesame_dvr, :segment_index_native)
    Application.delete_env(:sesame_dvr, :protected_runtime)
    System.delete_env("SESAME_DVR_SEGMENT_INDEX_BACKEND")
    System.delete_env("SESAME_DVR_SEGMENT_INDEX_NATIVE")
    System.delete_env("SESAME_DVR_PROTECTED_RUNTIME")

    on_exit(fn ->
      restore_app_env(:segment_index_backend, previous.app_backend)
      restore_app_env(:segment_index_native, previous.app_native)
      restore_app_env(:protected_runtime, previous.app_protected_runtime)
      restore_system_env("SESAME_DVR_SEGMENT_INDEX_BACKEND", previous.env_backend)
      restore_system_env("SESAME_DVR_SEGMENT_INDEX_NATIVE", previous.env_native)
      restore_system_env("SESAME_DVR_PROTECTED_RUNTIME", previous.env_protected_runtime)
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

  test "protected runtime forces native backend and disables elixir fallback" do
    System.put_env("SESAME_DVR_SEGMENT_INDEX_BACKEND", "elixir")
    System.put_env("SESAME_DVR_SEGMENT_INDEX_NATIVE", "0")
    System.put_env("SESAME_DVR_PROTECTED_RUNTIME", "true")

    assert SesameDvr.segment_index_backend() == :native
    assert SesameDvr.segment_index_native?() == true
    assert SesameDvr.segment_index_elixir_fallback_allowed?() == false

    System.delete_env("SESAME_DVR_PROTECTED_RUNTIME")
    Application.put_env(:sesame_dvr, :protected_runtime, true)

    assert SesameDvr.segment_index_backend() == :native
    assert SesameDvr.segment_index_elixir_fallback_allowed?() == false
  end

  test "native and elixir backends return equivalent SegmentIndex core helper output" do
    native = with_backend(:native, &core_helper_output/0)
    elixir = with_backend(:elixir, &core_helper_output/0)

    assert native == elixir
  end

  test "native resource matches elixir core views for gaps replacement and deletion" do
    if NativeSegmentIndex.enabled?() do
      root =
        Path.join(
          System.tmp_dir!(),
          "segment_index_compat_#{System.unique_integer([:positive])}"
        )

      paths = [
        "2026-05-04/12/20260504_120000.m4s",
        "2026-05-04/12/20260504_120004.m4s",
        "2026-05-04/12/20260504_120020.m4s",
        "2026-05-04/13/20260504_130000.m4s"
      ]

      replacement_paths = [
        "2026-05-04/12/20260504_120040.m4s",
        "2026-05-04/12/20260504_120044.m4s"
      ]

      assert {:ok, resource} = NativeSegmentIndex.new("cam1", root, 4)
      assert {:ok, 4} = NativeSegmentIndex.apply_relative_paths(resource, paths)

      assert_resource_matches_elixir(resource, paths, 2)

      replaced_paths =
        paths
        |> Enum.reject(&String.starts_with?(&1, "2026-05-04/12/"))
        |> Kernel.++(replacement_paths)

      assert {:ok, 2} =
               NativeSegmentIndex.replace_hour(resource, "2026-05-04/12", replacement_paths)

      assert_resource_matches_elixir(resource, replaced_paths, 2)

      deleted_paths = Enum.reject(replaced_paths, &String.starts_with?(&1, "2026-05-04/13/"))
      assert {:ok, 0} = NativeSegmentIndex.replace_hour(resource, "2026-05-04/13", [])
      assert_resource_matches_elixir(resource, deleted_paths, 2)
    else
      assert true
    end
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

  defp assert_resource_matches_elixir(resource, paths, live_window) do
    elixir_entries = with_backend(:elixir, fn -> fixture_entries(paths) end)
    elixir_ranges = with_backend(:elixir, fn -> RangeBuilder.from_entries(elixir_entries, 4) end)

    native_snapshot = NativeSegmentIndex.snapshot(resource)

    assert comparable_entries(native_snapshot["entries"]) == comparable_entries(elixir_entries)
    assert native_snapshot["ranges"] == elixir_ranges

    assert %{"entries" => live_entries, "totalCount" => total_count} =
             NativeSegmentIndex.live_entries(resource, live_window)

    assert total_count == length(elixir_entries)

    assert comparable_entries(live_entries) ==
             comparable_entries(Enum.take(elixir_entries, -live_window))

    from_entry = hd(elixir_entries)
    to_entry = List.last(elixir_entries)

    assert {:ok, native_range_entries} =
             NativeSegmentIndex.entries_in_range(resource, from_entry.unix, to_entry.unix)

    expected_range_entries =
      Enum.filter(elixir_entries, &(&1.unix >= from_entry.unix and &1.unix <= to_entry.unix))

    assert comparable_entries(native_range_entries) == comparable_entries(expected_range_entries)
  end

  defp fixture_entries(paths) do
    paths
    |> Enum.map(fn path ->
      assert {:ok, entry} = StorageLayout.segment_entry_from_relative(path)
      entry
    end)
    |> Enum.sort_by(&StorageLayout.entry_sort_key/1)
  end

  defp comparable_entries(entries) do
    Enum.map(entries, fn entry ->
      entry
      |> Map.take([:layout, :relative, :unix, :unix_ms, :hour_key, :duration, :duration_exact])
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()
    end)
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
