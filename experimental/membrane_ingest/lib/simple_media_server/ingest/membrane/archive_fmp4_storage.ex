defmodule SimpleMediaServer.Ingest.Membrane.ArchiveFmp4Storage do
  @moduledoc false

  @behaviour Membrane.HTTPAdaptiveStream.Storage

  alias SimpleMediaServer.Ingest.FileContract

  @enforce_keys [:destination, :config, :camera]
  defstruct @enforce_keys ++ [headers: %{}]

  @impl true
  def init(%__MODULE__{} = config), do: config

  @impl true
  def store(parent_id, name, contents, _metadata, %{type: :header}, state) do
    state =
      if video_resource?(name) do
        put_header(state, parent_id, contents)
      else
        state
      end

    {:ok, state}
  end

  def store(parent_id, name, contents, metadata, %{type: :segment}, state) do
    if video_resource?(name) do
      case Map.fetch(state.headers, normalize_parent_id(parent_id)) do
        {:ok, init} ->
          case write_self_initializing_segment(state, init, contents, DateTime.utc_now()) do
            {:ok, path} ->
              send_segment_created(state, parent_id, name, path, metadata)
              {:ok, state}

            {:error, reason} ->
              {{:error, reason}, state}
          end

        :error ->
          {:ok, state}
      end
    else
      {:ok, state}
    end
  end

  def store(_parent_id, _name, _contents, _metadata, _context, state), do: {:ok, state}

  @impl true
  def remove(_parent_id, _name, _context, state), do: {:ok, state}

  defp put_header(state, parent_id, contents) do
    header = IO.iodata_to_binary(contents)
    %{state | headers: Map.put(state.headers, normalize_parent_id(parent_id), header)}
  end

  defp write_self_initializing_segment(state, init, media, %DateTime{} = at) do
    unix_ms = DateTime.to_unix(at, :millisecond)

    case FileContract.archive_segment_path(state.config, state.camera, unix_ms) do
      {:ok, path} ->
        tmp_path = tmp_path(path)

        case write_segment(path, tmp_path, init, media) do
          :ok ->
            {:ok, path}

          {:error, reason} ->
            _ = File.rm(tmp_path)
            {:error, reason}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp write_segment(path, tmp_path, init, media) do
    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(tmp_path, [init, media]),
         :ok <- File.rename(tmp_path, path) do
      :ok
    end
  end

  defp send_segment_created(state, parent_id, name, path, metadata) do
    send(
      state.destination,
      {__MODULE__, :segment_created,
       %{
         parent_id: parent_id,
         name: name,
         path: path,
         metadata: compact_metadata(metadata)
       }}
    )
  end

  defp compact_metadata(metadata) when is_map(metadata) do
    Map.take(metadata, [:duration, :sequence_number, :independent?, :byte_offset])
  end

  defp compact_metadata(_metadata), do: %{}

  defp tmp_path(path) do
    Path.join(
      Path.dirname(path),
      ".#{Path.basename(path)}.#{System.unique_integer([:positive])}.tmp"
    )
  end

  defp video_resource?(name) when is_binary(name), do: String.starts_with?(name, "video_")
  defp video_resource?(_name), do: false

  defp normalize_parent_id(parent_id) when is_binary(parent_id), do: parent_id
  defp normalize_parent_id(parent_id) when is_reference(parent_id), do: inspect(parent_id)
  defp normalize_parent_id(parent_id), do: to_string(parent_id)
end
