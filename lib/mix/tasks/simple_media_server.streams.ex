defmodule Mix.Tasks.SimpleMediaServer.Streams do
  @moduledoc """
  Manages Simple DVR streams through the running HTTP API.

  Examples:

      mix simple_media_server.streams list
      mix simple_media_server.streams show cam1
      mix simple_media_server.streams add --name cam3 --source rtsp://user:pass@host/stream --retention-days 7
      mix simple_media_server.streams add --file camera.json
      mix simple_media_server.streams modify cam1 --source rtsp://user:pass@host/new-stream
      mix simple_media_server.streams modify cam1 --data '{"retentionDays":14}'
      mix simple_media_server.streams stop cam1
      mix simple_media_server.streams start cam1
      mix simple_media_server.streams disable cam1
      mix simple_media_server.streams enable cam1
      mix simple_media_server.streams delete cam1
      mix simple_media_server.streams bulk start cam1 cam2 cam3
      mix simple_media_server.streams bulk-status bulk-1

  The default API URL is `SIMPLE_MEDIA_SERVER_API_URL`, or `http://127.0.0.1:$PORT`,
  or `http://127.0.0.1:3000`. Override it with `--base-url`.
  """

  use Mix.Task

  alias SimpleMediaServer.Config.RetentionDuration

  @shortdoc "Manage Simple DVR streams through the HTTP API"

  @usage """
  Usage:
    mix simple_media_server.streams list
    mix simple_media_server.streams show NAME
    mix simple_media_server.streams add --name NAME --source URL [options]
    mix simple_media_server.streams modify NAME [options]
    mix simple_media_server.streams start NAME
    mix simple_media_server.streams stop NAME
    mix simple_media_server.streams enable NAME
    mix simple_media_server.streams disable NAME
    mix simple_media_server.streams delete NAME
    mix simple_media_server.streams bulk ACTION NAME...
    mix simple_media_server.streams bulk-status JOB_ID

  Common options:
    --base-url URL        API base URL
    --token TOKEN         Management API token
    --file PATH          Read JSON body from a file
    --data JSON          Read JSON body from an inline object
    --disabled           Add or modify with enabled=false
    --retention-days V   Set retentionDays; days by default, or suffix d/h/m
  """

  @switches [
    help: :boolean,
    base_url: :string,
    token: :string,
    json: :boolean,
    name: :string,
    source: :string,
    enabled: :boolean,
    disabled: :boolean,
    retention_days: :string,
    clear_retention_days: :boolean,
    disable_audio: :boolean,
    enable_audio: :boolean,
    audio_arg: :keep,
    clear_audio_args: :boolean,
    ffmpeg_input_arg: :keep,
    clear_ffmpeg_input_args: :boolean,
    ffmpeg_arg: :keep,
    clear_ffmpeg_args: :boolean,
    rtmp_push_url: :string,
    clear_rtmp_push_url: :boolean,
    file: :string,
    data: :string
  ]

  @aliases [h: :help, u: :base_url, n: :name]

  @impl true
  def run(args) do
    Mix.Task.run("app.config")

    {opts, argv, invalid} = OptionParser.parse(args, strict: @switches, aliases: @aliases)
    if invalid != [], do: Mix.raise("Invalid option(s): #{inspect(invalid)}")

    if Keyword.get(opts, :help, false) do
      Mix.shell().info(@usage)
    else
      run_command(opts, argv)
    end
  end

  defp run_command(opts, argv) do
    :ok = ensure_http_client_started()

    base_url = base_url(opts)
    token = Keyword.get(opts, :token) || System.get_env("SIMPLE_MEDIA_SERVER_MANAGEMENT_TOKEN")
    json_output? = Keyword.get(opts, :json, false)

    case argv do
      ["list"] ->
        request(:get, base_url, "/api/streams", nil, token, json_output?)

      ["show", name] ->
        request(:get, base_url, stream_path(name), nil, token, json_output?)

      ["add"] ->
        request(:post, base_url, "/api/streams", add_body(opts), token, json_output?)

      ["modify", name] ->
        request(:put, base_url, stream_path(name), patch_body(opts), token, json_output?)

      ["start", name] ->
        request(:post, base_url, stream_path(name) <> "/start", %{}, token, json_output?)

      ["start" | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body("start", names),
          token,
          json_output?
        )

      ["stop", name] ->
        request(:post, base_url, stream_path(name) <> "/stop", %{}, token, json_output?)

      ["stop" | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body("stop", names),
          token,
          json_output?
        )

      ["delete", name] ->
        request(:delete, base_url, stream_path(name), nil, token, json_output?)

      ["delete" | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body("delete", names),
          token,
          json_output?
        )

      ["enable", name] ->
        request(:post, base_url, stream_path(name) <> "/enable", %{}, token, json_output?)

      ["enable" | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body("enable", names),
          token,
          json_output?
        )

      ["disable", name] ->
        request(:post, base_url, stream_path(name) <> "/disable", %{}, token, json_output?)

      ["disable" | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body("disable", names),
          token,
          json_output?
        )

      ["bulk", action | names] ->
        request(
          :post,
          base_url,
          "/api/streams/bulk",
          bulk_body(action, names),
          token,
          json_output?
        )

      ["bulk-status", job_id] ->
        request(
          :get,
          base_url,
          "/api/streams/bulk/" <> URI.encode(job_id, &URI.char_unreserved?/1),
          nil,
          token,
          json_output?
        )

      _other ->
        Mix.raise(@usage)
    end
  end

  defp bulk_body(action, names) do
    action = String.trim(action)
    names = Enum.map(names, &String.trim/1)

    unless action in ["start", "stop", "enable", "disable", "delete"] do
      Mix.raise("bulk ACTION must be one of: start, stop, enable, disable, delete")
    end

    if Enum.all?(names, &(&1 == "")) do
      Mix.raise("bulk operations require at least one stream name")
    end

    %{"action" => action, "names" => names}
  end

  defp add_body(opts) do
    body =
      opts
      |> body_from_input()
      |> put_if_present("name", Keyword.get(opts, :name))
      |> put_if_present("source", Keyword.get(opts, :source))
      |> put_enabled(opts)
      |> put_retention_if_present(Keyword.get(opts, :retention_days))
      |> put_boolean_choice(
        "disableAudio",
        Keyword.get(opts, :disable_audio),
        Keyword.get(opts, :enable_audio)
      )
      |> put_list_choice(
        "audioArgs",
        Keyword.get_values(opts, :audio_arg),
        Keyword.get(opts, :clear_audio_args)
      )
      |> put_list_choice(
        "ffmpegInputArgs",
        Keyword.get_values(opts, :ffmpeg_input_arg),
        Keyword.get(opts, :clear_ffmpeg_input_args)
      )
      |> put_list_choice(
        "ffmpegArgs",
        Keyword.get_values(opts, :ffmpeg_arg),
        Keyword.get(opts, :clear_ffmpeg_args)
      )
      |> put_if_present("rtmpPushUrl", Keyword.get(opts, :rtmp_push_url))
      |> put_nil_if("rtmpPushUrl", Keyword.get(opts, :clear_rtmp_push_url))

    if Map.get(body, "name") in [nil, ""] or Map.get(body, "source") in [nil, ""] do
      Mix.raise("add requires --name and --source, or a --file/--data body with name and source")
    end

    body
  end

  defp patch_body(opts) do
    opts
    |> body_from_input()
    |> put_if_present("source", Keyword.get(opts, :source))
    |> put_enabled(opts)
    |> put_retention_if_present(Keyword.get(opts, :retention_days))
    |> put_nil_if("retentionDays", Keyword.get(opts, :clear_retention_days))
    |> put_boolean_choice(
      "disableAudio",
      Keyword.get(opts, :disable_audio),
      Keyword.get(opts, :enable_audio)
    )
    |> put_list_choice(
      "audioArgs",
      Keyword.get_values(opts, :audio_arg),
      Keyword.get(opts, :clear_audio_args)
    )
    |> put_list_choice(
      "ffmpegInputArgs",
      Keyword.get_values(opts, :ffmpeg_input_arg),
      Keyword.get(opts, :clear_ffmpeg_input_args)
    )
    |> put_list_choice(
      "ffmpegArgs",
      Keyword.get_values(opts, :ffmpeg_arg),
      Keyword.get(opts, :clear_ffmpeg_args)
    )
    |> put_if_present("rtmpPushUrl", Keyword.get(opts, :rtmp_push_url))
    |> put_nil_if("rtmpPushUrl", Keyword.get(opts, :clear_rtmp_push_url))
  end

  defp body_from_input(opts) do
    cond do
      Keyword.has_key?(opts, :file) and Keyword.has_key?(opts, :data) ->
        Mix.raise("Use either --file or --data, not both")

      file = Keyword.get(opts, :file) ->
        file
        |> File.read!()
        |> decode_json_object!("--file")

      data = Keyword.get(opts, :data) ->
        decode_json_object!(data, "--data")

      true ->
        %{}
    end
  end

  defp decode_json_object!(json, source) do
    case Jason.decode(json) do
      {:ok, %{} = body} -> body
      {:ok, _other} -> Mix.raise("#{source} must contain a JSON object")
      {:error, reason} -> Mix.raise("Invalid JSON in #{source}: #{Exception.message(reason)}")
    end
  end

  defp put_if_present(body, _key, nil), do: body
  defp put_if_present(body, key, value), do: Map.put(body, key, value)

  defp put_nil_if(body, key, true), do: Map.put(body, key, nil)
  defp put_nil_if(body, _key, _value), do: body

  defp put_enabled(body, opts) do
    enabled? = Keyword.get(opts, :enabled, false)
    disabled? = Keyword.get(opts, :disabled, false)

    cond do
      enabled? and disabled? -> Mix.raise("Use either --enabled or --disabled, not both")
      enabled? -> Map.put(body, "enabled", true)
      disabled? -> Map.put(body, "enabled", false)
      true -> body
    end
  end

  defp put_retention_if_present(body, nil), do: body

  defp put_retention_if_present(body, value) do
    retention_days =
      case RetentionDuration.parse(value) do
        {:ok, parsed} when is_number(parsed) and parsed >= 0 ->
          parsed

        _other ->
          Mix.raise(
            "retentionDays must be a non-negative duration, for example 1, 3d, 6h, or 180m"
          )
      end

    Map.put(body, "retentionDays", retention_days)
  end

  defp put_boolean_choice(_body, key, true, true), do: Mix.raise("Conflicting #{key} flags")
  defp put_boolean_choice(body, key, true, _enable), do: Map.put(body, key, true)
  defp put_boolean_choice(body, key, _disable, true), do: Map.put(body, key, false)
  defp put_boolean_choice(body, _key, _disable, _enable), do: body

  defp put_list_choice(_body, key, values, true) when values != [] do
    Mix.raise(
      "Use either --clear-#{option_name(key)} or repeated --#{option_name(key)}, not both"
    )
  end

  defp put_list_choice(body, key, _values, true), do: Map.put(body, key, [])

  defp put_list_choice(body, key, values, _clear) when values != [],
    do: Map.put(body, key, values)

  defp put_list_choice(body, _key, _values, _clear), do: body

  defp option_name("audioArgs"), do: "audio-arg"
  defp option_name("ffmpegInputArgs"), do: "ffmpeg-input-arg"
  defp option_name("ffmpegArgs"), do: "ffmpeg-arg"

  defp request(method, base_url, path, body, token, json_output?) do
    url = String.to_charlist(String.trim_trailing(base_url, "/") <> path)

    headers =
      [{~c"accept", ~c"application/json"}]
      |> maybe_add_token_header(token)

    request =
      case body do
        nil -> {url, headers}
        _body -> {url, headers, ~c"application/json", Jason.encode!(body)}
      end

    case :httpc.request(method, request, [timeout: 15_000], body_format: :binary) do
      {:ok, {{_http_version, status, _reason}, _headers, response_body}}
      when status in 200..299 ->
        print_response(response_body, json_output?)

      {:ok, {{_http_version, status, reason}, _headers, response_body}} ->
        Mix.raise("API request failed (#{status} #{reason}): #{format_body(response_body)}")

      {:error, reason} ->
        Mix.raise("API request failed: #{inspect(reason)}")
    end
  end

  defp maybe_add_token_header(headers, nil), do: headers
  defp maybe_add_token_header(headers, ""), do: headers

  defp maybe_add_token_header(headers, token) do
    [{~c"authorization", String.to_charlist("Bearer #{token}")} | headers]
  end

  defp print_response(response_body, _json_output?) do
    response_body
    |> decode_response()
    |> Jason.encode!(pretty: true)
    |> Mix.shell().info()
  end

  defp format_body(response_body) do
    case decode_response(response_body) do
      %{} = decoded -> Jason.encode!(decoded)
      decoded -> inspect(decoded)
    end
  end

  defp decode_response(response_body) do
    case Jason.decode(response_body) do
      {:ok, decoded} -> decoded
      {:error, _reason} -> response_body
    end
  end

  defp stream_path(name), do: "/api/streams/" <> URI.encode(name, &URI.char_unreserved?/1)

  defp base_url(opts) do
    Keyword.get(opts, :base_url) ||
      System.get_env("SIMPLE_MEDIA_SERVER_API_URL") ||
      "http://127.0.0.1:#{System.get_env("PORT") || "3000"}"
  end

  defp ensure_http_client_started do
    with {:ok, _apps} <- Application.ensure_all_started(:inets),
         {:ok, _apps} <- Application.ensure_all_started(:ssl) do
      :ok
    else
      {:error, reason} ->
        Mix.raise("failed to start HTTP client dependencies: #{inspect(reason)}")
    end
  end
end
