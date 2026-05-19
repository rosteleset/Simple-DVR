defmodule SesameDvr.Ingest.SrtRouter do
  @moduledoc false

  use GenServer

  alias SesameDvr.EventLogStore
  alias SesameDvr.Ingest.PushSessionRegistry
  alias SesameDvr.Native.FFmpegIngest

  @default_bind_host "0.0.0.0"
  @default_base_port 10_080
  @default_latency_ms 120
  @default_local_host "127.0.0.1"
  @default_local_port_base 20_080
  @default_local_port_count 20_000
  @default_local_connect_timeout_ms 10_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{}, name: __MODULE__)
  end

  def pull_url(stream_name) when is_binary(stream_name) do
    call({:pull_url, stream_name}, {:error, :srt_router_unavailable})
  end

  def status do
    call(:status, %{running: false, routes: 0, active: 0})
  end

  @impl true
  def init(_opts) do
    {:ok,
     %{
       ref: nil,
       last_error: nil,
       routes: %{},
       next_port: configured_local_port_base(),
       local_host: configured_local_host(),
       local_port_base: configured_local_port_base(),
       local_port_count: configured_local_port_count()
     }}
  end

  @impl true
  def handle_call({:pull_url, stream_name}, _from, state) do
    stream_name = String.trim(stream_name)

    cond do
      stream_name == "" ->
        {:reply, {:error, :invalid_srt_stream_name}, state}

      not enabled?() ->
        {:reply, {:error, :srt_router_disabled}, state}

      true ->
        {route, state} = reserve_route(state, stream_name)
        state = ensure_router_started(state)
        state = sync_routes(state)

        {:reply, {:ok, local_pull_url(route)}, state}
    end
  end

  def handle_call(:status, _from, state) do
    stats =
      case state.ref do
        nil -> %{}
        ref -> FFmpegIngest.srt_router_stats(ref)
      end

    reply =
      %{
        running: not is_nil(state.ref),
        routes: map_size(state.routes),
        lastError: state.last_error
      }
      |> Map.merge(stats)

    {:reply, reply, state}
  end

  @impl true
  def handle_info({:sesame_dvr_srt_router_event, event, stream_name, peer, bytes, reason}, state) do
    event = normalize_string(event)
    stream_name = normalize_string(stream_name)
    peer = normalize_string(peer)
    reason = normalize_string(reason)
    bytes = if is_integer(bytes) and bytes >= 0, do: bytes, else: 0

    handle_router_event(event, stream_name, peer, bytes, reason)

    state =
      if event == "failed" do
        %{state | ref: nil, last_error: reason || "srt_router_failed"}
      else
        state
      end

    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp reserve_route(%{routes: routes} = state, stream_name) do
    case Map.fetch(routes, stream_name) do
      {:ok, route} ->
        {route, state}

      :error ->
        {port, next_port} = next_available_port(state)
        route = %{stream_name: stream_name, host: state.local_host, port: port}
        {route, %{state | routes: Map.put(routes, stream_name, route), next_port: next_port}}
    end
  end

  defp next_available_port(%{
         routes: routes,
         next_port: next_port,
         local_port_base: base,
         local_port_count: count
       }) do
    used =
      routes
      |> Map.values()
      |> MapSet.new(& &1.port)

    Enum.reduce_while(0..(count - 1), {next_port, next_port}, fn offset, _acc ->
      port = base + rem(next_port - base + offset, count)

      if MapSet.member?(used, port) do
        {:cont, {port, port}}
      else
        {:halt, {port, base + rem(port - base + 1, count)}}
      end
    end)
  end

  defp ensure_router_started(%{ref: ref} = state) when not is_nil(ref), do: state

  defp ensure_router_started(state) do
    case FFmpegIngest.srt_router_start(%{
           bind_host: configured_bind_host(),
           port: configured_base_port(),
           latency_ms: configured_latency_ms(),
           passphrase: configured_passphrase(),
           pbkeylen: configured_pbkeylen(),
           local_connect_timeout_ms: configured_local_connect_timeout_ms(),
           event_pid: self()
         }) do
      {:ok, ref} ->
        %{state | ref: ref, last_error: nil}

      {:error, reason} ->
        reason = inspect(reason)

        log(:error, "SRT router start failed: #{reason}", "srt_router_start_failed", %{
          reason: reason
        })

        %{state | ref: nil, last_error: reason}
    end
  end

  defp sync_routes(%{ref: nil} = state), do: state

  defp sync_routes(%{ref: ref, routes: routes} = state) do
    native_routes =
      routes
      |> Map.values()
      |> Enum.map(&{&1.stream_name, &1.host, &1.port})

    case FFmpegIngest.srt_router_set_routes(ref, native_routes) do
      :ok ->
        state

      {:error, reason} ->
        reason = inspect(reason)

        log(:error, "SRT router route sync failed: #{reason}", "srt_router_route_sync_failed", %{
          reason: reason
        })

        %{state | last_error: reason}
    end
  end

  defp local_pull_url(%{host: host, port: port}) do
    URI.to_string(%URI{scheme: "tcp", host: host, port: port, query: "listen=1"})
  end

  defp handle_router_event("listening", _stream_name, bind_addr, _bytes, _reason) do
    log(:info, "SRT router listening on #{bind_addr}", "srt_router_listening", %{
      bind: bind_addr
    })
  end

  defp handle_router_event("connected", stream_name, peer, _bytes, _reason)
       when is_binary(stream_name) do
    _ =
      PushSessionRegistry.trusted_connect(stream_name,
        transport: "srt",
        remote_addr: peer,
        user_agent: "srt-router"
      )

    log(:info, "SRT publisher connected: #{stream_name}", "srt_publisher_connected", %{
      streamName: stream_name,
      remoteAddress: peer
    })
  end

  defp handle_router_event("heartbeat", stream_name, _peer, bytes, _reason)
       when is_binary(stream_name) do
    _ = PushSessionRegistry.trusted_heartbeat(stream_name, %{"bytesReceived" => bytes})
    :ok
  end

  defp handle_router_event("disconnected", stream_name, peer, bytes, _reason)
       when is_binary(stream_name) do
    _ = PushSessionRegistry.trusted_finish(stream_name, "disconnect")

    log(:info, "SRT publisher disconnected: #{stream_name}", "srt_publisher_disconnected", %{
      streamName: stream_name,
      remoteAddress: peer,
      bytesReceived: bytes
    })
  end

  defp handle_router_event("rejected", stream_name, peer, _bytes, reason) do
    log(:warning, "SRT publisher rejected: #{reason || "unknown"}", "srt_publisher_rejected", %{
      streamName: stream_name,
      remoteAddress: peer,
      reason: reason
    })
  end

  defp handle_router_event("error", stream_name, peer, _bytes, reason) do
    log(:warning, "SRT publisher error: #{reason || "unknown"}", "srt_publisher_error", %{
      streamName: stream_name,
      remoteAddress: peer,
      reason: reason
    })
  end

  defp handle_router_event("stopped", _stream_name, _peer, _bytes, _reason) do
    log(:info, "SRT router stopped", "srt_router_stopped", %{})
  end

  defp handle_router_event("failed", _stream_name, _peer, _bytes, reason) do
    log(:error, "SRT router failed: #{reason || "unknown"}", "srt_router_failed", %{
      reason: reason
    })
  end

  defp handle_router_event(_event, _stream_name, _peer, _bytes, _reason), do: :ok

  defp enabled? do
    configured_bool("SESAME_DVR_SRT_ROUTER_ENABLED", true)
  end

  defp configured_bind_host do
    configured_string("SESAME_DVR_SRT_BIND_HOST", @default_bind_host)
  end

  defp configured_base_port do
    configured_integer("SESAME_DVR_SRT_BASE_PORT", @default_base_port)
  end

  defp configured_latency_ms do
    configured_integer("SESAME_DVR_SRT_LATENCY_MS", @default_latency_ms)
    |> max(20)
  end

  defp configured_passphrase do
    System.get_env("SESAME_DVR_SRT_PASSPHRASE")
    |> normalize_string()
  end

  defp configured_pbkeylen do
    case configured_integer("SESAME_DVR_SRT_PBKEYLEN", 16) do
      value when value in [0, 16, 24, 32] -> value
      _other -> 16
    end
  end

  defp configured_local_connect_timeout_ms do
    configured_integer(
      "SESAME_DVR_SRT_ROUTER_LOCAL_CONNECT_TIMEOUT_MS",
      @default_local_connect_timeout_ms
    )
  end

  defp configured_local_host do
    configured_string("SESAME_DVR_SRT_ROUTER_LOCAL_HOST", @default_local_host)
  end

  defp configured_local_port_base do
    configured_integer("SESAME_DVR_SRT_ROUTER_LOCAL_PORT_BASE", @default_local_port_base)
  end

  defp configured_local_port_count do
    configured_integer("SESAME_DVR_SRT_ROUTER_LOCAL_PORT_COUNT", @default_local_port_count)
    |> max(1)
  end

  defp configured_string(name, default) do
    name
    |> System.get_env()
    |> normalize_string()
    |> case do
      nil -> default
      value -> value
    end
  end

  defp configured_integer(name, default) do
    case System.get_env(name) do
      value when is_binary(value) ->
        case Integer.parse(String.trim(value)) do
          {parsed, ""} when parsed > 0 -> parsed
          _other -> default
        end

      _other ->
        default
    end
  end

  defp configured_bool(name, default) do
    case System.get_env(name) do
      value when is_binary(value) ->
        String.downcase(String.trim(value)) not in ["0", "false", "no", "off"]

      _other ->
        default
    end
  end

  defp normalize_string(value) when is_binary(value) do
    value
    |> String.trim()
    |> case do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp normalize_string(_value), do: nil

  defp log(level, message, event, metadata) do
    metadata =
      metadata
      |> Map.put(:source, "srt_router")
      |> Map.put(:event, event)
      |> Enum.reject(fn {_key, value} -> is_nil(value) or value == "" end)
      |> Map.new()

    EventLogStore.append(level, message, metadata)
  rescue
    _error -> :ok
  end

  defp call(message, fallback) do
    case Process.whereis(__MODULE__) do
      pid when is_pid(pid) -> GenServer.call(pid, message)
      _other -> fallback
    end
  catch
    :exit, _reason -> fallback
  end
end
