defmodule SimpleMediaServer do
  @moduledoc false

  @default_port 3000
  @default_segment_index_refresh_ms 5_000
  @default_segment_index_full_refresh_ms 300_000

  def app_port do
    env_int("PORT") || Application.get_env(:simple_media_server, :port, @default_port)
  end

  def archive_base_url do
    "http://127.0.0.1:#{app_port()}"
  end

  def config_path do
    env_path("SIMPLE_MEDIA_SERVER_CONFIG_PATH") ||
      Application.get_env(
        :simple_media_server,
        :config_path,
        Path.join(File.cwd!(), "config.json")
      )
  end

  def segment_index_refresh_ms do
    env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_REFRESH_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_refresh_ms,
        @default_segment_index_refresh_ms
      )
  end

  def segment_index_full_refresh_ms do
    env_int("SIMPLE_MEDIA_SERVER_SEGMENT_INDEX_FULL_REFRESH_MS") ||
      Application.get_env(
        :simple_media_server,
        :segment_index_full_refresh_ms,
        @default_segment_index_full_refresh_ms
      )
  end

  defp env_int(name) do
    case System.get_env(name) do
      nil ->
        nil

      "" ->
        nil

      value ->
        case Integer.parse(value) do
          {int, ""} -> int
          _ -> nil
        end
    end
  end

  defp env_path(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
