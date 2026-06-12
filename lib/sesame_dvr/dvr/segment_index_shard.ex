defmodule SesameDvr.DVR.SegmentIndexShard do
  @moduledoc false

  use GenServer

  require Logger

  alias SesameDvr.Config.Camera
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.DVR.SegmentIndexStateStore

  @default_call_timeout_ms 5_000
  @ensure_timeout_ms 30_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: shard_name(Keyword.get(opts, :shard_index, 0)))
  end

  def ensure_started(%Camera{} = camera) do
    call_shard(camera.name, {:ensure_started, camera}, @ensure_timeout_ms)
  end

  def stop(camera_name) when is_binary(camera_name) do
    call_shard(camera_name, {:stop_camera, camera_name}, @default_call_timeout_ms)
  end

  def call(camera_name, message, timeout \\ @default_call_timeout_ms)
      when is_binary(camera_name) do
    call_shard(camera_name, {:camera_call, camera_name, message}, timeout)
  end

  def cast(camera_name, message) when is_binary(camera_name) do
    case pid(camera_name) do
      {:ok, pid} -> GenServer.cast(pid, {:camera_cast, camera_name, message})
      :error -> :ok
    end
  end

  def pid(camera_name) when is_binary(camera_name) do
    if SegmentIndexStateStore.exists?(camera_name) do
      camera_name
      |> shard_index(shard_count())
      |> shard_name()
      |> Process.whereis()
      |> case do
        pid when is_pid(pid) -> {:ok, pid}
        _other -> :error
      end
    else
      :error
    end
  end

  def state_snapshot(camera_name, timeout \\ @default_call_timeout_ms)
      when is_binary(camera_name) do
    call(camera_name, :state_snapshot, timeout)
  catch
    :exit, _reason -> :error
  end

  def shard_count do
    SesameDvr.segment_index_shards()
  end

  @impl true
  def init(opts) do
    shard_index = option_int(opts, :shard_index, 0, 0)
    shard_count = option_int(opts, :shard_count, shard_count(), 1)
    Process.flag(:trap_exit, shard_index == 0)

    {:ok,
     %{
       shard_index: shard_index,
       shard_count: shard_count,
       auxiliary_shards: maybe_start_auxiliary_shards(opts, shard_index, shard_count)
     }}
  end

  @impl true
  def handle_call({:ensure_started, %Camera{} = camera}, _from, state) do
    if SegmentIndexStateStore.exists?(camera.name) do
      {:reply, :ok, state}
    else
      case SegmentIndex.init(camera) do
        {:ok, camera_state, _timeout} ->
          :ok = SegmentIndexStateStore.put(camera.name, camera_state)
          {:reply, :ok, state}

        other ->
          {:reply, {:error, other}, state}
      end
    end
  end

  def handle_call({:stop_camera, camera_name}, _from, state) do
    :ok = SegmentIndexStateStore.delete(camera_name)
    {:reply, :ok, state}
  end

  def handle_call({:camera_call, camera_name, :state_snapshot}, _from, state) do
    reply =
      case SegmentIndexStateStore.fetch(camera_name) do
        {:ok, camera_state} -> {:ok, camera_state}
        :error -> :error
      end

    {:reply, reply, state}
  end

  def handle_call({:camera_call, camera_name, message}, from, state) do
    case SegmentIndexStateStore.fetch(camera_name) do
      {:ok, camera_state} ->
        message
        |> SegmentIndex.handle_call(from, camera_state)
        |> camera_callback_reply(camera_name, state)

      :error ->
        {:reply, :error, state}
    end
  end

  @impl true
  def handle_cast({:camera_cast, camera_name, message}, state) do
    with_camera_state(camera_name, state, fn camera_state ->
      message
      |> SegmentIndex.handle_cast(camera_state)
      |> camera_callback_noreply(camera_name, state)
    end)
  end

  @impl true
  def handle_info({:segment_index_message, camera_name, message}, state) do
    with_camera_state(camera_name, state, fn camera_state ->
      message
      |> SegmentIndex.handle_info(camera_state)
      |> camera_callback_noreply(camera_name, state)
    end)
  end

  def handle_info({:EXIT, pid, reason}, %{auxiliary_shards: auxiliary_shards} = state) do
    if pid in auxiliary_shards do
      {:stop, {:auxiliary_shard_exited, pid, reason}, state}
    else
      {:noreply, state}
    end
  end

  def handle_info(_message, state) do
    {:noreply, state}
  end

  defp call_shard(camera_name, message, timeout) do
    case shard_pid(camera_name) do
      pid when is_pid(pid) -> GenServer.call(pid, message, timeout)
      nil -> {:error, :segment_index_shard_not_running}
    end
  end

  defp shard_pid(camera_name) do
    camera_name
    |> shard_index(shard_count())
    |> shard_name()
    |> Process.whereis()
  end

  defp with_camera_state(camera_name, shard_state, fun) do
    case SegmentIndexStateStore.fetch(camera_name) do
      {:ok, camera_state} ->
        fun.(camera_state)

      :error ->
        {:noreply, shard_state}
    end
  end

  defp camera_callback_reply({:reply, reply, camera_state, _timeout}, camera_name, shard_state) do
    put_camera_state(camera_name, camera_state)
    {:reply, reply, shard_state}
  end

  defp camera_callback_reply(other, camera_name, shard_state) do
    Logger.warning(
      "Unexpected SegmentIndex call reply in shard camera=#{camera_name}: #{inspect(other)}"
    )

    {:reply, {:error, :unexpected_segment_index_reply}, shard_state}
  end

  defp camera_callback_noreply({:noreply, camera_state}, camera_name, shard_state) do
    put_camera_state(camera_name, camera_state)
    {:noreply, shard_state}
  end

  defp camera_callback_noreply({:noreply, camera_state, _timeout}, camera_name, shard_state) do
    put_camera_state(camera_name, camera_state)
    {:noreply, shard_state}
  end

  defp camera_callback_noreply({:stop, reason, camera_state}, camera_name, shard_state) do
    put_camera_state(camera_name, camera_state)
    {:stop, reason, shard_state}
  end

  defp camera_callback_noreply(other, camera_name, shard_state) do
    Logger.warning(
      "Unexpected SegmentIndex noreply in shard camera=#{camera_name}: #{inspect(other)}"
    )

    {:noreply, shard_state}
  end

  defp put_camera_state(camera_name, camera_state) when is_map(camera_state) do
    SegmentIndexStateStore.put(camera_name, camera_state)
  end

  defp maybe_start_auxiliary_shards(_opts, shard_index, _shard_count) when shard_index != 0 do
    []
  end

  defp maybe_start_auxiliary_shards(_opts, 0, shard_count) when shard_count <= 1 do
    []
  end

  defp maybe_start_auxiliary_shards(opts, 0, shard_count) do
    1..(shard_count - 1)
    |> Enum.map(fn shard_index ->
      {:ok, pid} =
        __MODULE__.start_link(
          opts
          |> Keyword.put(:shard_index, shard_index)
          |> Keyword.put(:shard_count, shard_count)
        )

      pid
    end)
  end

  defp shard_index(camera_name, shard_count) do
    :erlang.phash2(camera_name, shard_count)
  end

  defp shard_name(0), do: __MODULE__
  defp shard_name(index), do: :"#{__MODULE__}.#{index}"

  defp option_int(opts, key, default, min_value) do
    case Keyword.get(opts, key, default) do
      value when is_integer(value) and value >= min_value -> value
      _other -> default
    end
  end
end
