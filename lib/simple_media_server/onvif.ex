defmodule SimpleMediaServer.Onvif do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Config.Loader
  alias SimpleMediaServer.Config.OnvifDevice
  alias SimpleMediaServer.Config.Store
  alias SimpleMediaServer.Config.Writer
  alias SimpleMediaServer.EventLogStore

  @default_path "/onvif/device_service"
  @default_ports [80, 8000, 8080, 8899]
  @default_timeout_ms 2_000
  @default_page_size 50
  @max_page_size 200

  def list_devices(params \\ %{}) do
    devices = Store.onvif_devices()
    page_size = page_size(params["pageSize"] || params[:page_size])
    page = page(params["page"] || params[:page], length(devices), page_size)
    total = length(devices)
    pages = max(1, ceil(total / page_size))
    start = (page - 1) * page_size

    %{
      devices: devices |> Enum.slice(start, page_size) |> Enum.map(&device_json/1),
      page: page,
      pageSize: page_size,
      total: total,
      totalPages: pages
    }
  end

  def add_device(raw) when is_map(raw) do
    with {:ok, device} <- normalize_device(raw),
         {:ok, device} <- Store.add_onvif_device(device) do
      EventLogStore.append(:info, "ONVIF device added: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_added",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, device_json(device)}
    end
  end

  def modify_device(id, raw) when is_binary(id) and is_map(raw) do
    with {:ok, existing} <- fetch_device(id),
         {:ok, device} <- normalize_device(raw, existing),
         {:ok, device} <- Store.update_onvif_device(device) do
      EventLogStore.append(:info, "ONVIF device updated: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_updated",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, device_json(device)}
    end
  end

  def delete_device(id) when is_binary(id) do
    with {:ok, device} <- Store.delete_onvif_device(id) do
      EventLogStore.append(:warning, "ONVIF device deleted: #{device.host}:#{device.port}", %{
        source: "onvif",
        event: "onvif_device_deleted",
        id: device.id,
        host: device.host,
        port: device.port
      })

      {:ok, %{id: device.id, deleted: true}}
    end
  end

  def check_device(id, opts \\ []) when is_binary(id) do
    with {:ok, device} <- fetch_device(id) do
      checked = probe_device(device, opts)
      updated = merge_probe_result(device, checked)

      case Store.update_onvif_device(updated) do
        {:ok, saved} -> {:ok, device_json(saved)}
        {:error, _reason} = error -> error
      end
    end
  end

  def scan_from_config(opts \\ []) do
    config = Store.get()
    existing_keys = config.onvif_devices |> Enum.map(&Config.onvif_device_key/1) |> MapSet.new()
    candidates = candidates_from_cameras(config.cameras, opts)

    new_candidates =
      Enum.reject(candidates, &MapSet.member?(existing_keys, Config.onvif_device_key(&1)))

    EventLogStore.append(:info, "ONVIF scan started", %{
      source: "onvif",
      event: "onvif_scan_started",
      candidates: length(candidates),
      tested: length(new_candidates),
      skippedExisting: length(candidates) - length(new_candidates)
    })

    checked = probe_candidates(new_candidates, opts)
    successful = checked |> Enum.filter(&(&1.last_status == "ok")) |> Enum.map(&with_scan_id/1)

    with {:ok, added} <- Store.merge_onvif_devices(successful) do
      EventLogStore.append(:info, "ONVIF scan completed", %{
        source: "onvif",
        event: "onvif_scan_completed",
        candidates: length(candidates),
        tested: length(new_candidates),
        added: length(added),
        failed: Enum.count(checked, &(&1.last_status != "ok"))
      })

      {:ok,
       %{
         candidates: Enum.map(candidates, &device_json/1),
         tested: Enum.map(checked, &device_json/1),
         added: Enum.map(added, &device_json/1),
         skippedExisting: length(candidates) - length(new_candidates),
         failed: Enum.count(checked, &(&1.last_status != "ok")),
         devices: list_devices()
       }}
    end
  end

  def candidates_from_cameras(cameras, opts \\ []) when is_list(cameras) do
    ports = scan_ports(opts)

    cameras
    |> Enum.flat_map(&candidates_from_camera(&1, ports))
    |> merge_candidate_duplicates()
  end

  def device_json(%OnvifDevice{} = device), do: Writer.onvif_device_to_map(device)

  defp probe_candidates(candidates, opts) do
    timeout_ms = Keyword.get(opts, :timeout_ms, @default_timeout_ms)
    max_concurrency = Keyword.get(opts, :max_concurrency, 8)

    candidates
    |> Task.async_stream(&probe_device(&1, opts),
      max_concurrency: max(1, max_concurrency),
      timeout: timeout_ms + 1_000,
      on_timeout: :kill_task
    )
    |> Enum.zip(candidates)
    |> Enum.map(fn
      {{:ok, %OnvifDevice{} = checked}, _candidate} ->
        checked

      {{:exit, reason}, candidate} ->
        apply_probe_result(
          candidate,
          DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
          {:error, reason}
        )
    end)
  end

  defp normalize_device(raw, existing \\ nil) do
    base =
      case existing do
        %OnvifDevice{} -> Writer.onvif_device_to_map(existing)
        _other -> %{}
      end

    raw =
      raw
      |> stringify_keys()
      |> normalize_alias_keys()

    merged =
      base
      |> Map.merge(raw)
      |> maybe_put_existing_id(existing)

    case Loader.build_onvif_device(merged) do
      {:ok, %OnvifDevice{} = device} -> {:ok, device}
      {:error, reason} -> {:error, {:invalid_onvif_device, reason}}
    end
  end

  defp fetch_device(id) do
    case Store.fetch_onvif_device(id) do
      {:ok, %OnvifDevice{} = device} -> {:ok, device}
      :error -> {:error, :not_found}
    end
  end

  defp stringify_keys(raw) do
    Map.new(raw, fn
      {key, value} when is_atom(key) -> {Atom.to_string(key), value}
      {key, value} -> {key, value}
    end)
  end

  defp normalize_alias_keys(raw) do
    raw
    |> alias_key("firmware_version", "firmwareVersion")
    |> alias_key("serial_number", "serialNumber")
    |> alias_key("hardware_id", "hardwareId")
    |> alias_key("last_status", "lastStatus")
    |> alias_key("last_error", "lastError")
    |> alias_key("last_checked_at", "lastCheckedAt")
    |> alias_key("source_streams", "sourceStreams")
  end

  defp alias_key(raw, from, to) do
    if Map.has_key?(raw, from) and not Map.has_key?(raw, to) do
      raw |> Map.put(to, Map.fetch!(raw, from)) |> Map.delete(from)
    else
      raw
    end
  end

  defp maybe_put_existing_id(raw, %OnvifDevice{id: id}), do: Map.put(raw, "id", id)
  defp maybe_put_existing_id(raw, _existing), do: raw

  defp candidates_from_camera(%Camera{source: source, name: name}, ports) do
    case URI.parse(source || "") do
      %URI{scheme: scheme, host: host} = uri
      when scheme in ["rtsp", "rtsps"] and is_binary(host) ->
        {username, password} = credentials_from_userinfo(uri.userinfo)
        candidate_ports = ports_from_uri(uri.port, ports)

        Enum.map(candidate_ports, fn port ->
          %OnvifDevice{
            id: nil,
            host: normalize_host(host),
            port: port,
            path: @default_path,
            username: username,
            password: password,
            source_streams: [name]
          }
          |> with_scan_id()
        end)

      _other ->
        []
    end
  end

  defp merge_candidate_duplicates(candidates) do
    candidates
    |> Enum.reduce(%{}, fn candidate, acc ->
      key = Config.onvif_device_key(candidate)

      Map.update(acc, key, candidate, fn existing ->
        streams =
          (existing.source_streams ++ candidate.source_streams)
          |> Enum.reject(&is_nil/1)
          |> Enum.uniq()

        %{existing | source_streams: streams}
      end)
    end)
    |> Map.values()
    |> Enum.sort_by(&{&1.host, &1.port, &1.username || ""})
  end

  defp credentials_from_userinfo(nil), do: {nil, nil}

  defp credentials_from_userinfo(userinfo) do
    case String.split(userinfo, ":", parts: 2) do
      [username, password] -> {decode_userinfo(username), decode_userinfo(password)}
      [username] -> {decode_userinfo(username), nil}
    end
  end

  defp decode_userinfo(nil), do: nil
  defp decode_userinfo(value), do: URI.decode(value)

  defp ports_from_uri(nil, ports), do: ports
  defp ports_from_uri(554, ports), do: ports
  defp ports_from_uri(port, ports) when is_integer(port), do: Enum.uniq([80, port | ports])

  defp scan_ports(opts) do
    case Keyword.get(opts, :ports, @default_ports) do
      ports when is_list(ports) ->
        ports
        |> Enum.filter(&is_integer/1)
        |> Enum.filter(&(&1 >= 1 and &1 <= 65_535))
        |> Enum.uniq()

      _other ->
        @default_ports
    end
  end

  defp page_size(nil), do: @default_page_size

  defp page_size(value) do
    case parse_integer(value) do
      integer when integer >= 1 -> min(integer, @max_page_size)
      _other -> @default_page_size
    end
  end

  defp page(nil, _total, _page_size), do: 1

  defp page(value, total, page_size) do
    pages = max(1, ceil(total / page_size))

    case parse_integer(value) do
      integer when integer >= 1 -> min(integer, pages)
      _other -> 1
    end
  end

  defp parse_integer(value) when is_integer(value), do: value

  defp parse_integer(value) when is_binary(value) do
    case Integer.parse(String.trim(value)) do
      {integer, ""} -> integer
      _other -> nil
    end
  end

  defp parse_integer(_value), do: nil

  defp probe_device(%OnvifDevice{} = device, opts) do
    probe_fun =
      Keyword.get(opts, :probe_fun) || Application.get_env(:simple_media_server, :onvif_probe_fun)

    result =
      cond do
        is_function(probe_fun, 1) -> probe_fun.(device)
        is_function(probe_fun, 2) -> probe_fun.(device, opts)
        true -> soap_probe(device, Keyword.get(opts, :timeout_ms, @default_timeout_ms))
      end

    checked_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    apply_probe_result(device, checked_at, result)
  end

  defp soap_probe(%OnvifDevice{} = device, timeout_ms) do
    url = onvif_url(device)
    body = device_information_envelope(device.username, device.password)
    headers = [{~c"accept", ~c"application/soap+xml, text/xml"}]
    request = {String.to_charlist(url), headers, ~c"application/soap+xml; charset=utf-8", body}
    http_options = [timeout: timeout_ms, connect_timeout: timeout_ms]
    options = [body_format: :binary]

    case :httpc.request(:post, request, http_options, options) do
      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
        parse_device_information(response_body)

      {:ok, {{_version, status, _reason}, _headers, response_body}} when status in [401, 403] ->
        {:error, {:auth_failed, status, fault_text(response_body)}}

      {:ok, {{_version, status, _reason}, _headers, response_body}} ->
        {:error, {:http_status, status, fault_text(response_body)}}

      {:error, reason} ->
        {:error, reason}
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  defp parse_device_information(body) when is_binary(body) do
    cond do
      body =~ "GetDeviceInformationResponse" ->
        {:ok,
         %{
           manufacturer: tag_text(body, "Manufacturer"),
           model: tag_text(body, "Model"),
           firmware_version: tag_text(body, "FirmwareVersion"),
           serial_number: tag_text(body, "SerialNumber"),
           hardware_id: tag_text(body, "HardwareId")
         }}

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  defp apply_probe_result(device, checked_at, {:ok, info}) when is_map(info) do
    %{
      device
      | manufacturer: string_or_nil(info[:manufacturer] || info["manufacturer"]),
        model: string_or_nil(info[:model] || info["model"]),
        firmware_version: string_or_nil(info[:firmware_version] || info["firmwareVersion"]),
        serial_number: string_or_nil(info[:serial_number] || info["serialNumber"]),
        hardware_id: string_or_nil(info[:hardware_id] || info["hardwareId"]),
        last_status: "ok",
        last_error: nil,
        last_checked_at: checked_at
    }
  end

  defp apply_probe_result(device, checked_at, {:error, reason}) do
    %{device | last_status: "error", last_error: inspect(reason), last_checked_at: checked_at}
  end

  defp apply_probe_result(device, checked_at, other) do
    %{device | last_status: "error", last_error: inspect(other), last_checked_at: checked_at}
  end

  defp merge_probe_result(device, checked) do
    %{
      device
      | manufacturer: checked.manufacturer,
        model: checked.model,
        firmware_version: checked.firmware_version,
        serial_number: checked.serial_number,
        hardware_id: checked.hardware_id,
        last_status: checked.last_status,
        last_error: checked.last_error,
        last_checked_at: checked.last_checked_at
    }
  end

  defp with_scan_id(%OnvifDevice{} = device) do
    %{device | id: device.id || generated_id(device)}
  end

  defp generated_id(%OnvifDevice{} = device) do
    device
    |> Config.onvif_device_key()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
    |> binary_part(0, 16)
  end

  defp onvif_url(%OnvifDevice{} = device) do
    host = format_host(device.host)
    "http://#{host}:#{device.port}#{device.path}"
  end

  defp format_host(host) do
    if String.contains?(host, ":") and not String.starts_with?(host, "[") do
      "[#{host}]"
    else
      host
    end
  end

  defp device_information_envelope(username, password) do
    security = wsse_security_header(username, password)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope xmlns:s="http://www.w3.org/2003/05/soap-envelope" xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
      <s:Header>#{security}</s:Header>
      <s:Body>
        <tds:GetDeviceInformation/>
      </s:Body>
    </s:Envelope>
    """
  end

  defp wsse_security_header(nil, _password), do: ""
  defp wsse_security_header("", _password), do: ""

  defp wsse_security_header(username, password) do
    password = password || ""
    nonce = :crypto.strong_rand_bytes(16)
    created = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
    digest = :crypto.hash(:sha, nonce <> created <> password) |> Base.encode64()

    """
    <wsse:Security s:mustUnderstand="1"
      xmlns:wsse="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd"
      xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
      <wsse:UsernameToken>
        <wsse:Username>#{xml_escape(username)}</wsse:Username>
        <wsse:Password Type="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-username-token-profile-1.0#PasswordDigest">#{digest}</wsse:Password>
        <wsse:Nonce EncodingType="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-soap-message-security-1.0#Base64Binary">#{Base.encode64(nonce)}</wsse:Nonce>
        <wsu:Created>#{created}</wsu:Created>
      </wsse:UsernameToken>
    </wsse:Security>
    """
  end

  defp tag_text(body, tag) do
    case Regex.run(~r/<(?:\w+:)?#{tag}[^>]*>(.*?)<\/(?:\w+:)?#{tag}>/s, body) do
      [_full, value] -> value |> strip_xml() |> xml_unescape() |> string_or_nil()
      _other -> nil
    end
  end

  defp fault_text(body) when is_binary(body) do
    tag_text(body, "Text") || tag_text(body, "Reason") || tag_text(body, "faultstring")
  end

  defp auth_fault?(body) do
    body =~ "NotAuthorized" or body =~ "InvalidSecurity" or body =~ "FailedAuthentication" or
      body =~ "Unauthorized"
  end

  defp strip_xml(value) do
    value
    |> String.replace(~r/<[^>]+>/, "")
    |> String.trim()
  end

  defp xml_escape(value) do
    value
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
    |> String.replace("'", "&apos;")
  end

  defp xml_unescape(value) do
    value
    |> String.replace("&apos;", "'")
    |> String.replace("&quot;", "\"")
    |> String.replace("&gt;", ">")
    |> String.replace("&lt;", "<")
    |> String.replace("&amp;", "&")
  end

  defp string_or_nil(nil), do: nil

  defp string_or_nil(value) do
    value = value |> to_string() |> String.trim()
    if value == "", do: nil, else: value
  end

  defp normalize_host(host) do
    host
    |> String.trim()
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
    |> String.downcase()
  end
end
