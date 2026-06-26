defmodule SesameDvr.Web.StaticAsset do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.RawFileIO

  @cache_key {__MODULE__, :cache}
  @max_cache_entries 64
  @max_cache_bytes 5 * 1_024 * 1_024

  def send_no_cache(conn, priv_root, filename, content_type, source)
      when is_binary(priv_root) and is_binary(filename) and is_binary(content_type) do
    path = HotPatch.static_asset_path(priv_root, filename)

    case cached_body(path, source) do
      {:ok, body} ->
        conn
        |> put_resp_content_type(content_type)
        |> put_resp_header("cache-control", "no-cache")
        |> send_resp(200, body)

      :error ->
        send_resp(conn, 404, "Not found")
    end
  end

  defp cached_body(path, source) do
    with {:ok, %{type: :regular, size: size} = stat} when size <= @max_cache_bytes <-
           RawFileIO.stat(path, source: source),
         key <- cache_key(path, stat),
         :miss <- cache_get(key),
         {:ok, body} <- RawFileIO.read(path, source: source) do
      cache_put(key, body)
      {:ok, body}
    else
      {:hit, body} -> {:ok, body}
      _other -> :error
    end
  end

  defp cache_key(path, stat) do
    {path, Map.get(stat, :size), Map.get(stat, :mtime), Map.get(stat, :ctime)}
  end

  defp cache_get(key) do
    case :persistent_term.get(@cache_key, %{}) do
      %{^key => body} -> {:hit, body}
      _cache -> :miss
    end
  end

  defp cache_put(key, body) do
    cache = :persistent_term.get(@cache_key, %{})

    cache =
      if map_size(cache) >= @max_cache_entries do
        %{key => body}
      else
        Map.put(cache, key, body)
      end

    :persistent_term.put(@cache_key, cache)
  end
end
