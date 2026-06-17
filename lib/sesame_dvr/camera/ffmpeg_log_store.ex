defmodule SesameDvr.Camera.FFmpegLogStore do
  @moduledoc false

  use GenServer

  @default_limit 300
  @max_entries 500
  @max_warning_entries 200
  @max_message_bytes 4_000
  @max_stream_bytes 256_000
  @max_warning_stream_bytes 96_000
  @hibernate_after_ms 5_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{seq: 0, streams: %{}, warnings: %{}},
      name: __MODULE__,
      hibernate_after: @hibernate_after_ms
    )
  end

  def append(camera_name, level, message, meta \\ %{})
      when is_binary(camera_name) and is_binary(message) do
    if SesameDvr.ffmpeg_log_store_enabled?() do
      GenServer.cast(__MODULE__, {:append, camera_name, entry(level, message, meta)})
    end

    :ok
  end

  def append_many(camera_name, entries, meta \\ %{})
      when is_binary(camera_name) and is_list(entries) do
    normalized =
      entries
      |> Enum.map(&normalize_entry(&1, meta))
      |> Enum.reject(&is_nil/1)

    if SesameDvr.ffmpeg_log_store_enabled?() and normalized != [] do
      GenServer.cast(__MODULE__, {:append_many, camera_name, normalized})
    end

    :ok
  end

  def list(camera_name, limit \\ @default_limit) when is_binary(camera_name) do
    if SesameDvr.ffmpeg_log_store_enabled?() do
      GenServer.call(__MODULE__, {:list, camera_name, normalize_limit(limit)})
    else
      []
    end
  end

  def clear(camera_name) when is_binary(camera_name) do
    GenServer.cast(__MODULE__, {:clear, camera_name})
  end

  def recent_warnings(camera_names, window_seconds)
      when is_list(camera_names) and is_integer(window_seconds) do
    if SesameDvr.ffmpeg_log_store_enabled?() do
      GenServer.call(__MODULE__, {:recent_warnings, camera_names, window_seconds}, 1_000)
    else
      %{}
    end
  catch
    :exit, _reason -> %{}
  end

  @impl true
  def init(state) do
    Process.flag(:fullsweep_after, 10)
    {:ok, state, :hibernate}
  end

  @impl true
  def handle_cast({:append, camera_name, entry}, state) do
    {:noreply, append_entries(state, camera_name, [entry])}
  end

  @impl true
  def handle_cast({:append_many, camera_name, entries}, state) do
    {:noreply, append_entries(state, camera_name, entries)}
  end

  @impl true
  def handle_cast({:clear, camera_name}, state) do
    next_state =
      state
      |> Map.put(:streams, state |> Map.get(:streams, %{}) |> Map.delete(camera_name))
      |> Map.put(:warnings, state |> Map.get(:warnings, %{}) |> Map.delete(camera_name))

    {:noreply, next_state, :hibernate}
  end

  @impl true
  def handle_call({:list, camera_name, limit}, _from, state) do
    logs =
      state.streams
      |> Map.get(camera_name, [])
      |> stream_entries()
      |> Enum.take(limit)
      |> Enum.reverse()

    {:reply, logs, state}
  end

  @impl true
  def handle_call({:recent_warnings, camera_names, window_seconds}, _from, state) do
    cutoff_unix = System.system_time(:second) - max(window_seconds, 1)

    summaries =
      camera_names
      |> Enum.uniq()
      |> Enum.reduce(%{}, fn camera_name, acc ->
        entries =
          state
          |> Map.get(:warnings, %{})
          |> Map.get(camera_name, [])
          |> warning_entries()
          |> Enum.filter(&recent_warning_entry?(&1, cutoff_unix))

        case warning_summary(entries) do
          nil -> acc
          summary -> Map.put(acc, camera_name, summary)
        end
      end)

    {:reply, summaries, state}
  end

  defp append_entries(state, camera_name, entries) do
    {stamped, next_seq} =
      Enum.map_reduce(entries, state.seq, fn entry, seq ->
        next = seq + 1

        stamped_entry =
          entry
          |> Map.put(:seq, next)
          |> Map.put(:timestamp, DateTime.utc_now() |> DateTime.to_iso8601())

        {stamped_entry, next}
      end)

    stamped_cells =
      stamped
      |> Enum.reverse()
      |> Enum.map(&{&1, term_size_bytes(&1)})

    streams =
      Map.update(
        Map.get(state, :streams, %{}),
        camera_name,
        trim_stream(stamped_cells),
        fn existing ->
          stamped_cells ++ stream_cells(existing)
        end
      )
      |> Map.update!(camera_name, &trim_stream/1)

    warnings =
      state
      |> Map.get(:warnings, %{})
      |> append_warning_entries(camera_name, stamped_cells)

    state
    |> Map.put(:seq, next_seq)
    |> Map.put(:streams, streams)
    |> Map.put(:warnings, warnings)
  end

  defp stream_entries(%{entries: entries}) when is_list(entries),
    do: Enum.map(entries, &entry_from_cell/1)

  defp stream_entries(entries) when is_list(entries), do: Enum.map(entries, &entry_from_cell/1)
  defp stream_entries(_entries), do: []

  defp stream_cells(%{entries: entries}) when is_list(entries),
    do: Enum.map(entries, &normalize_entry_cell/1)

  defp stream_cells(entries) when is_list(entries), do: Enum.map(entries, &normalize_entry_cell/1)
  defp stream_cells(_entries), do: []

  defp trim_stream(entries) when is_list(entries) do
    {trimmed, bytes, _count} =
      entries
      |> Enum.reduce_while({[], 0, 0}, fn cell, {acc, total_bytes, count} ->
        {entry, bytes} = normalize_entry_cell(cell)

        if count == 0 or (count < @max_entries and total_bytes + bytes <= @max_stream_bytes) do
          {:cont, {[{entry, bytes} | acc], total_bytes + bytes, count + 1}}
        else
          {:halt, {acc, total_bytes, count}}
        end
      end)

    %{entries: Enum.reverse(trimmed), bytes: bytes}
  end

  defp trim_stream(%{entries: entries}), do: trim_stream(entries)
  defp trim_stream(_entries), do: %{entries: [], bytes: 0}

  defp append_warning_entries(warnings, camera_name, stamped_cells) do
    new_warning_cells =
      stamped_cells
      |> Enum.filter(fn {entry, _bytes} ->
        warning_level?(Map.get(entry, :level) || Map.get(entry, "level"))
      end)

    if new_warning_cells == [] do
      warnings
    else
      warnings
      |> Map.update(camera_name, trim_warning_stream(new_warning_cells), fn existing ->
        new_warning_cells ++ warning_cells(existing)
      end)
      |> Map.update!(camera_name, &trim_warning_stream/1)
    end
  end

  defp warning_entries(%{entries: entries}) when is_list(entries),
    do: Enum.map(entries, &entry_from_cell/1)

  defp warning_entries(entries) when is_list(entries), do: Enum.map(entries, &entry_from_cell/1)
  defp warning_entries(_entries), do: []

  defp warning_cells(%{entries: entries}) when is_list(entries),
    do: Enum.map(entries, &normalize_entry_cell/1)

  defp warning_cells(entries) when is_list(entries),
    do: Enum.map(entries, &normalize_entry_cell/1)

  defp warning_cells(_entries), do: []

  defp trim_warning_stream(entries) when is_list(entries) do
    {trimmed, bytes, _count} =
      entries
      |> Enum.reduce_while({[], 0, 0}, fn cell, {acc, total_bytes, count} ->
        {entry, bytes} = normalize_entry_cell(cell)

        if count == 0 or
             (count < @max_warning_entries and total_bytes + bytes <= @max_warning_stream_bytes) do
          {:cont, {[{entry, bytes} | acc], total_bytes + bytes, count + 1}}
        else
          {:halt, {acc, total_bytes, count}}
        end
      end)

    %{entries: Enum.reverse(trimmed), bytes: bytes}
  end

  defp trim_warning_stream(%{entries: entries}), do: trim_warning_stream(entries)
  defp trim_warning_stream(_entries), do: %{entries: [], bytes: 0}

  defp normalize_entry(%{message: message} = raw, meta) when is_binary(message) do
    level = Map.get(raw, :level) || Map.get(raw, "level") || :info

    entry(level, message, Map.merge(meta, Map.drop(raw, [:level, :message, "level", "message"])))
  end

  defp normalize_entry({level, message}, meta) when is_binary(message) do
    entry(level, message, meta)
  end

  defp normalize_entry(message, meta) when is_binary(message) do
    entry(:info, message, meta)
  end

  defp normalize_entry(_entry, _meta), do: nil

  defp entry(level, message, meta) do
    meta
    |> normalize_meta()
    |> Map.merge(%{
      level: normalize_level(level),
      message: truncate_message(message)
    })
  end

  defp normalize_meta(meta) when is_map(meta), do: meta
  defp normalize_meta(_meta), do: %{}

  defp normalize_level(level) when is_atom(level), do: Atom.to_string(level)
  defp normalize_level(level) when is_binary(level), do: level
  defp normalize_level(_level), do: "info"

  defp recent_warning_entry?(entry, cutoff_unix) when is_map(entry) do
    warning_level?(Map.get(entry, :level) || Map.get(entry, "level")) and
      entry_unix(entry) >= cutoff_unix
  end

  defp recent_warning_entry?(_entry, _cutoff_unix), do: false

  defp warning_level?(level) when is_binary(level) do
    level |> String.downcase() |> then(&(&1 in ["warn", "warning", "error"]))
  end

  defp warning_level?(level) when is_atom(level), do: warning_level?(Atom.to_string(level))
  defp warning_level?(_level), do: false

  defp warning_summary([]), do: nil

  defp warning_summary(entries) do
    latest = Enum.max_by(entries, &entry_unix/1, fn -> nil end)
    sources = warning_sources(entries)

    %{
      active: true,
      count: length(entries),
      source: Enum.join(sources, ","),
      sources: sources,
      lastAt: Map.get(latest, :timestamp) || Map.get(latest, "timestamp"),
      lastAtUnix: entry_unix(latest),
      lastLevel: Map.get(latest, :level) || Map.get(latest, "level"),
      lastMessage: Map.get(latest, :message) || Map.get(latest, "message")
    }
  end

  defp entry_unix(nil), do: 0

  defp entry_unix(entry) when is_map(entry) do
    case DateTime.from_iso8601(
           to_string(Map.get(entry, :timestamp) || Map.get(entry, "timestamp") || "")
         ) do
      {:ok, datetime, _offset} -> DateTime.to_unix(datetime)
      _other -> 0
    end
  end

  defp entry_unix(_entry), do: 0

  defp warning_sources(entries) do
    entries
    |> Enum.map(&(Map.get(&1, :source) || Map.get(&1, "source") || "ffmpeg"))
    |> Enum.map(&to_string/1)
    |> Enum.map(&String.trim/1)
    |> Enum.reject(&(&1 == ""))
    |> Enum.uniq()
  end

  defp normalize_limit(limit) when is_binary(limit) do
    case Integer.parse(limit) do
      {number, ""} -> normalize_limit(number)
      _other -> @default_limit
    end
  end

  defp normalize_limit(limit) when is_integer(limit) do
    limit
    |> max(1)
    |> min(@max_entries)
  end

  defp normalize_limit(_limit), do: @default_limit

  defp truncate_message(message) when byte_size(message) <= @max_message_bytes, do: message

  defp truncate_message(message) do
    String.slice(message, 0, @max_message_bytes) <> "..."
  end

  defp normalize_entry_cell({entry, bytes}) when is_integer(bytes) and bytes >= 0 do
    {entry, bytes}
  end

  defp normalize_entry_cell(entry), do: {entry, term_size_bytes(entry)}

  defp entry_from_cell({entry, bytes}) when is_integer(bytes), do: entry
  defp entry_from_cell(entry), do: entry

  defp term_size_bytes(term) do
    :erlang.external_size(term)
  rescue
    _error -> :erts_debug.flat_size(term) * :erlang.system_info(:wordsize)
  end
end
