defmodule SesameDvr.EdgeAgents.Redaction do
  @moduledoc false

  @redacted "[redacted]"
  @sensitive_key_parts [
    "authorization",
    "credential",
    "password",
    "secret",
    "token",
    "apikey",
    "api_key"
  ]

  def redacted, do: @redacted

  def redact(value) when is_map(value) do
    Map.new(value, fn {key, value} ->
      if sensitive_key?(key) do
        {key, @redacted}
      else
        {key, redact(value)}
      end
    end)
  end

  def redact(value) when is_list(value), do: Enum.map(value, &redact/1)
  def redact(value) when is_binary(value), do: redact_string(value)
  def redact(value), do: value

  def redact_string(value) when is_binary(value) do
    value
    |> redact_url_credentials()
    |> redact_query_secrets()
    |> redact_bearer_tokens()
  end

  defp sensitive_key?(key) do
    normalized =
      key
      |> to_string()
      |> Macro.underscore()
      |> String.downcase()

    Enum.any?(@sensitive_key_parts, &String.contains?(normalized, &1))
  end

  defp redact_url_credentials(value) do
    Regex.replace(
      ~r{([a-z][a-z0-9+.-]*://)([^/\s:@]+):([^@\s/]+)@}i,
      value,
      "\\1#{@redacted}@"
    )
  end

  defp redact_query_secrets(value) do
    Regex.replace(
      ~r/([?&](?:token|agentSecret|password|secret|key|api_key)=)[^&#\s]+/i,
      value,
      "\\1#{@redacted}"
    )
  end

  defp redact_bearer_tokens(value) do
    Regex.replace(~r/\b(Bearer)\s+[A-Za-z0-9._~+\/=-]+/i, value, "\\1 #{@redacted}")
  end
end
