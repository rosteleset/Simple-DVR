defmodule SimpleMediaServer.Config.RetentionDurationTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.Config.RetentionDuration

  test "parses day, hour, and minute retention values" do
    assert RetentionDuration.parse(1) == {:ok, 1}
    assert RetentionDuration.parse("1") == {:ok, 1}
    assert RetentionDuration.parse("3d") == {:ok, 3}
    assert RetentionDuration.parse("6h") == {:ok, 0.25}
    assert RetentionDuration.parse("180m") == {:ok, 0.125}
    assert RetentionDuration.parse("") == {:ok, nil}
  end

  test "rejects invalid retention strings" do
    assert RetentionDuration.parse("abc") == {:error, {:invalid_retention_days, "abc"}}
  end
end
