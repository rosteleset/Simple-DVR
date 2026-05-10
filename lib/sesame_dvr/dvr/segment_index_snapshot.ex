defmodule SesameDvr.DVR.SegmentIndexSnapshot do
  @moduledoc false

  alias SesameDvr.DVR.StorageLayout

  @version 1
  @filename ".segment_index.term"

  def load(camera_path, camera_name, dvr_root, segment_duration) do
    snapshot_path = path(camera_path)

    with {:ok, body} <- File.read(snapshot_path),
         {:ok, snapshot} <- decode(body),
         :ok <- validate(snapshot, camera_name, dvr_root, segment_duration) do
      {:ok,
       %{
         entries: decode_entries(snapshot.entries, camera_path),
         hour_metadata: snapshot.hour_metadata
       }}
    else
      _other -> :error
    end
  end

  def save(
        camera_path,
        camera_name,
        dvr_root,
        segment_duration,
        entries,
        hour_metadata,
        opts \\ []
      ) do
    snapshot_path = path(camera_path)
    tmp_path = snapshot_path <> ".tmp"
    compression_level = Keyword.get(opts, :compression_level, 6)

    payload =
      %{
        version: @version,
        camera_name: camera_name,
        dvr_root: dvr_root,
        segment_duration: segment_duration,
        saved_at_unix: System.system_time(:second),
        entries: encode_entries(entries),
        hour_metadata: hour_metadata
      }
      |> encode_payload(compression_level)

    with :ok <- File.mkdir_p(camera_path),
         :ok <- File.write(tmp_path, payload),
         :ok <- File.rename(tmp_path, snapshot_path) do
      :ok
    else
      {:error, _reason} = error ->
        _ = File.rm(tmp_path)
        error
    end
  end

  def path(camera_path), do: Path.join(camera_path, @filename)

  defp encode_payload(payload, compression_level)
       when is_integer(compression_level) and compression_level > 0 do
    :erlang.term_to_binary(payload, compressed: min(compression_level, 9))
  end

  defp encode_payload(payload, _compression_level) do
    :erlang.term_to_binary(payload)
  end

  defp decode(body) do
    # DVR-owned local snapshots may contain atoms that are not preloaded in a
    # fresh helper VM. Validate the decoded shape immediately after reading.
    case :erlang.binary_to_term(body) do
      %{version: @version} = snapshot -> {:ok, snapshot}
      _other -> :error
    end
  rescue
    ArgumentError -> :error
  end

  defp validate(
         %{
           camera_name: snapshot_camera_name,
           dvr_root: snapshot_dvr_root,
           segment_duration: snapshot_segment_duration,
           entries: entries,
           hour_metadata: hour_metadata
         },
         camera_name,
         dvr_root,
         segment_duration
       )
       when snapshot_camera_name == camera_name and snapshot_dvr_root == dvr_root and
              snapshot_segment_duration == segment_duration and is_list(entries) and
              is_map(hour_metadata) do
    :ok
  end

  defp validate(_snapshot, _camera_name, _dvr_root, _segment_duration), do: :error

  defp encode_entries(entries) do
    Enum.map(entries, fn %{relative: relative, unix: unix} = entry ->
      entry
      |> Map.take([:layout, :relative, :unix, :unix_ms, :hour_key, :duration])
      |> Map.merge(%{relative: relative, unix: unix})
      |> normalize_entry_duration()
    end)
  end

  defp decode_entries(entries, camera_path) do
    entries
    |> Enum.flat_map(fn
      %{relative: relative, unix: unix} = entry when is_binary(relative) and is_integer(unix) ->
        [decode_entry(entry, camera_path)]

      _other ->
        []
    end)
    |> Enum.sort_by(&StorageLayout.entry_sort_key/1)
  end

  defp decode_entry(%{relative: relative, unix: unix} = entry, camera_path) do
    base = %{
      relative: relative,
      full_path: Path.join(camera_path, relative),
      unix: unix
    }

    base
    |> Map.merge(Map.take(entry, [:layout, :unix_ms, :hour_key, :duration]))
    |> normalize_entry_duration()
    |> enrich_entry_from_relative()
  end

  defp normalize_entry_duration(%{duration: duration} = entry)
       when is_number(duration) and duration > 0 do
    entry
  end

  defp normalize_entry_duration(entry), do: Map.delete(entry, :duration)

  defp enrich_entry_from_relative(%{relative: relative} = entry) do
    case StorageLayout.segment_entry_from_relative(relative) do
      {:ok, parsed} ->
        parsed
        |> Map.take([:layout, :unix, :unix_ms, :hour_key])
        |> Map.merge(entry)

      :ignore ->
        entry
    end
  end
end
