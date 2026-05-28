defmodule SesameDvr.Config.RetentionDurationTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Config.RetentionDuration

  test "parses day, hour, and minute retention values" do
    assert RetentionDuration.parse(1) == {:ok, 1}
    assert RetentionDuration.parse("1") == {:ok, 1}
    assert RetentionDuration.parse("3d") == {:ok, 3}
    assert RetentionDuration.parse("6h") == {:ok, 0.25}
    assert RetentionDuration.parse("180m") == {:ok, 0.125}
    assert RetentionDuration.parse("") == {:ok, nil}
  end

  test "normalizes config values without losing human-readable units" do
    assert RetentionDuration.normalize_value(1) == {:ok, 1}
    assert RetentionDuration.normalize_value(" 3d ") == {:ok, "3d"}
    assert RetentionDuration.normalize_value("6h") == {:ok, "6h"}
    assert RetentionDuration.normalize_value("180m") == {:ok, "180m"}
    assert RetentionDuration.normalize_value("") == {:ok, nil}
  end

  test "rejects invalid retention strings" do
    assert RetentionDuration.parse("abc") == {:error, {:invalid_retention_days, "abc"}}
    assert RetentionDuration.normalize_value("abc") == {:error, {:invalid_retention_days, "abc"}}
  end
end
