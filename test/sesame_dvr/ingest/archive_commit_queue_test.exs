defmodule SesameDvr.Ingest.ArchiveCommitQueueTest do
  use ExUnit.Case, async: true

  alias SesameDvr.Ingest.ArchiveCommitQueue

  test "skips duplicate BEAM cache drop for native direct archive metadata" do
    metadata = %{
      init_byterange: %{offset: 0, length: 128},
      segment_byterange: %{offset: 128, length: 1024},
      base_decode_time: 90_000
    }

    refute ArchiveCommitQueue.cache_drop_required?(metadata)
  end

  test "keeps cache drop for legacy or incomplete metadata" do
    assert ArchiveCommitQueue.cache_drop_required?(%{})
    assert ArchiveCommitQueue.cache_drop_required?(%{duration: 4.0})
    assert ArchiveCommitQueue.cache_drop_required?(%{init_byterange: %{offset: 0, length: 128}})
    assert ArchiveCommitQueue.cache_drop_required?(nil)
  end
end
