defmodule SimpleMediaServer.DVR.RangeBuilder do
  @moduledoc false

  def from_entries([], _segment_duration), do: nil

  def from_entries(entries, segment_duration) do
    {ranges, current_start, previous_ts} =
      Enum.reduce(entries, {[], nil, nil}, fn %{unix: unix},
                                              {ranges, current_start, previous_ts} ->
        cond do
          is_nil(current_start) ->
            {ranges, unix, unix}

          unix - previous_ts > segment_duration * 1.5 ->
            next_range = %{
              from: current_start,
              duration: previous_ts - current_start + segment_duration
            }

            {[next_range | ranges], unix, unix}

          true ->
            {ranges, current_start, unix}
        end
      end)

    last_range = %{
      from: current_start,
      duration: previous_ts - current_start + segment_duration
    }

    Enum.reverse([last_range | ranges])
  end
end
