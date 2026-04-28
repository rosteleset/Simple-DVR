defmodule SimpleMediaServer.HostFingerprintTest do
  use ExUnit.Case, async: true

  alias SimpleMediaServer.HostFingerprint

  test "hash_components is deterministic" do
    left = %{"machine_id" => "abc", "mac_addresses" => ["b", "a"]}
    right = %{"mac_addresses" => ["b", "a"], "machine_id" => "abc"}

    assert HostFingerprint.hash_components(left) == HostFingerprint.hash_components(right)
  end
end
