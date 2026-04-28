defmodule SimpleMediaServer.Camera.FFprobeRetry do
  @moduledoc false

  use GenServer

  alias SimpleMediaServer.Camera.FFprobe
  alias SimpleMediaServer.Camera.FFprobeStore
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.EventLogStore

  @retry_delay_ms 5 * 60 * 1_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{timers: %{}}, name: __MODULE__)
  end

  def schedule(camera_name, source, ffmpeg_input_args, delay_ms \\ @retry_delay_ms)
      when is_binary(camera_name) and is_binary(source) and is_list(ffmpeg_input_args) and
             is_integer(delay_ms) and delay_ms >= 0 do
    GenServer.call(__MODULE__, {:schedule, camera_name, source, ffmpeg_input_args, delay_ms})
  end

  def cancel(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:cancel, camera_name})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:schedule, camera_name, source, ffmpeg_input_args, delay_ms}, _from, state) do
    cancel_timer(Map.get(state.timers, camera_name))
    state = put_timer(state, camera_name, source, ffmpeg_input_args, delay_ms)

    {:reply, :ok, state}
  end

  @impl true
  def handle_call({:cancel, camera_name}, _from, state) do
    {timer, timers} = Map.pop(state.timers, camera_name)
    cancel_timer(timer)
    {:reply, :ok, %{state | timers: timers}}
  end

  @impl true
  def handle_info({:retry, camera_name, source, ffmpeg_input_args}, state) do
    timers = Map.delete(state.timers, camera_name)

    with {:ok, %Camera{} = camera} <- Store.fetch_camera(camera_name),
         true <- same_probe?(camera, source, ffmpeg_input_args),
         true <- ffprobe_still_failed?(camera_name) do
      EventLogStore.append(:info, "Retrying ffprobe: #{camera.name}", %{
        source: "ffprobe",
        event: "ffprobe_retry",
        camera: camera.name
      })

      :ok = FFprobe.start_async(camera, min_interval_ms: 0, retry: true)
    end

    {:noreply, %{state | timers: timers}}
  end

  defp put_timer(state, camera_name, source, ffmpeg_input_args, delay_ms) do
    ref = Process.send_after(self(), {:retry, camera_name, source, ffmpeg_input_args}, delay_ms)

    timer = %{
      ref: ref,
      source: source,
      ffmpeg_input_args: ffmpeg_input_args
    }

    %{state | timers: Map.put(state.timers, camera_name, timer)}
  end

  defp cancel_timer(%{ref: ref}), do: Process.cancel_timer(ref)
  defp cancel_timer(_timer), do: :ok

  defp same_probe?(%Camera{} = camera, source, ffmpeg_input_args) do
    camera.source == source and camera.ffmpeg_input_args == ffmpeg_input_args
  end

  defp ffprobe_still_failed?(camera_name) do
    case FFprobeStore.summary(camera_name) do
      %{status: "error"} -> true
      _other -> false
    end
  end
end
