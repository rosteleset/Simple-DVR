defmodule SimpleMediaServer.CanonicalJSONTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.CanonicalJSON

  test "encodes maps with sorted keys" do
    left = %{"b" => 2, "a" => %{"d" => true, "c" => [3, "x"]}}
    right = %{"a" => %{"c" => [3, "x"], "d" => true}, "b" => 2}

    assert CanonicalJSON.encode!(left) == CanonicalJSON.encode!(right)
    assert CanonicalJSON.encode!(left) == ~s({"a":{"c":[3,"x"],"d":true},"b":2})
  end
end
