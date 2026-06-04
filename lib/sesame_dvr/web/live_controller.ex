defmodule SesameDvr.Web.LiveController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.DVR.PlaylistEntries
  alias SesameDvr.DVR.PlaylistBuilder
  alias SesameDvr.DVR.SegmentIndex
  alias SesameDvr.FallbackJournal
  alias SesameDvr.Profiling
  alias SesameDvr.Web.ControllerHelpers
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.HLSMasterPlaylist
  alias SesameDvr.Web.MultiBitrateLiveController
  alias SesameDvr.Web.PlaybackAuth
  alias SesameDvr.Web.PlaybackClientLimit

  @static_image_live_window 6
  @static_image_live_segment_duration 1.0
  @static_image_live_start_offset -1.0

  def show(conn, camera_name) do
    show(conn, camera_name, "live.m3u8")
  end

  def show(conn, camera_name, resource) do
    Profiling.span("web.live_controller.show", %{camera: camera_name, resource: resource}, fn ->
      case ControllerHelpers.fetch_playback_stream(camera_name) do
        {:ok, config, {:camera, camera}} ->
          with {:ok, conn} <- PlaybackAuth.authorize(conn, camera, "hls", false),
               {:ok, conn} <-
                 ControllerHelpers.authorize_license(conn, ["hls_playlist", "archive"]),
               :ok <- PlaybackClientLimit.authorize_hls(conn, camera) do
            conn
            |> fetch_query_params()
            |> send_playlist(config, camera, camera_name, resource)
          else
            {:error, conn, status, body} -> send_resp(conn, status, body)
            {:error, reason} -> ControllerHelpers.send_license_error(conn, reason)
          end

        :error ->
          send_resp(conn, 404, "Camera not found")

        {:ok, config, {:multi_bitrate_stream, stream}} ->
          MultiBitrateLiveController.show(conn, config, stream, resource)
      end
    end)
  end

  @doc false
  def effective_live_window(%Config{} = config, %Camera{} = camera) do
    if static_image_live_only?(camera) do
      static_image_live_window(config.live_window)
    else
      config.live_window
    end
  end

  defp send_playlist(conn, config, camera, camera_name, resource) do
    cond do
      static_image_direct_media_playlist?(conn, camera, resource) ->
        send_media_playlist(conn, config, camera, camera_name)

      HLSMasterPlaylist.master_request?(conn, resource) ->
        child_uri =
          HLSMasterPlaylist.media_playlist_uri(conn, camera_name, resource,
            live_hls_session: true
          )

        case HLSMasterPlaylist.build(camera, child_uri) do
          {:ok, playlist} -> send_master_playlist(conn, camera_name, playlist)
          :error -> send_media_playlist(conn, config, camera, camera_name)
        end

      true ->
        send_media_playlist(conn, config, camera, camera_name)
    end
  end

  defp send_master_playlist(conn, camera_name, playlist) do
    HLSSessionStore.track(conn, camera_name, "live-master-playlist")

    ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)
  end

  @doc false
  def send_media_playlist(conn, config, camera, camera_name) do
    opts = live_playlist_opts(conn)

    case SegmentIndex.live_playlist(camera_name, effective_live_window(config, camera), opts) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "live-playlist")
        playlist = maybe_tune_static_image_live_playlist(playlist, camera)
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      :error ->
        maybe_send_media_playlist_from_entries(conn, config, camera, camera_name)
    end
  end

  defp maybe_send_media_playlist_from_entries(conn, config, camera, camera_name) do
    if SesameDvr.segment_index_elixir_fallback_allowed?() do
      FallbackJournal.record(
        :live_playlist_entries_fallback,
        "Live playlist entries fallback",
        %{
          camera: camera_name,
          component: "live_playlist"
        },
        key: {__MODULE__, :live_playlist_entries_fallback, camera_name}
      )

      send_media_playlist_from_entries(conn, config, camera, camera_name)
    else
      ControllerHelpers.send_license_error(
        conn,
        "segment_index_native_live_playlist_unavailable",
        500
      )
    end
  end

  defp send_media_playlist_from_entries(conn, config, camera, camera_name) do
    live_snapshot = SegmentIndex.live_entries(camera_name, effective_live_window(config, camera))
    media_sequence = live_snapshot.total_count - length(live_snapshot.entries)
    playlist_config = effective_playlist_config(config, camera)

    base_time_us =
      live_hls_fallback_base_time_us(media_sequence, playlist_config.segment_duration)

    playlist_entries =
      PlaylistEntries.build(playlist_config, camera_name, live_snapshot.entries,
        self_initializing_fmp4_timeline: :continuous,
        self_initializing_fmp4_base_us: base_time_us,
        self_initializing_fmp4_frag_seq: max(media_sequence, 0),
        self_initializing_fmp4_hls_session: HLSMasterPlaylist.live_hls_session_id(conn),
        # This Elixir fallback does not have SegmentIndex's stable per-entry
        # live_hls_timeline_by_identity state, but it still needs the same
        # window-relative media rewrite as the normal live playlist path. Without
        # it, a fallback live playlist can expose writer-global tfdt values and
        # trigger VLC "late frame" playback stalls on long-running streams.
        self_initializing_fmp4_rewrite_query: true
      )

    case PlaylistBuilder.build_entries_checked(
           playlist_entries,
           :live,
           playlist_config.segment_duration,
           media_sequence
         ) do
      {:ok, playlist} ->
        HLSSessionStore.track(conn, camera_name, "live-playlist")
        playlist = maybe_tune_static_image_live_playlist(playlist, camera)
        ControllerHelpers.send_hls_playlist(conn, playlist, no_cache: true)

      {:error, reason} ->
        ControllerHelpers.send_license_error(conn, reason)
    end
  end

  defp live_hls_fallback_base_time_us(media_sequence, segment_duration)
       when is_integer(media_sequence) and media_sequence > 0 and is_number(segment_duration) and
              segment_duration > 0 do
    segment_duration
    |> Kernel.*(media_sequence)
    |> Kernel.*(1_000_000)
    |> round()
  end

  defp live_hls_fallback_base_time_us(_media_sequence, _segment_duration), do: 0

  defp live_playlist_opts(conn) do
    case HLSMasterPlaylist.live_hls_session_id(conn) do
      session_id when is_binary(session_id) -> [live_hls_session: session_id]
      _other -> []
    end
  end

  defp static_image_direct_media_playlist?(conn, %Camera{} = camera, resource) do
    static_image_live_only?(camera) and HLSMasterPlaylist.master_request?(conn, resource)
  end

  defp static_image_live_only?(%Camera{} = camera) do
    camera.archive_enabled == false and Camera.static_image?(camera)
  end

  defp static_image_live_window(live_window) when is_integer(live_window) and live_window > 0 do
    min(live_window, @static_image_live_window)
  end

  defp static_image_live_window(_live_window), do: @static_image_live_window

  defp maybe_tune_static_image_live_playlist(playlist, %Camera{} = camera)
       when is_binary(playlist) do
    if static_image_live_only?(camera) do
      playlist
      |> align_static_image_media_sequence()
      |> insert_static_image_live_tags()
    else
      playlist
    end
  end

  defp align_static_image_media_sequence(playlist) do
    Regex.replace(~r/#EXT-X-MEDIA-SEQUENCE:(\d+)/, playlist, fn _line, sequence ->
      "#EXT-X-MEDIA-SEQUENCE:#{String.to_integer(sequence) + 1}"
    end)
  end

  defp insert_static_image_live_tags(playlist) do
    tags =
      [
        missing_playlist_tag(playlist, "#EXT-X-INDEPENDENT-SEGMENTS", [
          "#EXT-X-INDEPENDENT-SEGMENTS\n"
        ]),
        missing_playlist_tag(playlist, "#EXT-X-START:", [
          "#EXT-X-START:TIME-OFFSET=",
          :erlang.float_to_binary(@static_image_live_start_offset, decimals: 3),
          ",PRECISE=YES\n"
        ])
      ]
      |> Enum.reject(&is_nil/1)

    if tags == [] do
      playlist
    else
      Regex.replace(~r/#EXT-X-TARGETDURATION:[^\n]*\n/, playlist, fn line ->
        IO.iodata_to_binary([line | tags])
      end)
    end
  end

  defp missing_playlist_tag(playlist, tag, line) do
    if String.contains?(playlist, tag), do: nil, else: line
  end

  defp effective_playlist_config(%Config{} = config, %Camera{} = camera) do
    if static_image_live_only?(camera) do
      %{config | segment_duration: static_image_live_segment_duration(config.segment_duration)}
    else
      config
    end
  end

  defp static_image_live_segment_duration(duration) when is_number(duration) and duration > 0 do
    min(duration * 1.0, @static_image_live_segment_duration)
  end

  defp static_image_live_segment_duration(_duration), do: @static_image_live_segment_duration
end
