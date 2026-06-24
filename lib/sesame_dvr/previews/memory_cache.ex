defmodule SesameDvr.Previews.MemoryCache do
  @moduledoc false

  use GenServer

  @table :sesame_dvr_preview_memory_cache
  @formats [:mp4, :jpg]

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: __MODULE__)
  end

  @impl true
  def init(_opts) do
    ensure_table()
    {:ok, %{}}
  end

  def put_latest(camera_name, format, payload, attrs \\ [])
      when is_binary(camera_name) and format in @formats and is_binary(payload) do
    ensure_table()

    entry =
      attrs
      |> Map.new()
      |> Map.merge(%{
        camera: camera_name,
        format: format,
        payload: payload,
        bytes: byte_size(payload),
        updated_at_ms: System.system_time(:millisecond)
      })

    :ets.insert(@table, {{camera_name, format}, entry})
    :ok
  end

  def get_latest(camera_name, format) when is_binary(camera_name) and format in @formats do
    ensure_table()

    case :ets.lookup(@table, {camera_name, format}) do
      [{{^camera_name, ^format}, entry}] -> {:ok, entry}
      _other -> {:error, :not_found}
    end
  end

  def clear_camera(camera_name) when is_binary(camera_name) do
    ensure_table()

    Enum.each(@formats, fn format ->
      :ets.delete(@table, {camera_name, format})
    end)

    :ok
  end

  def clear do
    ensure_table()
    :ets.delete_all_objects(@table)
    :ok
  end

  def stats do
    ensure_table()

    entries = :ets.tab2list(@table)

    Enum.reduce(entries, %{entries: 0, bytes: 0, mp4: 0, jpg: 0}, fn
      {{_camera, format}, %{bytes: bytes}}, acc when format in @formats ->
        acc
        |> Map.update!(:entries, &(&1 + 1))
        |> Map.update!(:bytes, &(&1 + max(bytes || 0, 0)))
        |> Map.update!(format, &(&1 + 1))

      _entry, acc ->
        acc
    end)
  end

  defp ensure_table do
    case :ets.info(@table) do
      :undefined ->
        :ets.new(@table, [
          :named_table,
          :public,
          read_concurrency: true,
          write_concurrency: true
        ])

      _info ->
        @table
    end
  end
end
