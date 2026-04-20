defmodule SimpleMediaServer.Camera.Manager do
  @moduledoc false

  alias SimpleMediaServer.Config.Camera

  def ensure_started(%Camera{} = camera) do
    child_spec = {SimpleMediaServer.Camera.Supervisor, camera}

    case DynamicSupervisor.start_child(SimpleMediaServer.CameraDynamicSupervisor, child_spec) do
      {:ok, _pid} -> :ok
      {:error, {:already_started, _pid}} -> :ok
      {:error, :already_present} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end
end
