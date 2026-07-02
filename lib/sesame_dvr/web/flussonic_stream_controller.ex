defmodule SesameDvr.Web.FlussonicStreamController do
  @moduledoc false

  alias SesameDvr.Config.RetentionDuration
  alias SesameDvr.Config.Store
  alias SesameDvr.Streams
  alias SesameDvr.Web.ControllerHelpers

  @max_body_bytes 1_000_000
  @input_bytes_recent_window_ms 30_000

  def index(conn) do
    conn = Plug.Conn.fetch_query_params(conn)
    params = conn.params

    streams =
      Streams.list(cache_ttl_ms: 0)
      |> Enum.with_index(1)
      |> Enum.map(fn {stream, position} -> to_flussonic_stream(stream, position) end)
      |> filter_streams(params)
      |> apply_limit(params["limit"])
      |> apply_select(params["select"])

    ControllerHelpers.send_json(conn, 200, %{streams: streams})
  end

  def show(conn, name) do
    case Streams.fetch(name) do
      {:ok, stream} -> ControllerHelpers.send_json(conn, 200, to_flussonic_stream(stream))
      {:error, reason} -> send_error(conn, reason)
    end
  end

  def put(conn, name) do
    with {:ok, body, conn} <- read_json_object(conn),
         :ok <- validate_name(name, body),
         {:ok, patch} <- flussonic_to_sesame_patch(name, body),
         {:ok, stream} <- put_stream(name, patch),
         :ok <- maybe_apply_auth_backend_url(body) do
      ControllerHelpers.send_json(conn, 200, to_flussonic_stream(stream))
    else
      {:error, reason, conn} -> send_error(conn, reason)
      {:error, reason} -> send_error(conn, reason)
    end
  end

  defp put_stream(name, patch) do
    case Streams.fetch(name) do
      {:ok, _stream} ->
        Streams.modify(name, patch)

      {:error, :not_found} ->
        if Map.has_key?(patch, "source") do
          Streams.add(patch)
        else
          {:error, :not_found}
        end

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp flussonic_to_sesame_patch(name, body) do
    with {:ok, source_patch} <- source_patch(body),
         {:ok, enabled_patch} <- enabled_patch(body),
         {:ok, retention_patch} <- retention_patch(body) do
      display_name_patch =
        case display_name_value(body) do
          display_name when is_binary(display_name) -> %{"displayName" => display_name}
          nil -> %{}
        end

      auth_patch =
        case on_play_url(body) do
          url when is_binary(url) -> %{"authMode" => "authBackend"}
          _other -> %{}
        end

      {:ok,
       %{"name" => name}
       |> Map.merge(display_name_patch)
       |> Map.merge(source_patch)
       |> Map.merge(enabled_patch)
       |> Map.merge(retention_patch)
       |> Map.merge(auth_patch)}
    end
  end

  defp validate_name(path_name, %{"name" => body_name}) when is_binary(body_name) do
    if String.trim(body_name) == path_name do
      :ok
    else
      {:error, :name_mismatch}
    end
  end

  defp validate_name(_path_name, _body), do: :ok

  defp source_patch(%{"inputs" => inputs}) when is_list(inputs) do
    case Enum.find_value(inputs, &input_url/1) do
      url when is_binary(url) -> {:ok, %{"source" => url}}
      _other -> {:error, :missing_input_url}
    end
  end

  defp source_patch(%{"inputs" => _inputs}), do: {:error, :invalid_inputs}
  defp source_patch(_body), do: {:ok, %{}}

  defp input_url(%{"url" => url}) when is_binary(url) do
    url = String.trim(url)
    if url == "", do: nil, else: url
  end

  defp input_url(_input), do: nil

  defp enabled_patch(%{"disabled" => disabled}) when is_boolean(disabled) do
    {:ok, %{"enabled" => not disabled}}
  end

  defp enabled_patch(%{"disabled" => disabled}) when is_binary(disabled) do
    case disabled |> String.trim() |> String.downcase() do
      "true" -> {:ok, %{"enabled" => false}}
      "false" -> {:ok, %{"enabled" => true}}
      _other -> {:error, :invalid_disabled}
    end
  end

  defp enabled_patch(%{"disabled" => _disabled}), do: {:error, :invalid_disabled}
  defp enabled_patch(_body), do: {:ok, %{}}

  defp retention_patch(%{"dvr" => %{"expiration" => expiration}}) do
    case expiration_to_retention_days(expiration) do
      {:ok, retention_days} -> {:ok, %{"retentionDays" => retention_days}}
      :error -> {:error, :invalid_dvr_expiration}
    end
  end

  defp retention_patch(%{"dvr" => nil}), do: {:ok, %{}}
  defp retention_patch(%{"dvr" => dvr}) when is_map(dvr), do: {:ok, %{}}
  defp retention_patch(%{"dvr" => _dvr}), do: {:error, :invalid_dvr}
  defp retention_patch(_body), do: {:ok, %{}}

  defp display_name_value(body) do
    optional_string(body, "displayName") || optional_string(body, "title")
  end

  defp optional_string(raw, key) do
    case Map.get(raw, key) do
      value when is_binary(value) ->
        value = String.trim(value)
        if value == "", do: nil, else: value

      _other ->
        nil
    end
  end

  defp expiration_to_retention_days(seconds) when is_integer(seconds) and seconds >= 0 do
    {:ok, seconds_to_days(seconds)}
  end

  defp expiration_to_retention_days(seconds) when is_float(seconds) and seconds >= 0 do
    {:ok, seconds / 86_400}
  end

  defp expiration_to_retention_days(seconds) when is_binary(seconds) do
    case Integer.parse(String.trim(seconds)) do
      {parsed, ""} when parsed >= 0 -> {:ok, seconds_to_days(parsed)}
      _other -> :error
    end
  end

  defp expiration_to_retention_days(_seconds), do: :error

  defp seconds_to_days(seconds) when rem(seconds, 86_400) == 0, do: div(seconds, 86_400)
  defp seconds_to_days(seconds), do: seconds / 86_400

  defp maybe_apply_auth_backend_url(body) do
    case on_play_url(body) do
      url when is_binary(url) -> Store.set_auth_backend_url(url) |> normalize_store_result()
      _other -> :ok
    end
  end

  defp normalize_store_result({:ok, _config}), do: :ok
  defp normalize_store_result({:error, reason}), do: {:error, {:persist_failed, reason}}
  defp normalize_store_result(:ok), do: :ok

  defp on_play_url(%{"on_play" => %{"url" => url}}) when is_binary(url) do
    url = String.trim(url)
    if url == "", do: nil, else: url
  end

  defp on_play_url(_body), do: nil

  defp filter_streams(streams, params) do
    Enum.filter(streams, fn stream ->
      filter_match?(stream, "stats.alive", params["stats.alive"]) and
        filter_match?(stream, "stats.running", params["stats.running"]) and
        filter_match?(stream, "stats.bytes_in", params["stats.bytes_in"])
    end)
  end

  defp filter_match?(_stream, _path, nil), do: true

  defp filter_match?(stream, "stats.alive", expected) do
    compare_bool(get_in(stream, [:stats, :alive]), expected)
  end

  defp filter_match?(stream, "stats.running", expected) do
    compare_bool(get_in(stream, [:stats, :running]), expected)
  end

  defp filter_match?(stream, "stats.bytes_in", expected) do
    compare_integer(get_in(stream, [:stats, :bytes_in]), expected)
  end

  defp compare_bool(value, expected) do
    case expected |> to_string() |> String.trim() |> String.downcase() do
      "true" -> value == true
      "false" -> value == false
      _other -> false
    end
  end

  defp compare_integer(value, expected) when is_integer(value) do
    case Integer.parse(String.trim(to_string(expected))) do
      {integer, ""} -> value == integer
      _other -> false
    end
  end

  defp compare_integer(_value, _expected), do: false

  defp apply_limit(streams, limit) do
    case Integer.parse(String.trim(to_string(limit || ""))) do
      {parsed, ""} when parsed > 0 -> Enum.take(streams, parsed)
      _other -> streams
    end
  end

  defp apply_select(streams, nil), do: streams
  defp apply_select(streams, ""), do: streams

  defp apply_select(streams, select) when is_binary(select) do
    fields =
      select
      |> String.split(",", trim: true)
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))
      |> MapSet.new()

    if MapSet.size(fields) == 0 do
      streams
    else
      Enum.map(streams, &select_fields(&1, fields))
    end
  end

  defp select_fields(stream, fields) do
    Enum.reduce(fields, %{}, fn field, acc ->
      case select_field(stream, field) do
        {:ok, key, value} -> Map.put(acc, key, value)
        :error -> acc
      end
    end)
  end

  defp select_field(stream, "name"), do: {:ok, :name, stream.name}
  defp select_field(stream, "title"), do: {:ok, :title, stream.title}
  defp select_field(stream, "disabled"), do: {:ok, :disabled, stream.disabled}
  defp select_field(stream, "inputs"), do: {:ok, :inputs, stream.inputs}
  defp select_field(stream, "dvr"), do: {:ok, :dvr, stream.dvr}
  defp select_field(stream, "stats"), do: {:ok, :stats, stream.stats}
  defp select_field(stream, "stats.alive"), do: {:ok, :stats, %{alive: stream.stats.alive}}
  defp select_field(stream, "stats.running"), do: {:ok, :stats, %{running: stream.stats.running}}

  defp select_field(stream, "stats.bytes_in"),
    do: {:ok, :stats, %{bytes_in: stream.stats.bytes_in}}

  defp select_field(stream, "effective"), do: {:ok, :effective, stream.effective}
  defp select_field(_stream, _field), do: :error

  defp to_flussonic_stream(stream, position \\ nil) do
    source = Map.get(stream, :source)
    enabled = Map.get(stream, :enabled) == true
    archive_status = Map.get(stream, :archiveStatus) || %{}
    alive = Map.get(archive_status, :archiveFresh) == true
    retention_days = Map.get(stream, :retentionDays)
    segment_duration = Store.get().segment_duration
    running = Map.get(stream, :running) == true
    ingest_stats = Map.get(stream, :ingestStats, %{})
    bytes_in_total = stat_non_negative_integer(ingest_stats, :bytesIn)
    last_packet_unix_ms = stat_positive_integer(ingest_stats, :lastPacketUnixMs)
    bytes_in = current_input_bytes(running, bytes_in_total, last_packet_unix_ms)

    %{
      name: Map.get(stream, :name),
      title: Map.get(stream, :displayName) || Map.get(stream, :name),
      named_by: "config",
      static: true,
      disabled: not enabled,
      thumbnails: %{enabled: "ondemand"},
      inputs: if(is_binary(source), do: [%{url: source}], else: []),
      on_play: on_play_config(stream),
      dvr: %{expiration: retention_expiration(retention_days), reference: "raid"},
      segment_count: nil,
      segment_duration: round(segment_duration * 1_000),
      stats: %{
        alive: alive,
        running: running,
        bytes_in: bytes_in,
        bytes_in_total: bytes_in_total,
        last_packet_unix_ms: last_packet_unix_ms
      },
      effective: %{
        name: Map.get(stream, :name),
        static: true,
        position: position,
        section: "stream"
      }
    }
  end

  defp current_input_bytes(true, bytes_in_total, last_packet_unix_ms)
       when is_integer(bytes_in_total) and bytes_in_total > 0 and is_integer(last_packet_unix_ms) do
    if System.system_time(:millisecond) - last_packet_unix_ms <= @input_bytes_recent_window_ms do
      bytes_in_total
    else
      0
    end
  end

  defp current_input_bytes(_running, _bytes_in_total, _last_packet_unix_ms), do: 0

  defp stat_non_negative_integer(stats, key) when is_map(stats) do
    case stat_value(stats, key) do
      value when is_integer(value) and value >= 0 -> value
      value when is_float(value) and value >= 0 -> trunc(value)
      value when is_binary(value) -> parse_non_negative_integer(value)
      _other -> 0
    end
  end

  defp stat_non_negative_integer(_stats, _key), do: 0

  defp stat_positive_integer(stats, key) when is_map(stats) do
    case stat_non_negative_integer(stats, key) do
      value when value > 0 -> value
      _other -> nil
    end
  end

  defp stat_positive_integer(_stats, _key), do: nil

  defp stat_value(stats, key) when is_atom(key) do
    Map.get(stats, key) || Map.get(stats, Atom.to_string(key))
  end

  defp parse_non_negative_integer(value) do
    case Integer.parse(String.trim(value)) do
      {parsed, ""} when parsed >= 0 -> parsed
      _other -> 0
    end
  end

  defp on_play_config(%{authMode: "authBackend"}) do
    case Store.get().auth_backend_url do
      url when is_binary(url) and url != "" -> %{url: url}
      _other -> nil
    end
  end

  defp on_play_config(_stream), do: nil

  defp retention_expiration(retention_days) do
    case RetentionDuration.to_days(retention_days) do
      days when is_integer(days) and days >= 0 -> days * 86_400
      days when is_float(days) and days >= 0 -> round(days * 86_400)
      _days -> nil
    end
  end

  defp read_json_object(conn) do
    with {:ok, body, conn} <- read_body(conn, ""),
         {:ok, decoded} <- Jason.decode(body),
         true <- is_map(decoded) do
      {:ok, decoded, conn}
    else
      {:error, reason, conn} -> {:error, reason, conn}
      {:error, _reason} -> {:error, :invalid_json, conn}
      false -> {:error, :invalid_json_object, conn}
    end
  end

  defp read_body(conn, acc) do
    case Plug.Conn.read_body(conn, length: @max_body_bytes) do
      {:ok, body, conn} ->
        full_body = acc <> body

        if byte_size(full_body) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          {:ok, full_body, conn}
        end

      {:more, body, conn} ->
        next_acc = acc <> body

        if byte_size(next_acc) > @max_body_bytes do
          {:error, :body_too_large, conn}
        else
          read_body(conn, next_acc)
        end

      {:error, reason} ->
        {:error, {:body_read_failed, reason}, conn}
    end
  end

  defp send_error(conn, :not_found) do
    ControllerHelpers.send_json(conn, 404, %{error: "stream_not_found"})
  end

  defp send_error(conn, :already_exists) do
    ControllerHelpers.send_json(conn, 409, %{error: "stream_already_exists"})
  end

  defp send_error(conn, :name_mismatch) do
    ControllerHelpers.send_json(conn, 422, %{error: "stream_name_cannot_be_changed"})
  end

  defp send_error(conn, :missing_input_url) do
    ControllerHelpers.send_json(conn, 422, %{error: "input_url_required"})
  end

  defp send_error(conn, :invalid_inputs) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_inputs"})
  end

  defp send_error(conn, :invalid_disabled) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_disabled"})
  end

  defp send_error(conn, :invalid_dvr) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_dvr"})
  end

  defp send_error(conn, :invalid_dvr_expiration) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_dvr_expiration"})
  end

  defp send_error(conn, :invalid_json) do
    ControllerHelpers.send_json(conn, 400, %{error: "invalid_json"})
  end

  defp send_error(conn, :invalid_json_object) do
    ControllerHelpers.send_json(conn, 400, %{error: "json_object_required"})
  end

  defp send_error(conn, :body_too_large) do
    ControllerHelpers.send_json(conn, 413, %{error: "body_too_large"})
  end

  defp send_error(conn, {:body_read_failed, reason}) do
    ControllerHelpers.send_json(conn, 400, %{error: "body_read_failed", reason: inspect(reason)})
  end

  defp send_error(conn, {:invalid_camera, reason}) do
    ControllerHelpers.send_json(conn, 422, %{error: "invalid_stream", reason: inspect(reason)})
  end

  defp send_error(conn, {:persist_failed, reason}) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "config_persist_failed",
      reason: inspect(reason)
    })
  end

  defp send_error(conn, {:retention_days_exceeds_license_limit, retention_days, limit}) do
    ControllerHelpers.send_json(conn, 422, %{
      error: "retention_days_exceeds_license_limit",
      retentionDays: retention_days,
      limit: limit
    })
  end

  defp send_error(conn, reason) do
    ControllerHelpers.send_json(conn, 500, %{
      error: "flussonic_stream_management_failed",
      reason: inspect(reason)
    })
  end
end
