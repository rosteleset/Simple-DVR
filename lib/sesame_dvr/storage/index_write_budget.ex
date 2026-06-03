defmodule SesameDvr.Storage.IndexWriteBudget do
  @moduledoc false

  def new(max_bytes) when is_integer(max_bytes) and max_bytes > 0 do
    %{max_bytes: max_bytes, counter: :counters.new(1, [])}
  end

  def new(_disabled), do: nil

  def written_bytes(%{counter: counter}), do: :counters.get(counter, 1)
  def written_bytes(_budget), do: 0

  def charge(opts, phase, bytes) when is_list(opts) and is_integer(bytes) and bytes >= 0 do
    opts
    |> Keyword.get(:index_write_budget)
    |> charge_budget(phase, bytes)
  end

  def charge(_opts, _phase, _bytes), do: :ok

  defp charge_budget(%{max_bytes: max_bytes, counter: counter}, phase, bytes)
       when is_integer(max_bytes) and max_bytes > 0 do
    written_bytes = :counters.get(counter, 1)
    next_bytes = written_bytes + bytes

    if next_bytes <= max_bytes do
      :counters.add(counter, 1, bytes)
      :ok
    else
      {:error,
       {:budget_exhausted,
        %{
          phase: phase,
          written_bytes: written_bytes,
          write_bytes: bytes,
          would_write_bytes: next_bytes,
          max_written_bytes: max_bytes
        }}}
    end
  end

  defp charge_budget(_budget, _phase, _bytes), do: :ok
end
