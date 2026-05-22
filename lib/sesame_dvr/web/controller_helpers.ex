defmodule SesameDvr.Web.ControllerHelpers do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config.Store
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Native.FFmpegIngest

  def fetch_camera(camera_name) do
    config = Store.get()

    case Store.fetch_camera(camera_name) do
      {:ok, camera} -> {:ok, config, camera}
      :error -> :error
    end
  end

  def fetch_playback_stream(stream_name) do
    config = Store.get()

    case Store.fetch_camera(stream_name) do
      {:ok, camera} ->
        {:ok, config, {:camera, camera}}

      :error ->
        case Store.fetch_multi_bitrate_stream(stream_name) do
          {:ok, stream} -> {:ok, config, {:multi_bitrate_stream, stream}}
          :error -> :error
        end
    end
  end

  def send_json(conn, status, body) do
    json = Jason.encode!(body)

    conn
    |> put_resp_content_type("application/json")
    |> send_resp(status, json)
  end

  def authorize_license(conn, features) do
    case LicenseGuard.require_any_feature(features) do
      :ok -> {:ok, conn}
      {:error, reason} -> {:error, conn, 403, "License blocked: #{license_error_code(reason)}"}
    end
  end

  def send_hls_playlist(conn, playlist, opts \\ []) when is_binary(playlist) do
    case FFmpegIngest.hls_playlist_finalize(playlist) do
      {:ok, finalized} ->
        conn
        |> put_resp_content_type("application/vnd.apple.mpegurl")
        |> maybe_no_cache(opts)
        |> send_resp(200, finalized)

      {:error, reason} ->
        send_license_error(conn, reason)
    end
  end

  def send_license_error(conn, reason, status \\ 403) do
    send_resp(conn, status, "License blocked: #{license_error_code(reason)}")
  end

  def send_ranged_file(conn, path, size) when is_binary(path) and is_integer(size) do
    case range_request(conn, size) do
      :full ->
        send_file(conn, 200, path)

      {:ok, offset, length, content_range} ->
        conn
        |> put_resp_header("content-range", content_range)
        |> put_resp_header("content-length", Integer.to_string(length))
        |> send_file(206, path, offset, length)

      :invalid ->
        conn
        |> put_resp_header("content-range", "bytes */#{size}")
        |> send_resp(416, "")
    end
  end

  def range_request(conn, size) when is_integer(size) and size >= 0 do
    case get_req_header(conn, "range") do
      [] ->
        :full

      [range_header | _rest] ->
        parse_range_header(range_header, size)
    end
  end

  defp parse_range_header("bytes=" <> spec, size) do
    case String.split(spec, "-", parts: 2) do
      [start_part, end_part] ->
        build_range(start_part, end_part, size)

      _other ->
        :invalid
    end
  end

  defp parse_range_header(_other, _size), do: :invalid

  defp maybe_no_cache(conn, opts) do
    if Keyword.get(opts, :no_cache, false) do
      put_resp_header(conn, "cache-control", "no-cache")
    else
      conn
    end
  end

  defp build_range("", "", _size), do: :invalid

  defp build_range("", end_part, size) do
    with {suffix_length, ""} <- Integer.parse(end_part),
         true <- suffix_length > 0 do
      length = min(suffix_length, size)
      offset = size - length
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, "", size) do
    with {offset, ""} <- Integer.parse(start_part),
         true <- offset < size do
      length = size - offset
      {:ok, offset, length, "bytes #{offset}-#{size - 1}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp build_range(start_part, end_part, size) do
    with {offset, ""} <- Integer.parse(start_part),
         {requested_end, ""} <- Integer.parse(end_part),
         true <- offset <= requested_end and offset < size do
      final_end = min(requested_end, size - 1)
      length = final_end - offset + 1
      {:ok, offset, length, "bytes #{offset}-#{final_end}/#{size}"}
    else
      _other -> :invalid
    end
  end

  defp license_error_code({:feature_disabled, _feature}), do: "feature_disabled"
  defp license_error_code(:max_streams_exceeded), do: "max_streams_exceeded"
  defp license_error_code(:max_client_users_exceeded), do: "max_client_users_exceeded"
  defp license_error_code(:max_client_connections_exceeded), do: "max_client_users_exceeded"
  defp license_error_code("license_not_loaded"), do: "license_required"
  defp license_error_code("missing_license"), do: "license_required"
  defp license_error_code(:missing_license), do: "license_required"
  defp license_error_code("expired"), do: "license_expired"
  defp license_error_code(:expired), do: "license_expired"
  defp license_error_code("lease_expired"), do: "lease_expired"
  defp license_error_code(:lease_expired), do: "lease_expired"
  defp license_error_code("feature_disabled:" <> _features), do: "feature_disabled"
  defp license_error_code(reason) when is_binary(reason), do: reason
  defp license_error_code(reason) when is_atom(reason), do: Atom.to_string(reason)
  defp license_error_code(reason), do: inspect(reason)
end
