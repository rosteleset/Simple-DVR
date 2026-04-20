defmodule SimpleMediaServer.DVR.SegmentIndex do
  @moduledoc false

  use GenServer

  @day_dir_regex ~r/^\d{4}-\d{2}-\d{2}$/
  @hour_dir_regex ~r/^\d{2}$/

  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.DVR.RangeBuilder
  alias SimpleMediaServer.DVR.Timestamps
  alias SimpleMediaServer.Names

  def start_link(%Camera{} = camera) do
    GenServer.start_link(__MODULE__, camera, name: Names.segment_index(camera.name))
  end

  def snapshot(camera_name) when is_binary(camera_name) do
    GenServer.call(Names.segment_index(camera_name), :snapshot)
  end

  def live_entries(camera_name, window)
      when is_binary(camera_name) and is_integer(window) and window >= 0 do
    GenServer.call(Names.segment_index(camera_name), {:live_entries, window})
  end

  def entries_in_range(camera_name, from_unix, to_unix)
      when is_binary(camera_name) and is_integer(from_unix) and from_unix >= 0 and
             is_integer(to_unix) and to_unix >= 0 do
    GenServer.call(Names.segment_index(camera_name), {:entries_in_range, from_unix, to_unix})
  end

  def latest_entry(camera_name) when is_binary(camera_name) do
    GenServer.call(Names.segment_index(camera_name), :latest_entry)
  end

  def ranges(camera_name) when is_binary(camera_name) do
    GenServer.call(Names.segment_index(camera_name), :ranges)
  end

  @impl true
  def init(%Camera{} = camera) do
    config = Store.get()
    camera_path = Path.join(config.dvr_root, camera.name)

    state = %{
      camera: camera,
      camera_path: camera_path,
      dvr_root: config.dvr_root,
      segment_duration: config.segment_duration,
      refresh_interval_ms: SimpleMediaServer.segment_index_refresh_ms(),
      full_refresh_interval_ms: SimpleMediaServer.segment_index_full_refresh_ms(),
      historical_entries: [],
      historical_ranges: nil,
      recent_hour_entries: %{},
      recent_hour_keys: [],
      entries: [],
      entries_tuple: {},
      total_count: 0,
      latest_entry: nil,
      ranges: nil,
      last_full_refresh_ms: 0,
      refresh_in_progress: false
    }

    send(self(), :refresh)
    {:ok, state}
  end

  @impl true
  def handle_call(:snapshot, _from, state) do
    {:reply, %{entries: state.entries, ranges: state.ranges, total_count: state.total_count},
     state}
  end

  @impl true
  def handle_call({:live_entries, window}, _from, state) do
    entries = take_last_entries(state.entries_tuple, state.total_count, window)
    {:reply, %{entries: entries, total_count: state.total_count}, state}
  end

  @impl true
  def handle_call({:entries_in_range, from_unix, to_unix}, _from, state) do
    {:reply, entries_in_range(state.entries_tuple, state.total_count, from_unix, to_unix), state}
  end

  @impl true
  def handle_call(:latest_entry, _from, state) do
    {:reply, state.latest_entry, state}
  end

  @impl true
  def handle_call(:ranges, _from, state) do
    {:reply, state.ranges, state}
  end

  @impl true
  def handle_info(:refresh, %{refresh_in_progress: true} = state) do
    {:noreply, state}
  end

  @impl true
  def handle_info(:refresh, state) do
    parent = self()
    current_state = state

    Task.start(fn ->
      now_ms = System.monotonic_time(:millisecond)

      refresh =
        if full_refresh_due?(current_state, now_ms) do
          perform_full_refresh(current_state, now_ms)
        else
          perform_incremental_refresh(current_state, now_ms)
        end

      send(parent, {:refresh_complete, refresh})
    end)

    {:noreply, %{state | refresh_in_progress: true}}
  end

  @impl true
  def handle_info({:refresh_complete, refresh}, state) do
    next_state =
      case refresh do
        {:full, data} -> apply_full_refresh(state, data)
        {:incremental, data} -> apply_incremental_refresh(state, data)
      end

    schedule_refresh(next_state.refresh_interval_ms)
    {:noreply, %{next_state | refresh_in_progress: false}}
  end

  defp full_refresh_due?(%{last_full_refresh_ms: 0}, _now_ms), do: true

  defp full_refresh_due?(state, now_ms) do
    now_ms - state.last_full_refresh_ms >= state.full_refresh_interval_ms
  end

  defp perform_full_refresh(state, now_ms) do
    recent_hour_keys = recent_hour_keys()
    hour_entries = scan_all_hour_entries(state.camera_path)

    {recent_hour_entries, historical_hour_entries} =
      split_hour_entries(hour_entries, recent_hour_keys)

    historical_entries = flatten_hour_entries(historical_hour_entries)
    historical_ranges = RangeBuilder.from_entries(historical_entries, state.segment_duration)

    {:full,
     %{
       historical_entries: historical_entries,
       historical_ranges: historical_ranges,
       recent_hour_entries: recent_hour_entries,
       recent_hour_keys: recent_hour_keys,
       last_full_refresh_ms: now_ms
     }}
  end

  defp perform_incremental_refresh(state, now_ms) do
    recent_hour_keys = recent_hour_keys()
    recent_hour_entries = scan_recent_hour_entries(state.camera_path, recent_hour_keys)

    {:incremental,
     %{
       recent_hour_entries: recent_hour_entries,
       recent_hour_keys: recent_hour_keys,
       refreshed_at_ms: now_ms
     }}
  end

  defp apply_full_refresh(state, data) do
    combined =
      combine_entries_and_ranges(
        data.historical_entries,
        data.historical_ranges,
        data.recent_hour_entries,
        state.segment_duration
      )

    %{
      state
      | historical_entries: data.historical_entries,
        historical_ranges: data.historical_ranges,
        recent_hour_entries: data.recent_hour_entries,
        recent_hour_keys: data.recent_hour_keys,
        entries: combined.entries,
        entries_tuple: combined.entries_tuple,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges,
        last_full_refresh_ms: data.last_full_refresh_ms
    }
  end

  defp apply_incremental_refresh(state, data) do
    dropped_hour_entries =
      state.recent_hour_entries
      |> Map.take(state.recent_hour_keys -- data.recent_hour_keys)
      |> flatten_hour_entries()

    historical_entries = state.historical_entries ++ dropped_hour_entries

    historical_ranges =
      merge_ranges(state.historical_ranges, dropped_hour_entries, state.segment_duration)

    combined =
      combine_entries_and_ranges(
        historical_entries,
        historical_ranges,
        data.recent_hour_entries,
        state.segment_duration
      )

    %{
      state
      | historical_entries: historical_entries,
        historical_ranges: historical_ranges,
        recent_hour_entries: data.recent_hour_entries,
        recent_hour_keys: data.recent_hour_keys,
        entries: combined.entries,
        entries_tuple: combined.entries_tuple,
        total_count: combined.total_count,
        latest_entry: combined.latest_entry,
        ranges: combined.ranges
    }
  end

  defp combine_entries_and_ranges(
         historical_entries,
         historical_ranges,
         recent_hour_entries,
         segment_duration
       ) do
    recent_entries = flatten_hour_entries(recent_hour_entries)
    entries = historical_entries ++ recent_entries

    %{
      entries: entries,
      entries_tuple: List.to_tuple(entries),
      total_count: length(entries),
      latest_entry: latest_entry(historical_entries, recent_entries),
      ranges: merge_ranges(historical_ranges, recent_entries, segment_duration)
    }
  end

  defp latest_entry(_historical_entries, recent_entries) when recent_entries != [] do
    List.last(recent_entries)
  end

  defp latest_entry(historical_entries, _recent_entries), do: List.last(historical_entries)

  defp merge_ranges(nil, entries, segment_duration),
    do: RangeBuilder.from_entries(entries, segment_duration)

  defp merge_ranges(ranges, [], _segment_duration), do: ranges

  defp merge_ranges(ranges, entries, segment_duration) do
    recent_ranges = RangeBuilder.from_entries(entries, segment_duration)

    case {ranges, recent_ranges} do
      {nil, _other} ->
        recent_ranges

      {_other, nil} ->
        ranges

      {base_ranges, [first_recent | tail_recent]} ->
        {leading_ranges, [last_base]} = Enum.split(base_ranges, length(base_ranges) - 1)
        last_base_segment_start = last_base.from + last_base.duration - segment_duration

        if first_recent.from - last_base_segment_start > segment_duration * 1.5 do
          base_ranges ++ [first_recent | tail_recent]
        else
          merged_last = %{
            from: last_base.from,
            duration: first_recent.from + first_recent.duration - last_base.from
          }

          leading_ranges ++ [merged_last | tail_recent]
        end
    end
  end

  defp scan_all_hour_entries(camera_path) do
    if File.dir?(camera_path) do
      camera_path
      |> safe_ls()
      |> Enum.reduce(%{}, fn day_name, acc ->
        day_path = Path.join(camera_path, day_name)

        if File.dir?(day_path) and String.match?(day_name, @day_dir_regex) do
          day_path
          |> safe_ls()
          |> Enum.reduce(acc, fn hour_name, day_acc ->
            if File.dir?(Path.join(day_path, hour_name)) and
                 String.match?(hour_name, @hour_dir_regex) do
              put_hour_entries(day_acc, scan_hour_dir(camera_path, day_name, hour_name))
            else
              day_acc
            end
          end)
        else
          acc
        end
      end)
    else
      %{}
    end
  end

  defp scan_recent_hour_entries(camera_path, recent_hour_keys) do
    recent_hour_keys
    |> Enum.reduce(%{}, fn hour_key, acc ->
      case String.split(hour_key, "/", parts: 2) do
        [day_name, hour_name] ->
          put_hour_entries(acc, scan_hour_dir(camera_path, day_name, hour_name))

        _other ->
          acc
      end
    end)
  end

  defp split_hour_entries(hour_entries, selected_keys) do
    selected = MapSet.new(selected_keys)

    Enum.reduce(hour_entries, {%{}, %{}}, fn {hour_key, entries}, {selected_acc, rest_acc} ->
      if MapSet.member?(selected, hour_key) do
        {Map.put(selected_acc, hour_key, entries), rest_acc}
      else
        {selected_acc, Map.put(rest_acc, hour_key, entries)}
      end
    end)
  end

  defp flatten_hour_entries(hour_entries) do
    hour_entries
    |> Map.keys()
    |> Enum.sort()
    |> Enum.flat_map(&Map.fetch!(hour_entries, &1))
  end

  defp put_hour_entries(acc, {hour_key, []}), do: Map.delete(acc, hour_key)
  defp put_hour_entries(acc, {hour_key, entries}), do: Map.put(acc, hour_key, entries)

  defp scan_hour_dir(camera_path, day_name, hour_name) do
    hour_key = "#{day_name}/#{hour_name}"
    hour_path = Path.join([camera_path, day_name, hour_name])

    entries =
      if File.dir?(hour_path) do
        scan_hour_entries(hour_path, day_name, hour_name)
      else
        []
      end

    {hour_key, entries}
  end

  defp scan_hour_entries(hour_path, day_name, hour_name) do
    hour_path
    |> safe_ls()
    |> Enum.reduce([], fn filename, acc ->
      full_path = Path.join(hour_path, filename)

      case {File.regular?(full_path), Timestamps.parse_segment_filename(filename)} do
        {true, {:ok, unix}} ->
          relative = Path.join([day_name, hour_name, filename])
          [%{relative: relative, full_path: full_path, unix: unix} | acc]

        _other ->
          acc
      end
    end)
    |> Enum.sort_by(& &1.relative)
  end

  defp recent_hour_keys do
    now = NaiveDateTime.local_now() |> NaiveDateTime.truncate(:second)

    [NaiveDateTime.add(now, -3_600, :second), now]
    |> Enum.map(&hour_key/1)
    |> Enum.uniq()
  end

  defp hour_key(%NaiveDateTime{} = naive) do
    date =
      naive
      |> NaiveDateTime.to_date()
      |> Date.to_iso8601()

    hour =
      naive
      |> Map.fetch!(:hour)
      |> Integer.to_string()
      |> String.pad_leading(2, "0")

    "#{date}/#{hour}"
  end

  defp safe_ls(path) do
    case File.ls(path) do
      {:ok, entries} -> Enum.sort(entries)
      {:error, _reason} -> []
    end
  end

  defp take_last_entries(_entries_tuple, _total_count, 0), do: []
  defp take_last_entries(_entries_tuple, 0, _window), do: []

  defp take_last_entries(entries_tuple, total_count, window) do
    start_index = max(total_count - window, 0)
    tuple_slice(entries_tuple, start_index, total_count - start_index)
  end

  defp entries_in_range(_entries_tuple, 0, _from_unix, _to_unix), do: []

  defp entries_in_range(entries_tuple, total_count, from_unix, to_unix) do
    start_index = lower_bound(entries_tuple, total_count, from_unix)
    end_index = upper_bound(entries_tuple, total_count, to_unix)
    tuple_slice(entries_tuple, start_index, end_index - start_index)
  end

  defp tuple_slice(_entries_tuple, _start_index, count) when count <= 0, do: []

  defp tuple_slice(entries_tuple, start_index, count) do
    do_tuple_slice(entries_tuple, start_index, start_index + count - 1, [])
  end

  defp do_tuple_slice(_entries_tuple, index, last_index, acc) when index > last_index do
    Enum.reverse(acc)
  end

  defp do_tuple_slice(entries_tuple, index, last_index, acc) do
    do_tuple_slice(entries_tuple, index + 1, last_index, [elem(entries_tuple, index) | acc])
  end

  defp lower_bound(entries_tuple, total_count, target_unix) do
    do_lower_bound(entries_tuple, 0, total_count, target_unix)
  end

  defp do_lower_bound(_entries_tuple, left, right, _target_unix) when left >= right, do: left

  defp do_lower_bound(entries_tuple, left, right, target_unix) do
    mid = div(left + right, 2)

    if entries_tuple |> elem(mid) |> Map.fetch!(:unix) < target_unix do
      do_lower_bound(entries_tuple, mid + 1, right, target_unix)
    else
      do_lower_bound(entries_tuple, left, mid, target_unix)
    end
  end

  defp upper_bound(entries_tuple, total_count, target_unix) do
    do_upper_bound(entries_tuple, 0, total_count, target_unix)
  end

  defp do_upper_bound(_entries_tuple, left, right, _target_unix) when left >= right, do: left

  defp do_upper_bound(entries_tuple, left, right, target_unix) do
    mid = div(left + right, 2)

    if entries_tuple |> elem(mid) |> Map.fetch!(:unix) <= target_unix do
      do_upper_bound(entries_tuple, mid + 1, right, target_unix)
    else
      do_upper_bound(entries_tuple, left, mid, target_unix)
    end
  end

  defp schedule_refresh(interval_ms) do
    Process.send_after(self(), :refresh, interval_ms)
  end
end
