defmodule SesameDvr.Web.PlaybackAuthCacheTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Web.PlaybackAuthCache

  test "coalesces concurrent positive auth checks and caches the result" do
    key = {:auth_backend, make_ref()}
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    tasks =
      for _index <- 1..10 do
        Task.async(fn ->
          PlaybackAuthCache.get_or_authorize(key, 1_000, fn ->
            Agent.update(counter, &(&1 + 1))
            Process.sleep(50)
            :ok
          end)
        end)
      end

    assert Enum.map(tasks, &Task.await(&1, 2_000)) == List.duplicate(:ok, 10)
    assert Agent.get(counter, & &1) == 1

    assert :ok =
             PlaybackAuthCache.get_or_authorize(key, 1_000, fn ->
               Agent.update(counter, &(&1 + 1))
               :ok
             end)

    assert Agent.get(counter, & &1) == 1
  end

  test "does not cache denied auth checks" do
    key = {:auth_backend_denied, make_ref()}
    {:ok, counter} = Agent.start_link(fn -> 0 end)

    auth_call = fn ->
      Agent.update(counter, &(&1 + 1))
      {:error, :denied}
    end

    assert {:error, :denied} = PlaybackAuthCache.get_or_authorize(key, 1_000, auth_call)
    assert {:error, :denied} = PlaybackAuthCache.get_or_authorize(key, 1_000, auth_call)
    assert Agent.get(counter, & &1) == 2
  end
end
