defmodule SesameDvr.Web.HLSLiveRewriteStoreTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Web.HLSLiveRewriteStore

  setup do
    HLSLiveRewriteStore.clear()
    :ok
  end

  test "rebases a live HLS session to the first requested media segment" do
    assert HLSLiveRewriteStore.resolve("cam1", "session-alpha1", 8_240_000, 16) == {0, 0}
    assert HLSLiveRewriteStore.resolve("cam1", "session-alpha1", 12_464_000, 24) == {4_224_000, 8}

    assert HLSLiveRewriteStore.resolve("cam1", "session-alpha1", 17_099_000, 33) ==
             {8_859_000, 17}
  end

  test "scopes live HLS rebasing by camera and session" do
    assert HLSLiveRewriteStore.resolve("cam1", "session-alpha1", 8_240_000, 16) == {0, 0}
    assert HLSLiveRewriteStore.resolve("cam1", "session-bravo1", 4_120_000, 8) == {0, 0}
    assert HLSLiveRewriteStore.resolve("cam2", "session-alpha1", 4_120_000, 8) == {0, 0}
  end

  test "ignores invalid session ids" do
    assert HLSLiveRewriteStore.resolve("cam1", "bad", 8_240_000, 16) == {8_240_000, 16}
  end
end
