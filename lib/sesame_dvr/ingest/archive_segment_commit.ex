defmodule SesameDvr.Ingest.ArchiveSegmentCommit do
  @moduledoc false

  alias SesameDvr.Ingest.SegmentCommit

  defdelegate new(config), to: SegmentCommit

  defdelegate register(state, camera, target, metadata, unix_ms, duration), to: SegmentCommit

  defdelegate cache_drop_required?(metadata), to: SegmentCommit
end
