defmodule SimpleMediaServer.DVR.EmsLiteMirrorStats do
  @moduledoc false

  use GenServer

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def record_success(camera_name, source_path, output_path)
      when is_binary(camera_name) and is_binary(source_path) and is_binary(output_path) do
    GenServer.cast(
      __MODULE__,
      {:success, camera_name, source_path, output_path, output_size(output_path)}
    )

    :ok
  catch
    :exit, _reason -> :ok
  end

  def record_failure(camera_name, source_path, reason)
      when is_binary(camera_name) and is_binary(source_path) do
    GenServer.cast(__MODULE__, {:failure, camera_name, source_path, inspect(reason)})
    :ok
  catch
    :exit, _reason -> :ok
  end

  def get(camera_name) when is_binary(camera_name) do
    GenServer.call(__MODULE__, {:get, camera_name})
  catch
    :exit, _reason -> default_stats()
  end

  def clear do
    GenServer.cast(__MODULE__, :clear)
    :ok
  catch
    :exit, _reason -> :ok
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_cast({:success, camera_name, source_path, output_path, output_bytes}, state) do
    current = Map.get(state, camera_name, default_stats())

    next =
      current
      |> Map.update!(:successCount, &(&1 + 1))
      |> Map.put(:lastSuccessAt, now_iso())
      |> Map.put(:lastSourcePath, source_path)
      |> Map.put(:lastOutputPath, output_path)
      |> Map.put(:lastOutputBytes, output_bytes)

    {:noreply, Map.put(state, camera_name, next)}
  end

  @impl true
  def handle_cast({:failure, camera_name, source_path, reason}, state) do
    current = Map.get(state, camera_name, default_stats())

    next =
      current
      |> Map.update!(:failureCount, &(&1 + 1))
      |> Map.put(:lastFailureAt, now_iso())
      |> Map.put(:lastSourcePath, source_path)
      |> Map.put(:lastError, reason)

    {:noreply, Map.put(state, camera_name, next)}
  end

  @impl true
  def handle_cast(:clear, _state) do
    {:noreply, %{}}
  end

  @impl true
  def handle_call({:get, camera_name}, _from, state) do
    {:reply, Map.get(state, camera_name, default_stats()), state}
  end

  defp default_stats do
    %{
      successCount: 0,
      failureCount: 0,
      lastSuccessAt: nil,
      lastFailureAt: nil,
      lastSourcePath: nil,
      lastOutputPath: nil,
      lastOutputBytes: nil,
      lastError: nil
    }
  end

  defp output_size(path) do
    case File.stat(path) do
      {:ok, %{size: size}} -> size
      {:error, _reason} -> nil
    end
  end

  defp now_iso do
    DateTime.utc_now()
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end
end
