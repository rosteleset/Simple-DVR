defmodule SimpleMediaServer.Camera.FFprobeStore do
  @moduledoc false

  use GenServer

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def reserve(camera_name, source, ffmpeg_input_args, min_interval_ms)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_integer(min_interval_ms) do
    GenServer.call(
      __MODULE__,
      {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms}
    )
  end

  def put(camera_name, info) when is_binary(camera_name) and is_map(info) do
    GenServer.call(__MODULE__, {:put, camera_name, info})
  end

  def complete(camera_name, source, ffmpeg_input_args, info)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_map(info) do
    GenServer.call(__MODULE__, {:complete, camera_name, source, ffmpeg_input_args, info})
  end

  def cancel(camera_name, source, ffmpeg_input_args)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) do
    GenServer.call(__MODULE__, {:cancel, camera_name, source, ffmpeg_input_args})
  end

  def get(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:get, camera_name})
  end

  def clear(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:clear, camera_name})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call(
        {:reserve, camera_name, source, ffmpeg_input_args, min_interval_ms},
        _from,
        state
      ) do
    entry = Map.get(state, camera_name, %{})
    now_ms = System.monotonic_time(:millisecond)

    cond do
      same_probe?(entry, source, ffmpeg_input_args) and Map.get(entry, :running) ->
        {:reply, {:skip, :running}, state}

      same_probe?(entry, source, ffmpeg_input_args) and
          recent?(Map.get(entry, :completed_at_ms), now_ms, min_interval_ms) ->
        {:reply, {:skip, :recent}, state}

      true ->
        next_entry =
          entry
          |> Map.put(:source, source)
          |> Map.put(:ffmpeg_input_args, ffmpeg_input_args)
          |> Map.put(:running, true)
          |> Map.put(:started_at_ms, now_ms)

        {:reply, :ok, Map.put(state, camera_name, next_entry)}
    end
  end

  @impl true
  def handle_call({:put, camera_name, info}, _from, state) do
    next_entry =
      state
      |> Map.get(camera_name, %{})
      |> Map.put(:info, info)
      |> Map.put(:running, false)
      |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

    {:reply, :ok, Map.put(state, camera_name, next_entry)}
  end

  @impl true
  def handle_call({:complete, camera_name, source, ffmpeg_input_args, info}, _from, state) do
    entry = Map.get(state, camera_name, %{})

    if same_probe?(entry, source, ffmpeg_input_args) do
      next_entry =
        entry
        |> Map.put(:info, info)
        |> Map.put(:running, false)
        |> Map.put(:completed_at_ms, System.monotonic_time(:millisecond))

      {:reply, :ok, Map.put(state, camera_name, next_entry)}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:cancel, camera_name, source, ffmpeg_input_args}, _from, state) do
    entry = Map.get(state, camera_name, %{})

    if same_probe?(entry, source, ffmpeg_input_args) do
      {:reply, :ok, Map.put(state, camera_name, Map.put(entry, :running, false))}
    else
      {:reply, :ok, state}
    end
  end

  @impl true
  def handle_call({:get, camera_name}, _from, state) do
    entry = Map.get(state, camera_name, %{})
    {:reply, Map.get(entry, :info), state}
  end

  @impl true
  def handle_call({:clear, camera_name}, _from, state) do
    {:reply, :ok, Map.delete(state, camera_name)}
  end

  defp same_probe?(entry, source, ffmpeg_input_args) do
    Map.get(entry, :source) == source and Map.get(entry, :ffmpeg_input_args) == ffmpeg_input_args
  end

  defp recent?(nil, _now_ms, _min_interval_ms), do: false

  defp recent?(completed_at_ms, now_ms, min_interval_ms),
    do: now_ms - completed_at_ms < min_interval_ms
end
