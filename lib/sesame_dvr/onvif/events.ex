defmodule SesameDvr.Onvif.Events do
  @moduledoc false

  alias SesameDvr.Config.OnvifDevice

  @default_timeout_ms 5_000
  @pull_messages_http_timeout_ms 15_000
  @motion_topic "tns1:RuleEngine/CellMotionDetector/Motion"
  @motion_topic_dialect "http://www.onvif.org/ver10/tev/topicExpression/ConcreteSet"

  def event_xaddr(%OnvifDevice{} = device) do
    device
    |> advertised_event_xaddr()
    |> xaddr_for_configured_endpoint(device)
  end

  def supports_pull_point?(%OnvifDevice{} = device) do
    features = get_in(device.capabilities || %{}, ["events", "features"]) || %{}
    truthy?(features["WSPullPointSupport"]) or map_size(features) == 0
  end

  def device_time_offset_ms(%OnvifDevice{} = device, opts \\ []) do
    with {:ok, device_url} <- device_url(device),
         body <- get_system_date_and_time_envelope(device.username, device.password),
         {:ok, response_body} <-
           soap_post(device_url, body, Keyword.get(opts, :timeout_ms, @default_timeout_ms)) do
      parse_device_time_offset_response(
        response_body,
        Keyword.get(opts, :server_now_ms, DateTime.utc_now() |> DateTime.to_unix(:millisecond))
      )
    end
  end

  def create_subscription(%OnvifDevice{} = device, opts \\ []) do
    with {:ok, events_url} <- events_url(device) do
      case create_subscription_request(device, events_url, true, opts) do
        {:ok, subscription} ->
          {:ok, subscription}

        {:error, reason} ->
          if retry_unfiltered_subscription?(reason) do
            create_subscription_request(device, events_url, false, opts)
          else
            {:error, reason}
          end
      end
    end
  end

  def pull_messages(%OnvifDevice{} = device, subscription, opts \\ [])
      when is_map(subscription) do
    case pull_messages_with_metadata(device, subscription, opts) do
      {:ok, %{events: events}} -> {:ok, events}
      {:error, reason} -> {:error, reason}
    end
  end

  def pull_messages_with_metadata(%OnvifDevice{} = device, subscription, opts \\ [])
      when is_map(subscription) do
    url = Map.get(subscription, :url) || Map.get(subscription, "url")

    reference_parameters =
      Map.get(subscription, :reference_parameters) || Map.get(subscription, "referenceParameters")

    body =
      pull_messages_envelope(
        device.username,
        device.password,
        url,
        reference_parameters,
        Keyword.get(opts, :timeout, "PT5S"),
        Keyword.get(opts, :limit, 50)
      )

    case soap_post(url, body, Keyword.get(opts, :timeout_ms, @pull_messages_http_timeout_ms)) do
      {:ok, response_body} -> parse_pull_messages_metadata(response_body)
      {:error, reason} -> {:error, reason}
    end
  end

  def unsubscribe(%OnvifDevice{} = device, subscription, opts \\ []) when is_map(subscription) do
    url = Map.get(subscription, :url) || Map.get(subscription, "url")

    reference_parameters =
      Map.get(subscription, :reference_parameters) || Map.get(subscription, "referenceParameters")

    body = unsubscribe_envelope(device.username, device.password, url, reference_parameters)

    case soap_post(url, body, Keyword.get(opts, :timeout_ms, @default_timeout_ms)) do
      {:ok, _body} -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  def parse_pull_messages(body) when is_binary(body) do
    case parse_pull_messages_metadata(body) do
      {:ok, %{events: events}} -> {:ok, events}
      {:error, reason} -> {:error, reason}
    end
  end

  defp parse_pull_messages_metadata(body) when is_binary(body) do
    cond do
      body =~ "PullMessagesResponse" ->
        blocks = notification_blocks(body)

        {:ok,
         %{
           events:
             blocks
             |> Enum.map(&notification_event/1)
             |> Enum.filter(&motion_event?/1),
           notification_count: length(blocks)
         }}

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  def motion_event?(event) when is_map(event) do
    motion = Map.get(event, :motion, Map.get(event, "motion"))
    is_boolean(motion) or motion_context?(event)
  end

  defp create_subscription_request(device, events_url, use_motion_filter?, opts) do
    body =
      create_subscription_envelope(
        device.username,
        device.password,
        use_motion_filter?,
        Keyword.get(opts, :termination_time, "PT1H")
      )

    case soap_post(events_url, body, Keyword.get(opts, :timeout_ms, @default_timeout_ms)) do
      {:ok, response_body} ->
        parse_subscription_response(response_body, events_url, use_motion_filter?)

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp parse_subscription_response(body, events_url, use_motion_filter?) do
    cond do
      body =~ "CreatePullPointSubscriptionResponse" ->
        address = tag_text(body, "Address")
        url = subscription_url(address, events_url)

        {:ok,
         %{
           url: url,
           events_url: events_url,
           filtered: use_motion_filter?,
           reference_parameters: tag_block(body, "ReferenceParameters"),
           current_time: tag_text(body, "CurrentTime"),
           termination_time: tag_text(body, "TerminationTime")
         }}

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      body =~ "InvalidFilter" or body =~ "TopicExpression" ->
        {:error, :topic_filter_rejected}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  defp retry_unfiltered_subscription?(reason)
       when reason in [:topic_filter_rejected, :unexpected_response],
       do: true

  defp retry_unfiltered_subscription?({:http_status, status, _fault}) when status in 500..599,
    do: true

  defp retry_unfiltered_subscription?({:http_status, status, fault}) when status in 400..499,
    do: topic_filter_fault?(fault)

  defp retry_unfiltered_subscription?({:soap_fault, fault}), do: topic_filter_fault?(fault)

  defp retry_unfiltered_subscription?(_reason), do: false

  defp topic_filter_fault?(fault) when is_binary(fault) do
    fault = String.downcase(fault)

    String.contains?(fault, "invalidfilter") or
      String.contains?(fault, "invalid filter") or
      String.contains?(fault, "topicexpression") or
      String.contains?(fault, "topic expression")
  end

  defp topic_filter_fault?(_fault), do: false

  defp events_url(%OnvifDevice{} = device) do
    cond do
      not is_map(device.capabilities) ->
        {:error, :events_capabilities_missing}

      not is_map(device.capabilities["events"]) ->
        {:error, :events_not_supported}

      not supports_pull_point?(device) ->
        {:error, :pull_point_not_supported}

      is_binary(event_xaddr(device)) ->
        {:ok, event_xaddr(device)}

      true ->
        {:error, :events_xaddr_missing}
    end
  end

  defp device_url(%OnvifDevice{} = device) do
    cond do
      is_binary(device_xaddr(device)) ->
        {:ok, device_xaddr(device)}

      is_binary(device.host) and String.trim(device.host) != "" ->
        {:ok,
         "http://#{device.host}:#{device.port || 80}#{device.path || "/onvif/device_service"}"}

      true ->
        {:error, :device_xaddr_missing}
    end
  end

  defp soap_post(url, body, timeout_ms) do
    client = Application.get_env(:sesame_dvr, :onvif_events_client)

    cond do
      is_function(client, 2) ->
        client.(:soap_post, %{url: url, body: body, timeout_ms: timeout_ms})

      true ->
        headers = [
          {~c"accept", ~c"application/soap+xml, text/xml"},
          {~c"connection", ~c"close"}
        ]

        request =
          {String.to_charlist(url), headers, ~c"application/soap+xml; charset=utf-8", body}

        http_options = [timeout: timeout_ms, connect_timeout: timeout_ms]
        options = [body_format: :binary]

        case :httpc.request(:post, request, http_options, options) do
          {:ok, {{_version, status, _reason}, _headers, response_body}} when status in 200..299 ->
            {:ok, response_body}

          {:ok, {{_version, status, _reason}, _headers, response_body}}
          when status in [401, 403] ->
            {:error, {:auth_failed, status, fault_text(response_body)}}

          {:ok, {{_version, status, _reason}, _headers, response_body}} ->
            {:error, {:http_status, status, fault_text(response_body)}}

          {:error, reason} ->
            {:error, reason}
        end
    end
  catch
    :exit, reason -> {:error, {:exit, reason}}
  end

  defp create_subscription_envelope(username, password, use_motion_filter?, termination_time) do
    security = wsse_security_header(username, password)
    filter = if use_motion_filter?, do: motion_filter(), else: ""

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope
      xmlns:s="http://www.w3.org/2003/05/soap-envelope"
      xmlns:tev="http://www.onvif.org/ver10/events/wsdl"
      xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2"
      xmlns:tns1="http://www.onvif.org/ver10/topics">
      <s:Header>#{security}</s:Header>
      <s:Body>
        <tev:CreatePullPointSubscription>
          #{filter}
          <tev:InitialTerminationTime>#{xml_escape(termination_time)}</tev:InitialTerminationTime>
        </tev:CreatePullPointSubscription>
      </s:Body>
    </s:Envelope>
    """
  end

  defp get_system_date_and_time_envelope(username, password) do
    security = wsse_security_header(username, password)

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope
      xmlns:s="http://www.w3.org/2003/05/soap-envelope"
      xmlns:tds="http://www.onvif.org/ver10/device/wsdl">
      <s:Header>#{security}</s:Header>
      <s:Body>
        <tds:GetSystemDateAndTime/>
      </s:Body>
    </s:Envelope>
    """
  end

  defp motion_filter do
    """
    <tev:Filter>
      <wsnt:TopicExpression Dialect="#{@motion_topic_dialect}">#{@motion_topic}</wsnt:TopicExpression>
    </tev:Filter>
    """
  end

  defp parse_device_time_offset_response(body, server_now_ms) when is_binary(body) do
    cond do
      body =~ "GetSystemDateAndTimeResponse" ->
        system_time = tag_block(body, "SystemDateAndTime")
        utc_ms = system_date_time_ms(system_time, "UTCDateTime")
        local_ms = naive_date_time_ms(system_time, "LocalDateTime")

        offset_ms =
          cond do
            is_integer(local_ms) ->
              local_ms - server_now_ms

            is_integer(utc_ms) ->
              utc_ms - server_now_ms

            true ->
              nil
          end

        if is_integer(offset_ms) do
          {:ok,
           %{
             event_time_offset_ms: offset_ms,
             camera_utc_ms: utc_ms,
             camera_local_ms: local_ms
           }}
        else
          {:error, :device_time_unavailable}
        end

      auth_fault?(body) ->
        {:error, {:auth_failed, fault_text(body)}}

      fault_text(body) ->
        {:error, {:soap_fault, fault_text(body)}}

      true ->
        {:error, :unexpected_response}
    end
  end

  defp system_date_time_ms(nil, _tag), do: nil

  defp system_date_time_ms(body, tag) do
    body
    |> tag_block(tag)
    |> date_time_parts()
    |> case do
      {year, month, day, hour, minute, second}
      when is_integer(year) and is_integer(month) and is_integer(day) and is_integer(hour) and
             is_integer(minute) and is_integer(second) ->
        with {:ok, date} <- Date.new(year, month, day),
             {:ok, time} <- Time.new(hour, minute, second),
             {:ok, datetime} <- DateTime.new(date, time, "Etc/UTC") do
          DateTime.to_unix(datetime, :millisecond)
        else
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp naive_date_time_ms(nil, _tag), do: nil

  defp naive_date_time_ms(body, tag) do
    body
    |> tag_block(tag)
    |> date_time_parts()
    |> case do
      {year, month, day, hour, minute, second}
      when is_integer(year) and is_integer(month) and is_integer(day) and is_integer(hour) and
             is_integer(minute) and is_integer(second) ->
        with {:ok, date} <- Date.new(year, month, day),
             {:ok, time} <- Time.new(hour, minute, second),
             {:ok, naive} <- NaiveDateTime.new(date, time) do
          naive
          |> DateTime.from_naive!("Etc/UTC")
          |> DateTime.to_unix(:millisecond)
        else
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp date_time_parts(nil), do: nil

  defp date_time_parts(body) do
    with year when is_integer(year) <- int_tag(body, "Year"),
         month when is_integer(month) <- int_tag(body, "Month"),
         day when is_integer(day) <- int_tag(body, "Day"),
         hour when is_integer(hour) <- int_tag(body, "Hour"),
         minute when is_integer(minute) <- int_tag(body, "Minute"),
         second when is_integer(second) <- int_tag(body, "Second") do
      {year, month, day, hour, minute, second}
    else
      _other -> nil
    end
  end

  defp int_tag(body, tag) do
    case tag_text(body, tag) do
      value when is_binary(value) ->
        case Integer.parse(value) do
          {integer, ""} -> integer
          _other -> nil
        end

      _other ->
        nil
    end
  end

  defp pull_messages_envelope(username, password, url, reference_parameters, timeout, limit) do
    header = [
      wsse_security_header(username, password),
      wsa_to(url),
      reference_parameters_header(reference_parameters)
    ]

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope
      xmlns:s="http://www.w3.org/2003/05/soap-envelope"
      xmlns:tev="http://www.onvif.org/ver10/events/wsdl"
      xmlns:wsa="http://www.w3.org/2005/08/addressing">
      <s:Header>#{Enum.join(header, "")}</s:Header>
      <s:Body>
        <tev:PullMessages>
          <tev:Timeout>#{xml_escape(timeout)}</tev:Timeout>
          <tev:MessageLimit>#{limit}</tev:MessageLimit>
        </tev:PullMessages>
      </s:Body>
    </s:Envelope>
    """
  end

  defp unsubscribe_envelope(username, password, url, reference_parameters) do
    header = [
      wsse_security_header(username, password),
      wsa_to(url),
      reference_parameters_header(reference_parameters)
    ]

    """
    <?xml version="1.0" encoding="UTF-8"?>
    <s:Envelope
      xmlns:s="http://www.w3.org/2003/05/soap-envelope"
      xmlns:wsnt="http://docs.oasis-open.org/wsn/b-2"
      xmlns:wsa="http://www.w3.org/2005/08/addressing">
      <s:Header>#{Enum.join(header, "")}</s:Header>
      <s:Body>
        <wsnt:Unsubscribe/>
      </s:Body>
    </s:Envelope>
    """
  end

  defp wsa_to(nil), do: ""
  defp wsa_to(url), do: "<wsa:To>#{xml_escape(url)}</wsa:To>"

  defp reference_parameters_header(nil), do: ""
  defp reference_parameters_header(""), do: ""
  defp reference_parameters_header(value), do: value

  defp notification_blocks(body) do
    ~r/<(?:[\w.-]+:)?NotificationMessage(?:\s[^>]*)?>(.*?)<\/(?:[\w.-]+:)?NotificationMessage>/s
    |> Regex.scan(body)
    |> Enum.map(fn [_full, block] -> block end)
  end

  defp notification_event(block) do
    message_attrs = block |> tag_block("Message") |> tag_attrs("Message")
    source = block |> tag_block("Source") |> simple_items()
    data = block |> tag_block("Data") |> simple_items()

    event = %{
      receivedAt: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      eventTime: message_attrs["UtcTime"],
      topic: tag_text(block, "Topic"),
      operation: message_attrs["PropertyOperation"],
      source: source,
      data: data,
      raw: truncate(block, 8_000)
    }

    Map.put(event, :motion, motion_value(event))
  end

  defp simple_items(nil), do: %{}

  defp simple_items(block) do
    ~r/<(?:[\w.-]+:)?SimpleItem\b([^>]*)\/?>/s
    |> Regex.scan(block)
    |> Enum.reduce(%{}, fn [_full, attrs_text], acc ->
      attrs = parse_attrs(attrs_text)
      name = attrs["Name"]
      value = attrs["Value"]

      if is_binary(name) and name != "" do
        Map.put(acc, name, normalize_simple_value(value))
      else
        acc
      end
    end)
  end

  defp motion_value(%{data: data} = event) when is_map(data) do
    case motion_item_value(data) do
      motion when is_boolean(motion) -> motion
      nil -> state_item_motion_value(data, event)
    end
  end

  defp motion_item_value(data) when is_map(data) do
    data
    |> Enum.reduce_while(nil, fn {key, value}, acc ->
      if key |> to_string() |> String.downcase() |> String.contains?("motion") do
        case normalize_bool(value) do
          motion when is_boolean(motion) -> {:halt, motion}
          nil -> {:cont, acc}
        end
      else
        {:cont, acc}
      end
    end)
  end

  defp state_item_motion_value(data, event) when is_map(data) do
    if motion_context?(event) do
      simple_item_bool(data, ["state"])
    end
  end

  defp simple_item_bool(data, names) when is_map(data) do
    Enum.reduce_while(data, nil, fn {key, value}, acc ->
      name = key |> to_string() |> String.downcase()

      if name in names do
        case normalize_bool(value) do
          motion when is_boolean(motion) -> {:halt, motion}
          nil -> {:cont, acc}
        end
      else
        {:cont, acc}
      end
    end)
  end

  defp motion_context?(event) when is_map(event) do
    event
    |> motion_context_text()
    |> String.contains?("motion")
  end

  defp motion_context_text(event) do
    [
      event[:topic],
      event["topic"],
      event[:operation],
      event["operation"],
      inspect(event[:source] || event["source"] || %{}),
      inspect(event[:data] || event["data"] || %{})
    ]
    |> Enum.join(" ")
    |> String.downcase()
  end

  defp normalize_bool(value) when is_boolean(value), do: value

  defp normalize_bool(value) when is_binary(value) do
    case value |> String.trim() |> String.downcase() do
      "true" -> true
      "1" -> true
      "yes" -> true
      "false" -> false
      "0" -> false
      "no" -> false
      _other -> nil
    end
  end

  defp normalize_bool(_value), do: nil

  defp normalize_simple_value(nil), do: nil

  defp normalize_simple_value(value) do
    case normalize_bool(value) do
      nil -> value
      bool -> bool
    end
  end

  defp tag_attrs(body, tag) do
    case Regex.run(~r/<(?:[\w.-]+:)?#{tag}\b([^>]*)>/s, body) do
      [_full, attrs] -> parse_attrs(attrs)
      _other -> %{}
    end
  end

  defp parse_attrs(attrs) do
    ~r/([A-Za-z_:][\w:.-]*)\s*=\s*(?:"([^"]*)"|'([^']*)')/
    |> Regex.scan(attrs || "")
    |> Map.new(fn
      [_full, key, double_value, single_value] ->
        {local_name(key), xml_unescape(attr_value(double_value, single_value))}

      [_full, key, value] ->
        {local_name(key), xml_unescape(value)}
    end)
  end

  defp attr_value(value, _other) when is_binary(value) and value != "", do: value
  defp attr_value(_value, other) when is_binary(other), do: other
  defp attr_value(_value, _other), do: ""

  defp local_name(key) do
    key
    |> String.split(":")
    |> List.last()
  end

  defp advertised_event_xaddr(%OnvifDevice{} = device) do
    get_in(device.capabilities || %{}, ["events", "xaddr"])
  end

  defp device_xaddr(%OnvifDevice{} = device) do
    device.capabilities
    |> get_in(["device", "xaddr"])
    |> xaddr_for_configured_endpoint(device)
  end

  defp xaddr_for_configured_endpoint(nil, _device), do: nil

  defp xaddr_for_configured_endpoint(xaddr, %OnvifDevice{} = device) when is_binary(xaddr) do
    original = String.trim(xaddr)

    with %URI{scheme: scheme, host: xaddr_host} = uri
         when is_binary(scheme) and is_binary(xaddr_host) <-
           URI.parse(original),
         true <- scheme in ["http", "https"],
         device_host when is_binary(device_host) <- configured_host(device),
         false <- same_host?(xaddr_host, device_host) do
      uri
      |> Map.put(:host, device_host)
      |> Map.put(:port, device.port || uri.port || default_port(scheme))
      |> URI.to_string()
    else
      _other -> original
    end
  end

  defp xaddr_for_configured_endpoint(_xaddr, _device), do: nil

  defp configured_host(%OnvifDevice{host: host}) when is_binary(host) do
    host = String.trim(host)
    if host == "", do: nil, else: unbracket_host(host)
  end

  defp configured_host(_device), do: nil

  defp subscription_url(address, events_url) when is_binary(address) and is_binary(events_url) do
    address = String.trim(address)

    with true <- String.starts_with?(address, ["http://", "https://"]),
         %URI{host: event_host} = event_uri when is_binary(event_host) <- URI.parse(events_url),
         %URI{host: address_host} = address_uri when is_binary(address_host) <- URI.parse(address) do
      if same_origin?(address_uri, event_uri) do
        address
      else
        address_uri
        |> Map.put(:scheme, event_uri.scheme || address_uri.scheme)
        |> Map.put(:host, event_uri.host)
        |> Map.put(:port, event_uri.port)
        |> URI.to_string()
      end
    else
      _other -> events_url
    end
  end

  defp subscription_url(_address, events_url), do: events_url

  defp same_origin?(left, right) do
    same_host?(left.host, right.host) and uri_port(left) == uri_port(right) and
      left.scheme == right.scheme
  end

  defp same_host?(left, right) when is_binary(left) and is_binary(right) do
    normalize_host(left) == normalize_host(right)
  end

  defp same_host?(_left, _right), do: false

  defp normalize_host(host) do
    host
    |> unbracket_host()
    |> String.downcase()
  end

  defp unbracket_host(host) do
    host
    |> String.trim()
    |> String.trim_leading("[")
    |> String.trim_trailing("]")
  end

  defp uri_port(%URI{port: port}) when is_integer(port), do: port
  defp uri_port(%URI{scheme: scheme}), do: default_port(scheme)

  defp default_port("https"), do: 443
  defp default_port(_scheme), do: 80

  defp tag_block(nil, _tag), do: nil

  defp tag_block(body, tag) do
    pattern = ~r/<(?:[\w.-]+:)?#{tag}(?:\s[^>]*)?>(.*?)<\/(?:[\w.-]+:)?#{tag}>/s

    case Regex.run(pattern, body) do
      [_full, value] -> value
      _other -> nil
    end
  end

  defp tag_text(body, tag) do
    case Regex.run(~r/<(?:[\w.-]+:)?#{tag}[^>]*>(.*?)<\/(?:[\w.-]+:)?#{tag}>/s, body) do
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

  defp truthy?(true), do: true
  defp truthy?("1"), do: true
  defp truthy?(value) when is_binary(value), do: String.downcase(value) == "true"
  defp truthy?(_value), do: false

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

  defp truncate(value, max_bytes) when byte_size(value) <= max_bytes, do: value
  defp truncate(value, max_bytes), do: String.slice(value, 0, max_bytes) <> "..."
end
