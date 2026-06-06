defmodule SesameDvr.Web.StaticLiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config.Camera
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSLiveRewriteStore
  alias SesameDvr.Web.PlaybackClientLimit

  @default_duration_ms 4_000

  def segment(conn, camera_name, resource) do
    conn = fetch_query_params(conn)

    with {:ok, _config, camera} <- ControllerHelpers.fetch_camera(camera_name),
         true <- static_image_live_only?(camera),
         :ok <- PlaybackClientLimit.authorize_hls(conn, camera),
         {:ok, sequence} <- parse_segment_resource(resource),
         {:ok, duration_ms, base_time_us, fragment_sequence} <-
           parse_segment_params(conn.query_params, camera.name, sequence),
         {:ok, data} <-
           FFmpegIngest.static_image_fmp4_segment(
             camera.name,
             camera.source,
             duration_ms / 1_000,
             div(base_time_us, 1_000),
             fragment_sequence
           ) do
      send_mp4_data(conn, data)
    else
      :error ->
        send_resp(conn, 404, "Not found")

      false ->
        send_resp(conn, 404, "Not found")

      {:error, :max_client_users_exceeded} ->
        ControllerHelpers.send_license_error(conn, :max_client_users_exceeded)

      {:error, reason} ->
        send_error(conn, reason)
    end
  end

  defp static_image_live_only?(%Camera{} = camera) do
    camera.archive_enabled == false and Camera.static_image?(camera)
  end

  defp parse_segment_resource(resource) when is_binary(resource) do
    case Regex.run(~r/^(\d+)\.(?:fmp4|mp4)$/, resource) do
      [_all, sequence] ->
        parse_non_negative_integer(sequence)

      _other ->
        {:error, :invalid_static_live_segment}
    end
  end

  defp parse_segment_resource(_resource), do: {:error, :invalid_static_live_segment}

  defp parse_segment_params(params, camera_name, sequence) do
    with {:ok, duration_ms} <- parse_positive_integer(Map.get(params, "dur_ms")),
         {:ok, base_time_us} <- parse_non_negative_integer(Map.get(params, "base_us")),
         {:ok, fragment_sequence} <- parse_fragment_sequence(Map.get(params, "frag_seq")) do
      {base_time_us, fragment_sequence} =
        case Map.get(params, "hls_session") do
          session_id when is_binary(session_id) and session_id != "" ->
            HLSLiveRewriteStore.resolve(camera_name, session_id, base_time_us, fragment_sequence)

          _other ->
            {base_time_us, fragment_sequence}
        end

      {:ok, duration_ms, base_time_us, fragment_sequence}
    else
      _other ->
        fallback_duration_ms = @default_duration_ms
        fallback_base_time_us = sequence * fallback_duration_ms * 1_000
        fallback_fragment_sequence = rem(sequence, 0x1_0000_0000)
        {:ok, fallback_duration_ms, fallback_base_time_us, fallback_fragment_sequence}
    end
  end

  defp parse_positive_integer(value) do
    case parse_non_negative_integer(value) do
      {:ok, integer} when integer > 0 -> {:ok, integer}
      _other -> {:error, :invalid_integer}
    end
  end

  defp parse_fragment_sequence(value) do
    case parse_non_negative_integer(value) do
      {:ok, integer} when integer <= 0xFFFF_FFFF -> {:ok, integer}
      _other -> {:error, :invalid_fragment_sequence}
    end
  end

  defp parse_non_negative_integer(value) when is_binary(value) do
    case Integer.parse(value) do
      {integer, ""} when integer >= 0 -> {:ok, integer}
      _other -> {:error, :invalid_integer}
    end
  end

  defp parse_non_negative_integer(value) when is_integer(value) and value >= 0, do: {:ok, value}
  defp parse_non_negative_integer(_value), do: {:error, :invalid_integer}

  defp send_mp4_data(conn, data) when is_binary(data) do
    size = byte_size(data)

    case ControllerHelpers.range_request(conn, size) do
      :full ->
        conn
        |> put_static_mp4_headers(size)
        |> send_resp(200, data)

      {:ok, offset, length, content_range} ->
        chunk = binary_part(data, offset, length)

        conn
        |> put_static_mp4_headers(byte_size(chunk))
        |> put_resp_header("content-range", content_range)
        |> send_resp(206, chunk)

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  defp put_static_mp4_headers(conn, size) do
    conn
    |> put_resp_content_type("video/mp4")
    |> put_resp_header("cache-control", "no-cache")
    |> put_resp_header("accept-ranges", "bytes")
    |> put_resp_header("content-length", Integer.to_string(size))
  end

  defp send_error(conn, reason) do
    if FFmpegIngest.license_error?(reason) do
      ControllerHelpers.send_license_error(conn, reason)
    else
      send_resp(conn, 500, "Static live segment failed: #{inspect(reason)}")
    end
  end
end
