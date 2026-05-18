defmodule SesameDvr.DVR.RangeBuilderTest do
  use ExUnit.Case, async: true

  alias SesameDvr.DVR.RangeBuilder

  test "uses inferred segment duration for copy-stream HLS with long GOP" do
    entries = entries([0, 10, 20, 30])

    assert RangeBuilder.from_entries(entries, 4) == [
             %{from: 0, duration: 40}
           ]
  end

  test "re-infers integer fallback durations at hour boundaries" do
    entries = [
      %{unix: 0, duration: 4},
      %{unix: 10, duration: 4},
      %{unix: 20, duration: 4},
      %{unix: 30, duration: 4}
    ]

    assert RangeBuilder.from_entries(entries, 4) == [
             %{from: 0, duration: 34}
           ]
  end

  test "keeps explicit floating point durations" do
    entries = [
      %{unix: 0, duration: 3.5},
      %{unix: 4, duration: 4.25}
    ]

    assert RangeBuilder.from_entries(entries, 4) == [
             %{from: 0, duration: 8.25}
           ]
  end

  test "keeps real gaps when the dominant cadence matches configured duration" do
    entries = entries([0, 4, 8, 20, 24, 28])

    assert RangeBuilder.from_entries(entries, 4) == [
             %{from: 0, duration: 12},
             %{from: 20, duration: 12}
           ]
  end

  test "merges adjacent historical and recent ranges by range end" do
    base_ranges = [%{from: 0, duration: 20}]
    recent_ranges = [%{from: 20, duration: 20}]

    assert RangeBuilder.merge(base_ranges, recent_ranges, 4) == [
             %{from: 0, duration: 40}
           ]
  end

  defp entries(starts) do
    Enum.map(starts, fn unix ->
      %{
        relative: "2026/04/27/10/#{unix * 1_000}.fmp4",
        full_path: "/tmp/#{unix * 1_000}.fmp4",
        unix: unix
      }
    end)
  end
end
