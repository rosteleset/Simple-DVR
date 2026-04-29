defmodule SimpleMediaServer.Ingest.Membrane.BlackholeStorage do
  @moduledoc false

  @behaviour Membrane.HTTPAdaptiveStream.Storage

  @enforce_keys [:destination]
  defstruct @enforce_keys

  @impl true
  def init(%__MODULE__{} = config), do: config

  @impl true
  def store(parent_id, name, _contents, metadata, %{type: :segment}, state) do
    if video_resource?(name) do
      send_segment_discarded(state, parent_id, name, metadata)
    end

    {:ok, state}
  end

  def store(_parent_id, _name, _contents, _metadata, _context, state), do: {:ok, state}

  @impl true
  def remove(_parent_id, _name, _context, state), do: {:ok, state}

  defp send_segment_discarded(state, parent_id, name, metadata) do
    send(
      state.destination,
      {__MODULE__, :segment_discarded,
       %{
         parent_id: parent_id,
         name: name,
         metadata: compact_metadata(metadata)
       }}
    )
  end

  defp compact_metadata(metadata) when is_map(metadata) do
    Map.take(metadata, [:duration, :sequence_number, :independent?, :byte_offset])
  end

  defp compact_metadata(_metadata), do: %{}

  defp video_resource?(name) when is_binary(name), do: String.starts_with?(name, "video_")
  defp video_resource?(_name), do: false
end
