defmodule SesameDvr.Web.MetricsController do
  @moduledoc false

  import Plug.Conn

  alias SesameDvr.Config
  alias SesameDvr.Config.Store
  alias SesameDvr.DiskFlowMetrics
  alias SesameDvr.Native.FFmpegIngest
  alias SesameDvr.Streams
  alias SesameDvr.Web.AdminPassword
  alias SesameDvr.Web.HLSSessionStore
  alias SesameDvr.Web.ManagementToken
  alias SesameDvr.Web.WebRTCSessionStore

  @openmetrics_content_type "application/openmetrics-text; version=1.0.0; charset=utf-8"

  def show(conn) do
    config = Store.get()

    cond do
      metrics_disabled?(config) ->
        send_resp(conn, 404, "Not Found\n")

      authorized?(conn, config) ->
        conn
        |> put_resp_header("content-type", @openmetrics_content_type)
        |> send_resp(200, render_openmetrics(config))

      true ->
        conn
        |> put_authenticate_header(config)
        |> send_resp(401, "Unauthorized\n")
    end
  end

  def render_openmetrics(%Config{} = _config) do
    server_id = server_id()
    streams = Streams.list()
    client_counts = client_counts_by_stream()
    retry_counts = retry_counts_by_stream()

    [
      metric(
        "ts_delay",
        "gauge",
        "Seconds between now and the latest indexed archive segment.",
        stream_samples(streams, server_id, &archive_lag_seconds/1)
      ),
      metric(
        "stream_bitrate",
        "gauge",
        "Configured or probed stream bitrate in bits per second.",
        stream_samples(streams, server_id, &stream_bitrate/1)
      ),
      metric(
        "stream_bytes_in",
        "counter",
        "Total bytes read from the input source by the ingest process.",
        stream_samples(streams, server_id, &ingest_bytes_in/1)
      ),
      metric(
        "stream_input_retries",
        "counter",
        "Total ingest restart attempts recorded by SesameDVR since service start.",
        stream_samples(streams, server_id, fn stream ->
          Map.get(retry_counts, stream_name(stream), 0)
        end)
      ),
      metric(
        "stream_online_clients",
        "gauge",
        "Current active HLS and WebRTC playback clients observed by SesameDVR.",
        stream_samples(streams, server_id, fn stream ->
          Map.get(client_counts, stream_name(stream), 0)
        end)
      ),
      metric(
        "play_bytes",
        "counter",
        "Total playback bytes sent to clients. SesameDVR does not track this counter yet.",
        stream_samples(streams, server_id, fn _stream -> 0 end)
      ),
      metric(
        "sesame_dvr_stream_enabled",
        "gauge",
        "Whether the stream is enabled in configuration.",
        stream_samples(streams, server_id, &boolean_metric(&1, :enabled))
      ),
      metric(
        "sesame_dvr_stream_running",
        "gauge",
        "Whether the stream ingest runtime is running.",
        stream_samples(streams, server_id, &boolean_metric(&1, :running))
      ),
      metric(
        "sesame_dvr_stream_archive_writing",
        "gauge",
        "Whether the stream archive is currently receiving fresh segments.",
        stream_samples(streams, server_id, &archive_writing_metric/1)
      ),
      metric(
        "sesame_dvr_stream_input_packets_total",
        "counter",
        "Total media packets read from the input source.",
        stream_samples(streams, server_id, &ingest_stat(&1, :packetsTotal))
      ),
      metric(
        "sesame_dvr_stream_video_packets_total",
        "counter",
        "Total video packets read from the input source.",
        stream_samples(streams, server_id, &ingest_stat(&1, :videoPackets))
      ),
      metric(
        "sesame_dvr_stream_audio_packets_total",
        "counter",
        "Total audio packets read from the input source.",
        stream_samples(streams, server_id, &ingest_stat(&1, :audioPackets))
      ),
      metric(
        "sesame_dvr_stream_skipped_packets_total",
        "counter",
        "Total packets skipped by ingest.",
        stream_samples(streams, server_id, &ingest_stat(&1, :skippedPackets))
      )
    ]
    |> Enum.join("")
    |> Kernel.<>("# EOF\n")
  end

  defp metrics_disabled?(%Config{metrics_auth_mode: "disabled"}), do: true
  defp metrics_disabled?(_config), do: false

  defp authorized?(_conn, %Config{metrics_auth_mode: mode}) when mode in [nil, "", "none"],
    do: true

  defp authorized?(conn, %Config{
         metrics_auth_mode: "bearer",
         metrics_bearer_token_hash: hash
       })
       when is_binary(hash) and hash != "" do
    conn
    |> bearer_tokens()
    |> Enum.any?(&ManagementToken.verify_token(&1, hash))
  end

  defp authorized?(conn, %Config{
         metrics_auth_mode: "basic",
         metrics_basic_username: username,
         metrics_basic_password_hash: hash
       })
       when is_binary(username) and username != "" and is_binary(hash) and hash != "" do
    conn
    |> basic_credentials()
    |> Enum.any?(fn {provided_username, provided_password} ->
      provided_username == username and
        AdminPassword.verify_password(provided_password, hash)
    end)
  end

  defp authorized?(_conn, _config), do: false

  defp put_authenticate_header(conn, %Config{metrics_auth_mode: "basic"}) do
    put_resp_header(conn, "www-authenticate", ~s(Basic realm="SesameDVR Metrics"))
  end

  defp put_authenticate_header(conn, _config) do
    put_resp_header(conn, "www-authenticate", ~s(Bearer realm="SesameDVR Metrics"))
  end

  defp bearer_tokens(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.flat_map(fn
      "Bearer " <> token -> [String.trim(token)]
      "bearer " <> token -> [String.trim(token)]
      _other -> []
    end)
    |> Enum.reject(&(&1 == ""))
  end

  defp basic_credentials(conn) do
    conn
    |> get_req_header("authorization")
    |> Enum.flat_map(fn
      "Basic " <> encoded -> decode_basic_credentials(encoded)
      "basic " <> encoded -> decode_basic_credentials(encoded)
      _other -> []
    end)
  end

  defp decode_basic_credentials(encoded) do
    with {:ok, decoded} <- Base.decode64(String.trim(encoded)),
         [username, password] <- String.split(decoded, ":", parts: 2) do
      [{username, password}]
    else
      _other -> []
    end
  end

  defp metric(name, type, help, samples) do
    [
      "# HELP ",
      name,
      " ",
      escape_help(help),
      "\n# TYPE ",
      name,
      " ",
      type,
      "\n",
      Enum.map(samples, &sample_line(name, &1)),
      "\n"
    ]
    |> IO.iodata_to_binary()
  end

  defp sample_line(name, %{labels: labels, value: value}) do
    [name, labels_text(labels), " ", metric_value(value), "\n"]
  end

  defp labels_text(labels) when map_size(labels) == 0, do: ""

  defp labels_text(labels) do
    encoded =
      labels
      |> Enum.sort_by(fn {key, _value} -> to_string(key) end)
      |> Enum.map(fn {key, value} -> [to_string(key), "=\"", escape_label(value), "\""] end)
      |> Enum.intersperse(",")

    ["{", encoded, "}"]
  end

  defp stream_samples(streams, server_id, value_fun) do
    Enum.map(streams, fn stream ->
      %{
        labels: %{server_id: server_id, name: stream_name(stream)},
        value: value_fun.(stream)
      }
    end)
  end

  defp stream_name(stream), do: map_get(stream, :name) || ""

  defp archive_lag_seconds(stream) do
    stream
    |> map_get(:archiveStatus)
    |> map_get(:lagSeconds)
    |> non_negative_number(0)
  end

  defp stream_bitrate(stream) do
    stream
    |> map_get(:ffprobeSummary)
    |> map_get(:bitRate)
    |> non_negative_number(0)
  end

  defp ingest_bytes_in(stream), do: ingest_stat(stream, :bytesIn)

  defp ingest_stat(stream, key) do
    stream
    |> map_get(:ingestStats)
    |> map_get(key)
    |> non_negative_number(0)
  end

  defp boolean_metric(stream, key), do: if(map_get(stream, key) == true, do: 1, else: 0)

  defp archive_writing_metric(stream) do
    if stream |> map_get(:archiveStatus) |> map_get(:writing), do: 1, else: 0
  end

  defp client_counts_by_stream do
    hls = HLSSessionStore.list()
    webrtc = WebRTCSessionStore.list(native_webrtc_sessions())

    (hls ++ Enum.reject(webrtc, &(map_get(&1, :closed) == true)))
    |> Enum.reduce(%{}, fn session, acc ->
      case map_get(session, :stream) do
        name when is_binary(name) and name != "" -> Map.update(acc, name, 1, &(&1 + 1))
        _other -> acc
      end
    end)
  end

  defp retry_counts_by_stream do
    DiskFlowMetrics.input_retry_counters()
    |> Map.new(fn %{name: name, retries: retries} -> {name, retries} end)
  end

  defp native_webrtc_sessions do
    FFmpegIngest.webrtc_sessions()
  rescue
    _error -> []
  catch
    :exit, _reason -> []
  end

  defp server_id do
    case :inet.gethostname() do
      {:ok, hostname} -> hostname |> to_string() |> String.trim()
      _other -> "sesame-dvr"
    end
  end

  defp non_negative_number(value, _default) when is_integer(value) and value >= 0, do: value
  defp non_negative_number(value, _default) when is_float(value) and value >= 0, do: value

  defp non_negative_number(value, default) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {parsed, ""} when parsed >= 0 -> parsed
      _other -> default
    end
  end

  defp non_negative_number(_value, default), do: default

  defp metric_value(value) when is_integer(value), do: Integer.to_string(value)

  defp metric_value(value) when is_float(value) do
    :erlang.float_to_binary(value, [:compact, decimals: 6])
  end

  defp metric_value(_value), do: "0"

  defp map_get(nil, _key), do: nil

  defp map_get(map, key) when is_map(map) and is_atom(key) do
    Map.get(map, key) || Map.get(map, Atom.to_string(key))
  end

  defp map_get(map, key) when is_map(map), do: Map.get(map, key)
  defp map_get(_value, _key), do: nil

  defp escape_label(value) do
    value
    |> to_string()
    |> String.replace("\\", "\\\\")
    |> String.replace("\n", "\\n")
    |> String.replace("\"", "\\\"")
  end

  defp escape_help(value) do
    value
    |> to_string()
    |> String.replace("\\", "\\\\")
    |> String.replace("\n", "\\n")
  end
end
