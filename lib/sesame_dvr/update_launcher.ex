defmodule SesameDvr.UpdateLauncher do
  @moduledoc false

  alias SesameDvr.Storage.RawFileIO
  alias SesameDvr.HotPatch
  alias SesameDvr.UpdateChecker

  @default_unit "sesame-dvr-update.service"
  @default_rollback_unit "sesame-dvr-rollback.service"
  @default_state_dir "/var/lib/sesame-dvr"
  @log_tail_bytes 16_384
  @log_tail_lines 80
  @cache_table __MODULE__.Cache
  @status_cache_key {__MODULE__, :status}

  def status(opts \\ []) do
    case status_cache_ttl_ms(opts) do
      ttl_ms when ttl_ms > 0 -> cached_status(opts, ttl_ms)
      _other -> build_status(opts)
    end
  end

  def clear_status_cache do
    case :ets.whereis(@cache_table) do
      :undefined -> :ok
      table -> :ets.delete_all_objects(table)
    end
  end

  defp build_status(opts) do
    opts
    |> UpdateChecker.status()
    |> Map.put(:launcher, launcher_status(opts))
    |> Map.put(:rollback, rollback_status(opts))
    |> Map.put(:hotPatchRuntime, HotPatch.status())
  end

  def start(opts \\ []) do
    clear_status_cache()
    current = build_status(opts)
    launcher = current.launcher || %{}

    cond do
      launcher[:running] == true ->
        {:error, :already_running, current}

      launcher[:configured] != true ->
        {:error, :not_configured, current}

      true ->
        start_result =
          with :ok <- maybe_write_start_request(opts) do
            start_unit(unit_name(opts), opts)
          end

        case start_result do
          {:ok, result} ->
            clear_status_cache()

            {:ok,
             current
             |> put_in([:launcher, :start], result)
             |> put_in([:launcher, :running], true)}

          {:error, reason} ->
            maybe_clear_start_request(opts)
            {:error, reason, put_in(current, [:launcher, :startError], start_error(reason))}
        end
    end
  end

  def rollback(opts \\ []) do
    clear_status_cache()
    current = build_status(opts)
    launcher = current.launcher || %{}
    rollback = current.rollback || %{}

    cond do
      launcher[:running] == true ->
        {:error, :already_running, current}

      rollback[:configured] != true ->
        {:error, :not_configured, current}

      rollback[:available] != true ->
        {:error, :not_available, current}

      true ->
        case start_unit(rollback_unit_name(opts), opts) do
          {:ok, result} ->
            clear_status_cache()

            {:ok,
             current
             |> put_in([:launcher, :start], result)
             |> put_in([:launcher, :running], true)
             |> put_in([:launcher, :status], "rollback")}

          {:error, reason} ->
            {:error, reason, put_in(current, [:launcher, :startError], start_error(reason))}
        end
    end
  end

  defp launcher_status(opts) do
    unit = unit_name(opts)
    systemd = systemd_status(unit, opts, :update)
    status_doc = read_status_doc(status_path(opts))
    log_tail = read_log_tail(log_path(opts))
    configured = configured?(systemd, opts)
    running = running?(systemd, status_doc)

    %{
      configured: configured,
      unit: unit,
      running: running,
      status: launcher_status_name(systemd, status_doc, configured, running),
      systemd: systemd,
      state: status_doc,
      logPath: log_path(opts),
      logTail: log_tail
    }
  end

  defp cached_status(opts, ttl_ms) do
    now_ms = System.monotonic_time(:millisecond)
    cache_key = {@status_cache_key, status_cache_key(opts)}

    case cache_get(cache_key) do
      %{cached_at_ms: cached_at_ms, status: status} when now_ms - cached_at_ms <= ttl_ms ->
        status

      _other ->
        status = build_status(opts)
        cache_put(cache_key, %{cached_at_ms: now_ms, status: status})
        status
    end
  end

  defp status_cache_ttl_ms(opts) do
    opts
    |> Keyword.get(:cache_ttl_ms, 0)
    |> case do
      value when is_integer(value) -> max(value, 0)
      value when is_binary(value) -> max(parse_int(value) || 0, 0)
      _other -> 0
    end
  end

  defp status_cache_key(opts) do
    {
      unit_name(opts),
      rollback_unit_name(opts),
      status_path(opts),
      rollback_state_path(opts),
      log_path(opts),
      Keyword.get(opts, :configured),
      Keyword.get(opts, :systemd),
      Keyword.get(opts, :rollback_systemd),
      Application.get_env(:sesame_dvr, :artifact_index_url),
      Application.get_env(:sesame_dvr, :artifact_index_json),
      Application.get_env(:sesame_dvr, :artifact_index),
      Application.get_env(:sesame_dvr, :artifact_host_os),
      Application.get_env(:sesame_dvr, :artifact_host_version),
      Application.get_env(:sesame_dvr, :artifact_host_arch),
      env_value("SESAME_DVR_ARTIFACT_INDEX_URL"),
      env_value("SESAME_DVR_VERSION_INFO_PATH")
    }
  end

  defp cache_get(key) do
    case :ets.whereis(@cache_table) do
      :undefined ->
        nil

      table ->
        case :ets.lookup(table, key) do
          [{^key, value}] -> value
          [] -> nil
        end
    end
  end

  defp cache_put(key, value) do
    case ensure_cache_table() do
      :undefined -> :ok
      table -> :ets.insert(table, {key, value})
    end

    value
  end

  defp ensure_cache_table do
    case :ets.whereis(@cache_table) do
      :undefined ->
        try do
          :ets.new(@cache_table, [
            :named_table,
            :public,
            read_concurrency: true,
            write_concurrency: true
          ])
        rescue
          ArgumentError -> :ets.whereis(@cache_table)
        end

      table ->
        table
    end
  end

  defp rollback_status(opts) do
    unit = rollback_unit_name(opts)
    systemd = systemd_status(unit, opts, :rollback)
    configured = configured?(systemd, Keyword.put(opts, :configured, false))
    state = read_status_doc(rollback_state_path(opts))

    %{
      configured: configured,
      unit: unit,
      available: rollback_available?(state),
      state: state
    }
  end

  defp configured?(%{loadState: "loaded"}, _opts), do: true
  defp configured?(_systemd, opts), do: Keyword.get(opts, :configured, false)

  defp running?(%{activeState: state}, _status_doc) when state in ["activating", "active"],
    do: true

  defp running?(_systemd, %{"status" => "running"}), do: true
  defp running?(_systemd, _status_doc), do: false

  defp launcher_status_name(_systemd, %{"status" => status}, true, true)
       when is_binary(status) and status != "",
       do: status

  defp launcher_status_name(_systemd, _status_doc, _configured, true), do: "running"

  defp launcher_status_name(_systemd, %{"status" => status}, true, false) when is_binary(status),
    do: status

  defp launcher_status_name(%{result: "success"}, _status_doc, true, false), do: "success"

  defp launcher_status_name(%{result: result}, _status_doc, true, false)
       when result not in [nil, "", "success"], do: "failed"

  defp launcher_status_name(_systemd, _status_doc, false, false), do: "not_configured"
  defp launcher_status_name(_systemd, _status_doc, true, false), do: "idle"

  defp unit_name(opts) do
    Keyword.get(opts, :unit) ||
      env_value("SESAME_DVR_UPDATE_UNIT") ||
      Application.get_env(:sesame_dvr, :update_unit) ||
      @default_unit
  end

  defp rollback_unit_name(opts) do
    Keyword.get(opts, :rollback_unit) ||
      env_value("SESAME_DVR_ROLLBACK_UNIT") ||
      Application.get_env(:sesame_dvr, :rollback_unit) ||
      @default_rollback_unit
  end

  defp status_path(opts) do
    Keyword.get(opts, :status_path) ||
      env_value("SESAME_DVR_UPDATE_STATUS_PATH") ||
      Application.get_env(:sesame_dvr, :update_status_path) ||
      Path.join([state_dir(opts), "update", "status.json"])
  end

  defp rollback_state_path(opts) do
    Keyword.get(opts, :rollback_state_path) ||
      env_value("SESAME_DVR_ROLLBACK_STATE_PATH") ||
      Application.get_env(:sesame_dvr, :rollback_state_path) ||
      Path.join([state_dir(opts), "update", "rollback.json"])
  end

  defp log_path(opts) do
    Keyword.get(opts, :log_path) ||
      env_value("SESAME_DVR_UPDATE_LOG_PATH") ||
      Application.get_env(:sesame_dvr, :update_log_path) ||
      Path.join([state_dir(opts), "update", "update.log"])
  end

  defp request_path(opts) do
    Keyword.get(opts, :request_path) ||
      env_value("SESAME_DVR_UPDATE_REQUEST_PATH") ||
      Application.get_env(:sesame_dvr, :update_request_path) ||
      Path.join([state_dir(opts), "update", "request.json"])
  end

  defp state_dir(opts) do
    Keyword.get(opts, :state_dir) ||
      env_value("SESAME_DVR_STATE_DIR") ||
      Application.get_env(:sesame_dvr, :state_dir) ||
      @default_state_dir
  end

  defp read_status_doc(path) do
    with {:ok, raw} <- RawFileIO.read(path),
         {:ok, %{} = decoded} <- Jason.decode(raw) do
      decoded
    else
      _other -> nil
    end
  end

  defp read_log_tail(path) do
    with {:ok, data} <- RawFileIO.read_tail(path, @log_tail_bytes) do
      data
      |> log_tail_data_to_string()
      |> String.split("\n")
      |> Enum.take(-@log_tail_lines)
      |> Enum.join("\n")
    else
      _other -> ""
    end
  end

  defp log_tail_data_to_string(:eof), do: ""
  defp log_tail_data_to_string(data) when is_binary(data), do: data

  defp rollback_available?(%{"available" => false}), do: false

  defp rollback_available?(%{"previous" => %{"releasePath" => path}})
       when is_binary(path) and path != "" do
    RawFileIO.dir?(path)
  end

  defp rollback_available?(_state), do: false

  defp maybe_write_start_request(opts) do
    if Keyword.get(opts, :skip_pre_stop_drain, false) == true do
      path = request_path(opts)

      payload =
        Jason.encode!(%{
          skipPreStopDrain: true,
          requestedAt: DateTime.utc_now() |> DateTime.to_iso8601()
        })

      with :ok <- RawFileIO.mkdir_p(Path.dirname(path)),
           :ok <- RawFileIO.write(path, payload) do
        :ok
      else
        {:error, reason} -> {:error, {:write_request_failed, path, reason}}
      end
    else
      :ok
    end
  end

  defp maybe_clear_start_request(opts) do
    if Keyword.get(opts, :skip_pre_stop_drain, false) == true do
      case RawFileIO.rm(request_path(opts)) do
        :ok -> :ok
        {:error, :enoent} -> :ok
        _other -> :ok
      end
    else
      :ok
    end
  end

  defp systemd_status(unit, opts, kind) do
    cond do
      Keyword.has_key?(opts, systemd_opt_key(kind)) ->
        normalize_systemd_status(Keyword.get(opts, systemd_opt_key(kind)))

      systemd = Application.get_env(:sesame_dvr, systemd_env_key(kind)) ->
        normalize_systemd_status(systemd)

      client =
          Keyword.get(opts, systemctl_show_opt_key(kind)) ||
            Application.get_env(:sesame_dvr, systemctl_show_env_key(kind)) ->
        client.(unit) |> normalize_systemd_result()

      systemctl = systemctl_path(opts) ->
        case System.cmd(
               systemctl,
               [
                 "show",
                 unit,
                 "--property=LoadState,ActiveState,SubState,Result,ExecMainStatus,ExecMainCode,ExecMainStartTimestamp,ExecMainExitTimestamp"
               ],
               stderr_to_stdout: true
             ) do
          {output, 0} ->
            parse_systemctl_show(output)

          {output, status} ->
            %{loadState: "not-found", error: String.trim(output), exitStatus: status}
        end

      true ->
        %{loadState: "unavailable", error: "systemctl not found"}
    end
  end

  defp systemd_opt_key(:rollback), do: :rollback_systemd
  defp systemd_opt_key(_kind), do: :systemd

  defp systemd_env_key(:rollback), do: :rollback_systemd_status
  defp systemd_env_key(_kind), do: :update_systemd_status

  defp systemctl_show_opt_key(:rollback), do: :rollback_systemctl_show
  defp systemctl_show_opt_key(_kind), do: :systemctl_show

  defp systemctl_show_env_key(:rollback), do: :rollback_systemctl_show
  defp systemctl_show_env_key(_kind), do: :update_systemctl_show

  defp normalize_systemd_result({:ok, value}), do: normalize_systemd_status(value)

  defp normalize_systemd_result({:error, reason}),
    do: %{loadState: "error", error: inspect(reason)}

  defp normalize_systemd_result(value), do: normalize_systemd_status(value)

  defp normalize_systemd_status(%{} = status), do: status
  defp normalize_systemd_status(_other), do: %{loadState: "unknown"}

  defp parse_systemctl_show(output) do
    output
    |> String.split("\n")
    |> Enum.reduce(%{}, fn line, acc ->
      case String.split(line, "=", parts: 2) do
        ["LoadState", value] ->
          Map.put(acc, :loadState, value)

        ["ActiveState", value] ->
          Map.put(acc, :activeState, value)

        ["SubState", value] ->
          Map.put(acc, :subState, value)

        ["Result", value] ->
          Map.put(acc, :result, value)

        ["ExecMainStatus", value] ->
          Map.put(acc, :execMainStatus, parse_int(value))

        ["ExecMainCode", value] ->
          Map.put(acc, :execMainCode, value)

        ["ExecMainStartTimestamp", value] ->
          Map.put(acc, :execMainStartTimestamp, blank_to_nil(value))

        ["ExecMainExitTimestamp", value] ->
          Map.put(acc, :execMainExitTimestamp, blank_to_nil(value))

        _other ->
          acc
      end
    end)
  end

  defp start_unit(unit, opts) do
    cond do
      client =
          Keyword.get(opts, :start_command) ||
            Application.get_env(:sesame_dvr, :update_start_command) ->
        client.(unit) |> normalize_start_result()

      sudo = sudo_path(opts) ->
        systemctl = systemctl_path(opts) || "/bin/systemctl"

        case system_cmd(opts, sudo, ["-n", systemctl, "--no-block", "start", unit],
               stderr_to_stdout: true
             ) do
          {output, 0} -> {:ok, %{exitStatus: 0, output: String.trim(output), noBlock: true}}
          {output, status} -> {:error, {:start_failed, status, String.trim(output)}}
        end

      true ->
        {:error, :sudo_not_found}
    end
  end

  defp normalize_start_result(:ok), do: {:ok, %{exitStatus: 0, output: ""}}
  defp normalize_start_result({:ok, value}) when is_map(value), do: {:ok, value}

  defp normalize_start_result({:ok, output}) when is_binary(output),
    do: {:ok, %{exitStatus: 0, output: output}}

  defp normalize_start_result({:error, reason}), do: {:error, reason}
  defp normalize_start_result(other), do: {:error, {:invalid_start_result, other}}

  defp start_error({:start_failed, status, output}) do
    %{code: "start_failed", exitStatus: status, output: output}
  end

  defp start_error(reason) when is_atom(reason), do: %{code: Atom.to_string(reason)}
  defp start_error(reason), do: %{code: "start_failed", reason: inspect(reason)}

  defp system_cmd(opts, command, args, cmd_opts) do
    runner =
      Keyword.get(opts, :system_cmd) ||
        Application.get_env(:sesame_dvr, :update_system_cmd) ||
        (&System.cmd/3)

    runner.(command, args, cmd_opts)
  end

  defp systemctl_path(opts) do
    Keyword.get(opts, :systemctl_path) ||
      Application.get_env(:sesame_dvr, :update_systemctl_path) ||
      System.find_executable("systemctl")
  end

  defp sudo_path(opts) do
    Keyword.get(opts, :sudo_path) ||
      Application.get_env(:sesame_dvr, :update_sudo_path) ||
      System.find_executable("sudo")
  end

  defp parse_int(value) when is_binary(value) do
    case Integer.parse(value) do
      {int, ""} -> int
      _other -> nil
    end
  end

  defp parse_int(_value), do: nil

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(value), do: value

  defp env_value(name) do
    case System.get_env(name) do
      nil -> nil
      "" -> nil
      value -> value
    end
  end
end
