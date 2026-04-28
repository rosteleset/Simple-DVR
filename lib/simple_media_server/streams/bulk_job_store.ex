defmodule SimpleMediaServer.Streams.BulkJobStore do
  @moduledoc false

  use GenServer

  @max_jobs 200

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, jobs: %{}, order: []}, name: __MODULE__)
  end

  def create(action, names) when is_binary(action) and is_list(names) do
    GenServer.call(__MODULE__, {:create, action, names})
  end

  def get(id) when is_binary(id) do
    GenServer.call(__MODULE__, {:get, id})
  end

  def mark_running(id) when is_binary(id) do
    GenServer.cast(__MODULE__, {:mark_running, id})
    :ok
  end

  def append_result(id, result) when is_binary(id) and is_map(result) do
    GenServer.cast(__MODULE__, {:append_result, id, result})
    :ok
  end

  def finish(id) when is_binary(id) do
    GenServer.cast(__MODULE__, {:finish, id})
    :ok
  end

  def fail(id, reason) when is_binary(id) do
    GenServer.cast(__MODULE__, {:fail, id, inspect(reason)})
    :ok
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_call({:create, action, names}, _from, state) do
    seq = state.seq + 1
    id = "bulk-" <> Integer.to_string(seq)

    job = %{
      id: id,
      action: action,
      names: names,
      status: "queued",
      total: length(names),
      completed: 0,
      ok: 0,
      failed: 0,
      results: [],
      error: nil,
      createdAt: timestamp(),
      startedAt: nil,
      finishedAt: nil,
      pollUrl: "/api/streams/bulk/#{id}"
    }

    state =
      %{state | seq: seq, jobs: Map.put(state.jobs, id, job), order: [id | state.order]}
      |> trim_jobs()

    {:reply, {:ok, snapshot(job)}, state}
  end

  @impl true
  def handle_call({:get, id}, _from, state) do
    case Map.fetch(state.jobs, id) do
      {:ok, job} -> {:reply, {:ok, snapshot(job)}, state}
      :error -> {:reply, {:error, :bulk_job_not_found}, state}
    end
  end

  @impl true
  def handle_cast({:mark_running, id}, state) do
    {:noreply,
     update_job(state, id, fn job ->
       %{job | status: "running", startedAt: job.startedAt || timestamp()}
     end)}
  end

  @impl true
  def handle_cast({:append_result, id, result}, state) do
    {:noreply,
     update_job(state, id, fn job ->
       status = result_status(result)

       %{
         job
         | status: running_status(job.status),
           startedAt: job.startedAt || timestamp(),
           completed: job.completed + 1,
           ok: job.ok + if(status == "ok", do: 1, else: 0),
           failed: job.failed + if(status == "ok", do: 0, else: 1),
           results: [result | job.results]
       }
     end)}
  end

  @impl true
  def handle_cast({:finish, id}, state) do
    {:noreply,
     update_job(state, id, fn job ->
       %{job | status: "completed", finishedAt: timestamp()}
     end)}
  end

  @impl true
  def handle_cast({:fail, id, reason}, state) do
    {:noreply,
     update_job(state, id, fn job ->
       %{job | status: "failed", error: reason, finishedAt: timestamp()}
     end)}
  end

  defp update_job(state, id, fun) do
    case Map.fetch(state.jobs, id) do
      {:ok, job} -> %{state | jobs: Map.put(state.jobs, id, fun.(job))}
      :error -> state
    end
  end

  defp running_status("queued"), do: "running"
  defp running_status(status), do: status

  defp result_status(result), do: Map.get(result, :status) || Map.get(result, "status")

  defp snapshot(job) do
    %{job | results: Enum.reverse(job.results)}
  end

  defp trim_jobs(%{order: order, jobs: jobs} = state) do
    kept_ids = Enum.take(order, @max_jobs)
    kept = MapSet.new(kept_ids)

    %{
      state
      | order: kept_ids,
        jobs: Map.filter(jobs, fn {id, _job} -> MapSet.member?(kept, id) end)
    }
  end

  defp timestamp do
    DateTime.utc_now() |> DateTime.to_iso8601()
  end
end
