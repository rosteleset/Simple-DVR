defmodule SimpleMediaServer.Camera.RuntimeState do
  @moduledoc false

  use Agent

  @type override :: :started | :stopped

  def start_link(_opts) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def get(camera_name) when is_binary(camera_name) do
    Agent.get(__MODULE__, &Map.get(&1, camera_name))
  end

  def set(camera_name, override)
      when is_binary(camera_name) and override in [:started, :stopped] do
    Agent.update(__MODULE__, &Map.put(&1, camera_name, override))
  end

  def clear(camera_name) when is_binary(camera_name) do
    Agent.update(__MODULE__, &Map.delete(&1, camera_name))
  end

  def runtime_enabled?(camera_name, config_enabled)
      when is_binary(camera_name) and is_boolean(config_enabled) do
    case get(camera_name) do
      :started -> true
      :stopped -> false
      _other -> config_enabled
    end
  end
end
