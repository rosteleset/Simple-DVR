defmodule SesameDvr.Web.PlaybackClientLimit do
  @moduledoc false

  alias SesameDvr.Config.Camera
  alias SesameDvr.Failover.StreamPolicy
  alias SesameDvr.LicenseGuard
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.PlaybackClientIdentity
  alias SesameDvr.Web.WebRTCSessionStore

  @limit_key "maxClientUsers"
  @legacy_limit_key "maxClientConnections"

  def authorize_hls(%Plug.Conn{} = conn, %Camera{} = camera) do
    authorize_playback(conn, camera)
  end

  def authorize_hls(%Plug.Conn{} = conn, stream_name), do: authorize_playback(conn, stream_name)
  def authorize_hls(_conn, _stream_name), do: :ok

  def authorize_webrtc(%Plug.Conn{} = conn, %Camera{} = camera) do
    authorize_playback(conn, camera)
  end

  def authorize_webrtc(%Plug.Conn{} = conn), do: authorize_client(conn)
  def authorize_webrtc(_conn), do: :ok

  def status(native_webrtc_sessions \\ native_webrtc_sessions()) do
    hls_keys = HLSSessionStore.client_keys()
    webrtc_keys = WebRTCSessionStore.client_keys(native_webrtc_sessions)

    %{
      limit: limit(),
      hls: MapSet.size(hls_keys),
      webrtc: MapSet.size(webrtc_keys),
      total: hls_keys |> MapSet.union(webrtc_keys) |> MapSet.size(),
      identity: "ip_user_agent"
    }
  end

  def limit do
    LicenseGuard.limit(@limit_key, nil)
    |> normalize_limit()
    |> case do
      nil ->
        @legacy_limit_key
        |> LicenseGuard.limit(nil)
        |> normalize_limit()

      limit ->
        limit
    end
  end

  defp authorize_playback(conn, stream_or_camera) do
    if StreamPolicy.count_playback?(stream_or_camera) do
      authorize_client(conn)
    else
      :ok
    end
  end

  defp authorize_client(conn) do
    case limit() do
      nil ->
        :ok

      max_client_users ->
        active_keys = active_client_keys()
        key = PlaybackClientIdentity.key(conn)

        if MapSet.member?(active_keys, key) or MapSet.size(active_keys) < max_client_users do
          :ok
        else
          {:error, :max_client_users_exceeded}
        end
    end
  end

  defp active_client_keys do
    HLSSessionStore.client_keys()
    |> MapSet.union(WebRTCSessionStore.client_keys(native_webrtc_sessions()))
  end

  defp native_webrtc_sessions do
    case Application.get_env(:sesame_dvr, :webrtc_sessions_fun) do
      fun when is_function(fun, 0) -> fun.()
      _other -> FFmpegIngest.webrtc_sessions()
    end
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp normalize_limit(value) when is_integer(value) and value > 0, do: value

  defp normalize_limit(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {limit, ""} when limit > 0 -> limit
      _other -> nil
    end
  end

  defp normalize_limit(_value), do: nil
end
