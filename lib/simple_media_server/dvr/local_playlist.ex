defmodule SimpleMediaServer.DVR.LocalPlaylist do
  @moduledoc false

  @tail_bytes 128 * 1024

  def segment_duration(playlist_path, segment_path)
      when is_binary(playlist_path) and is_binary(segment_path) do
    with {:ok, contents, complete?} <- read_tail(playlist_path) do
      case find_segment_duration(contents, playlist_path, segment_path) do
        {:ok, duration} ->
          {:ok, duration}

        :error when complete? ->
          :error

        :error ->
          with {:ok, full_contents} <- File.read(playlist_path) do
            find_segment_duration(full_contents, playlist_path, segment_path)
          else
            _other -> :error
          end
      end
    else
      _other -> :error
    end
  end

  def segment_duration(_playlist_path, _segment_path), do: :error

  defp read_tail(path) do
    with {:ok, %{size: size}} <- File.stat(path),
         {:ok, file} <- :file.open(String.to_charlist(path), [:read, :binary]) do
      tail_size = min(size, @tail_bytes)
      offset = size - tail_size
      result = :file.pread(file, offset, tail_size)
      _ = :file.close(file)

      case result do
        {:ok, contents} -> {:ok, contents, offset == 0}
        _other -> :error
      end
    else
      _other -> :error
    end
  end

  defp find_segment_duration(contents, playlist_path, segment_path) do
    playlist_dir = Path.dirname(playlist_path)
    target_path = Path.expand(segment_path)

    contents
    |> String.split(~r/\r?\n/, trim: true)
    |> Enum.reduce_while(nil, fn line, pending_duration ->
      line = String.trim(line)

      cond do
        line == "" ->
          {:cont, pending_duration}

        String.starts_with?(line, "#EXTINF:") ->
          {:cont, parse_extinf(line)}

        String.starts_with?(line, "#") ->
          {:cont, pending_duration}

        segment_uri_matches?(line, playlist_dir, target_path) and duration?(pending_duration) ->
          {:halt, {:ok, pending_duration}}

        true ->
          {:cont, nil}
      end
    end)
    |> case do
      {:ok, duration} -> {:ok, duration}
      _other -> :error
    end
  end

  defp parse_extinf(line) do
    line
    |> String.trim_leading("#EXTINF:")
    |> String.split(",", parts: 2)
    |> hd()
    |> String.trim()
    |> Float.parse()
    |> case do
      {duration, _rest} when duration > 0 -> duration
      _other -> nil
    end
  end

  defp segment_uri_matches?(uri, playlist_dir, target_path) do
    uri
    |> strip_uri_suffix()
    |> uri_path()
    |> candidate_path(playlist_dir)
    |> case do
      nil -> false
      candidate -> Path.expand(candidate) == target_path
    end
  end

  defp strip_uri_suffix(uri) do
    uri
    |> String.split("#", parts: 2)
    |> hd()
    |> String.split("?", parts: 2)
    |> hd()
    |> String.trim()
  end

  defp uri_path(uri) do
    case URI.parse(uri) do
      %URI{scheme: scheme, path: path} when is_binary(scheme) and is_binary(path) ->
        URI.decode(path)

      _other ->
        URI.decode(uri)
    end
  rescue
    _error -> uri
  end

  defp candidate_path("", _playlist_dir), do: nil
  defp candidate_path(nil, _playlist_dir), do: nil

  defp candidate_path(path, playlist_dir) do
    case Path.type(path) do
      :absolute -> path
      :relative -> Path.join(playlist_dir, path)
      :volumerelative -> Path.join(playlist_dir, path)
    end
  end

  defp duration?(duration) when is_float(duration) and duration > 0, do: true
  defp duration?(_duration), do: false
end
