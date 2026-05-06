defmodule SesameDvr.LogRedactor do
  @moduledoc false

  @url_with_userinfo ~r/\b([a-z][a-z0-9+.-]*:\/\/)([^\/\s?#@]+)@/i

  def redact_url(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host, userinfo: userinfo} = uri
      when is_binary(scheme) and is_binary(host) and is_binary(userinfo) ->
        URI.to_string(%URI{uri | userinfo: "<redacted>"})

      _other ->
        url
    end
  end

  def redact_url(value), do: value

  def redact_text(text) when is_binary(text) do
    Regex.replace(@url_with_userinfo, text, "\\1<redacted>@")
  end

  def redact_text(value), do: value
end
