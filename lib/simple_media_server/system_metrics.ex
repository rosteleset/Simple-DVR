defmodule SimpleMediaServer.SystemMetrics do
  @moduledoc false

  alias SimpleMediaServer.Config.Store

  @proc_root "/proc"
  @hardware_cache_key {__MODULE__, :hardware_snapshot}

  def snapshot do
    processes = process_samples()

    %{
      collectedAt: DateTime.utc_now() |> DateTime.to_iso8601(),
      host: host_snapshot(),
      hardware: hardware_snapshot(),
      cpu: cpu_snapshot(),
      memory: memory_snapshot(),
      processes: process_snapshot(processes),
      network: network_snapshot(),
      disks: disk_snapshot()
    }
  end

  defp host_snapshot do
    %{
      hostname: hostname(),
      os: os_label(),
      uptimeSeconds: proc_uptime_seconds(),
      beamUptimeSeconds: beam_uptime_seconds(),
      elixirVersion: System.version(),
      otpRelease: :erlang.system_info(:otp_release) |> to_string()
    }
  end

  defp hardware_snapshot do
    case :persistent_term.get(@hardware_cache_key, nil) do
      nil ->
        snapshot = collect_hardware_snapshot()
        :persistent_term.put(@hardware_cache_key, snapshot)
        snapshot

      snapshot ->
        snapshot
    end
  end

  defp collect_hardware_snapshot do
    %{
      system: system_hardware(),
      cpu: cpu_hardware(),
      memory: memory_hardware(),
      gpus: gpu_hardware(),
      blockDevices: block_devices()
    }
  end

  defp system_hardware do
    %{
      architecture: :erlang.system_info(:system_architecture) |> to_string(),
      kernel: kernel_release(),
      vendor: sys_dmi_value("sys_vendor"),
      product: sys_dmi_value("product_name"),
      board: sys_dmi_value("board_name")
    }
  end

  defp kernel_release do
    case System.cmd("uname", ["-r"], stderr_to_stdout: true) do
      {output, 0} -> String.trim(output)
      {_output, _status} -> nil
    end
  rescue
    _error -> nil
  end

  defp sys_dmi_value(name) do
    ["/sys/class/dmi/id", name]
    |> Path.join()
    |> File.read()
    |> case do
      {:ok, value} -> blank_to_nil(String.trim(value))
      {:error, _reason} -> nil
    end
  end

  defp cpu_hardware do
    cpuinfo = proc_cpuinfo()
    models = cpu_model_counts(cpuinfo)

    %{
      logicalCores: logical_cores(),
      models: models,
      model: models |> List.first() |> model_name(),
      physicalPackages: physical_package_count(cpuinfo)
    }
  end

  defp proc_cpuinfo do
    Path.join(@proc_root, "cpuinfo")
    |> File.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n\n", trim: true)
        |> Enum.map(&cpuinfo_section/1)
        |> Enum.reject(&(map_size(&1) == 0))

      {:error, _reason} ->
        []
    end
  end

  defp cpuinfo_section(section) do
    section
    |> String.split("\n", trim: true)
    |> Enum.flat_map(fn line ->
      case String.split(line, ":", parts: 2) do
        [key, value] -> [{String.trim(key), String.trim(value)}]
        _other -> []
      end
    end)
    |> Map.new()
  end

  defp cpu_model_counts(cpuinfo) do
    cpuinfo
    |> Enum.map(fn section ->
      Map.get(section, "model name") || Map.get(section, "Hardware") ||
        Map.get(section, "Processor")
    end)
    |> Enum.reject(&is_nil/1)
    |> Enum.frequencies()
    |> Enum.map(fn {model, count} -> %{model: model, count: count} end)
    |> Enum.sort_by(& &1.model)
  end

  defp model_name(%{model: model}), do: model
  defp model_name(_other), do: nil

  defp physical_package_count(cpuinfo) do
    packages =
      cpuinfo
      |> Enum.map(&Map.get(&1, "physical id"))
      |> Enum.reject(&is_nil/1)
      |> Enum.uniq()

    case packages do
      [] -> nil
      values -> length(values)
    end
  end

  defp memory_hardware do
    meminfo = proc_meminfo()

    %{
      totalBytes: bytes_from_kb(meminfo["MemTotal"]),
      swapTotalBytes: bytes_from_kb(meminfo["SwapTotal"])
    }
  end

  defp gpu_hardware do
    case System.cmd("lspci", [], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.filter(&gpu_pci_line?/1)
        |> Enum.map(&gpu_from_lspci_line/1)

      {_output, _status} ->
        []
    end
  rescue
    _error -> []
  end

  defp gpu_pci_line?(line) do
    String.match?(line, ~r/(VGA compatible controller|3D controller|Display controller)/i)
  end

  defp gpu_from_lspci_line(line) do
    case String.split(line, ": ", parts: 2) do
      [slot_and_class, model] ->
        [slot | _class] = String.split(slot_and_class, " ", parts: 2)
        %{slot: slot, model: model}

      _other ->
        %{slot: nil, model: line}
    end
  end

  defp block_devices do
    case System.cmd(
           "lsblk",
           ["-J", "-b", "-o", "NAME,TYPE,SIZE,MODEL,ROTA,TRAN,MOUNTPOINT,FSTYPE"],
           stderr_to_stdout: true
         ) do
      {output, 0} ->
        case Jason.decode(output) do
          {:ok, %{"blockdevices" => devices}} when is_list(devices) ->
            Enum.map(devices, &normalize_block_device/1)

          _other ->
            []
        end

      {_output, _status} ->
        []
    end
  rescue
    _error -> []
  end

  defp normalize_block_device(device) when is_map(device) do
    %{
      name: Map.get(device, "name"),
      type: Map.get(device, "type"),
      sizeBytes: parse_int(Map.get(device, "size")),
      model: blank_to_nil(Map.get(device, "model")),
      rotational: rotational_value(Map.get(device, "rota")),
      transport: blank_to_nil(Map.get(device, "tran")),
      mountpoint: blank_to_nil(Map.get(device, "mountpoint")),
      filesystem: blank_to_nil(Map.get(device, "fstype")),
      children:
        device
        |> Map.get("children", [])
        |> List.wrap()
        |> Enum.map(&normalize_block_device/1)
    }
  end

  defp normalize_block_device(_device), do: %{}

  defp rotational_value(true), do: true
  defp rotational_value(false), do: false
  defp rotational_value(1), do: true
  defp rotational_value(0), do: false
  defp rotational_value("1"), do: true
  defp rotational_value("0"), do: false
  defp rotational_value(_value), do: nil

  defp hostname do
    case :inet.gethostname() do
      {:ok, name} -> to_string(name)
      {:error, _reason} -> System.get_env("HOSTNAME") || "unknown"
    end
  end

  defp os_label do
    {family, name} = :os.type()
    "#{family}/#{name}"
  end

  defp proc_uptime_seconds do
    case File.read(Path.join(@proc_root, "uptime")) do
      {:ok, content} ->
        content
        |> String.split()
        |> List.first()
        |> parse_float()
        |> case do
          nil -> nil
          seconds -> trunc(seconds)
        end

      {:error, _reason} ->
        nil
    end
  end

  defp beam_uptime_seconds do
    {milliseconds, _since_last_call} = :erlang.statistics(:wall_clock)
    System.convert_time_unit(milliseconds, :millisecond, :second)
  end

  defp cpu_snapshot do
    samples = proc_cpu_samples()

    %{
      logicalCores: logical_cores(),
      schedulersOnline: :erlang.system_info(:schedulers_online),
      loadAverage: load_average(),
      aggregate: Enum.find(samples, &(&1.name == "cpu")),
      cores: Enum.reject(samples, &(&1.name == "cpu"))
    }
  end

  defp logical_cores do
    case :erlang.system_info(:logical_processors_available) do
      count when is_integer(count) and count > 0 -> count
      _other -> :erlang.system_info(:schedulers_online)
    end
  end

  defp proc_cpu_samples do
    Path.join(@proc_root, "stat")
    |> File.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.filter(&String.starts_with?(&1, "cpu"))
        |> Enum.map(&cpu_sample_from_line/1)
        |> Enum.reject(&is_nil/1)

      {:error, _reason} ->
        []
    end
  end

  defp cpu_sample_from_line(line) do
    case String.split(line, ~r/\s+/, trim: true) do
      [name | values] when name == "cpu" or binary_part(name, 0, 3) == "cpu" ->
        counters = Enum.map(values, &parse_int/1)
        idle = counter_at(counters, 3) + counter_at(counters, 4)
        total = Enum.sum(counters)

        %{
          name: name,
          total: total,
          idle: idle,
          busy: max(total - idle, 0),
          times: %{
            user: counter_at(counters, 0),
            nice: counter_at(counters, 1),
            system: counter_at(counters, 2),
            idle: counter_at(counters, 3),
            iowait: counter_at(counters, 4),
            irq: counter_at(counters, 5),
            softirq: counter_at(counters, 6),
            steal: counter_at(counters, 7)
          }
        }

      _other ->
        nil
    end
  rescue
    ArgumentError -> nil
  end

  defp counter_at(values, index), do: Enum.at(values, index, 0) || 0

  defp load_average do
    case File.read(Path.join(@proc_root, "loadavg")) do
      {:ok, content} ->
        [one, five, fifteen, process_counts | _rest] = String.split(content, ~r/\s+/, trim: true)
        {running, total} = parse_process_counts(process_counts)

        %{
          oneMinute: parse_float(one),
          fiveMinute: parse_float(five),
          fifteenMinute: parse_float(fifteen),
          runningProcesses: running,
          totalProcesses: total
        }

      {:error, _reason} ->
        nil
    end
  rescue
    MatchError -> nil
  end

  defp parse_process_counts(value) do
    case String.split(value || "", "/", trim: true) do
      [running, total] -> {parse_int(running), parse_int(total)}
      _other -> {nil, nil}
    end
  end

  defp memory_snapshot do
    meminfo = proc_meminfo()
    total = bytes_from_kb(meminfo["MemTotal"])
    available = bytes_from_kb(meminfo["MemAvailable"])
    free = bytes_from_kb(meminfo["MemFree"])
    buffers = bytes_from_kb(meminfo["Buffers"])
    cached = bytes_from_kb(meminfo["Cached"])
    computed_available = available || sum_present([free, buffers, cached])
    used = subtract_present(total, computed_available)

    %{
      totalBytes: total,
      usedBytes: used,
      availableBytes: computed_available,
      freeBytes: free,
      buffersBytes: buffers,
      cachedBytes: cached,
      swapTotalBytes: bytes_from_kb(meminfo["SwapTotal"]),
      swapFreeBytes: bytes_from_kb(meminfo["SwapFree"]),
      beamTotalBytes: :erlang.memory(:total),
      beamProcessBytes: :erlang.memory(:processes)
    }
  end

  defp proc_meminfo do
    Path.join(@proc_root, "meminfo")
    |> File.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Map.new(fn line ->
          [key, value] = String.split(line, ":", parts: 2)
          {key, parse_int(value)}
        end)

      {:error, _reason} ->
        %{}
    end
  rescue
    MatchError -> %{}
  end

  defp process_samples do
    if File.dir?(@proc_root) do
      linux_process_samples()
    else
      fallback_process_samples()
    end
  end

  defp linux_process_samples do
    @proc_root
    |> File.ls()
    |> case do
      {:ok, entries} ->
        entries
        |> Enum.filter(&numeric?/1)
        |> Enum.flat_map(&linux_process_sample/1)

      {:error, _reason} ->
        fallback_process_samples()
    end
  end

  defp linux_process_sample(pid_text) do
    status = proc_status(pid_text)
    stat = proc_pid_stat(pid_text)

    if map_size(status) == 0 and is_nil(stat) do
      []
    else
      pid = parse_int(pid_text)
      status_state = status |> Map.get("State") |> state_code()
      stat_state = if stat, do: stat.state, else: nil

      [
        %{
          pid: pid,
          name: Map.get(status, "Name") || if(stat, do: stat.name, else: nil) || pid_text,
          state: status_state || stat_state,
          stateLabel: Map.get(status, "State"),
          rssBytes: status |> Map.get("VmRSS") |> bytes_from_kb(),
          threads: status |> Map.get("Threads") |> parse_int(),
          uid: status |> Map.get("Uid") |> first_integer(),
          cpuTimeJiffies: if(stat, do: stat.cpu_time_jiffies, else: nil)
        }
      ]
    end
  end

  defp proc_status(pid_text) do
    Path.join([@proc_root, pid_text, "status"])
    |> File.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.flat_map(fn line ->
          case String.split(line, ":", parts: 2) do
            [key, value] -> [{key, String.trim(value)}]
            _other -> []
          end
        end)
        |> Map.new()

      {:error, _reason} ->
        %{}
    end
  end

  defp proc_pid_stat(pid_text) do
    path = Path.join([@proc_root, pid_text, "stat"])

    with {:ok, content} <- File.read(path),
         [pid, name, state, rest] <-
           Regex.run(~r/^(\d+) \((.*)\) ([A-Z]) (.*)$/, content, capture: :all_but_first) do
      fields = String.split(rest, ~r/\s+/, trim: true)
      utime = fields |> Enum.at(10) |> parse_int()
      stime = fields |> Enum.at(11) |> parse_int()

      %{
        pid: parse_int(pid),
        name: name,
        state: state,
        cpu_time_jiffies: (utime || 0) + (stime || 0)
      }
    else
      _other -> nil
    end
  end

  defp fallback_process_samples do
    [
      %{
        pid: System.pid() |> parse_int(),
        name: "beam.smp",
        state: "R",
        stateLabel: "R (running)",
        rssBytes: :erlang.memory(:total),
        threads: nil,
        uid: nil,
        cpuTimeJiffies: nil
      }
    ]
  end

  defp process_snapshot(processes) do
    state_counts =
      processes
      |> Enum.map(&(&1.state || "?"))
      |> Enum.frequencies()

    %{
      summary: %{
        total: length(processes),
        threads: processes |> Enum.map(&(&1.threads || 0)) |> Enum.sum(),
        running: Map.get(state_counts, "R", 0),
        sleeping: Map.get(state_counts, "S", 0),
        diskSleep: Map.get(state_counts, "D", 0),
        stopped: Map.get(state_counts, "T", 0),
        zombie: Map.get(state_counts, "Z", 0),
        stateCounts: state_counts
      },
      topMemory: top_by(processes, :rssBytes, 10),
      topCpuTime: top_by(processes, :cpuTimeJiffies, 10),
      samples: processes
    }
  end

  defp top_by(processes, key, limit) do
    processes
    |> Enum.sort_by(&(Map.get(&1, key) || 0), :desc)
    |> Enum.take(limit)
  end

  defp network_snapshot do
    %{interfaces: proc_network_interfaces()}
  end

  defp proc_network_interfaces do
    Path.join([@proc_root, "net", "dev"])
    |> File.read()
    |> case do
      {:ok, content} ->
        content
        |> String.split("\n", trim: true)
        |> Enum.drop(2)
        |> Enum.map(&network_interface_from_line/1)
        |> Enum.reject(&is_nil/1)

      {:error, _reason} ->
        []
    end
  end

  defp network_interface_from_line(line) do
    case String.split(line, ":", parts: 2) do
      [name, values] ->
        counters = values |> String.split(~r/\s+/, trim: true) |> Enum.map(&parse_int/1)

        %{
          name: String.trim(name),
          rxBytes: counter_at(counters, 0),
          rxPackets: counter_at(counters, 1),
          rxErrors: counter_at(counters, 2),
          rxDropped: counter_at(counters, 3),
          txBytes: counter_at(counters, 8),
          txPackets: counter_at(counters, 9),
          txErrors: counter_at(counters, 10),
          txDropped: counter_at(counters, 11)
        }

      _other ->
        nil
    end
  end

  defp disk_snapshot do
    ["/", dvr_root()]
    |> Enum.reject(&is_nil/1)
    |> Enum.uniq()
    |> Enum.flat_map(&df_snapshot/1)
  end

  defp dvr_root do
    Store.get().dvr_root
  rescue
    _error -> nil
  catch
    :exit, _reason -> nil
  end

  defp df_snapshot(path) do
    case System.cmd("df", ["-Pk", path], stderr_to_stdout: true) do
      {output, 0} ->
        output
        |> String.split("\n", trim: true)
        |> Enum.drop(1)
        |> List.first()
        |> parse_df_line(path)

      {_output, _status} ->
        []
    end
  rescue
    _error -> []
  end

  defp parse_df_line(nil, _path), do: []

  defp parse_df_line(line, path) do
    case String.split(line, ~r/\s+/, trim: true) do
      [filesystem, blocks, used, available, capacity, mount | _rest] ->
        total_bytes = blocks |> parse_int() |> blocks_to_bytes()
        used_bytes = used |> parse_int() |> blocks_to_bytes()

        [
          %{
            path: path,
            mount: mount,
            filesystem: filesystem,
            totalBytes: total_bytes,
            usedBytes: used_bytes,
            availableBytes: available |> parse_int() |> blocks_to_bytes(),
            usedPercent: percent_value(capacity, total_bytes, used_bytes)
          }
        ]

      _other ->
        []
    end
  end

  defp percent_value(value, _total, _used) when is_binary(value) do
    value |> String.trim_trailing("%") |> parse_float()
  end

  defp percent_value(_value, total, used) when is_integer(total) and total > 0 do
    used / total * 100
  end

  defp percent_value(_value, _total, _used), do: nil

  defp blocks_to_bytes(nil), do: nil
  defp blocks_to_bytes(blocks), do: blocks * 1024

  defp bytes_from_kb(nil), do: nil
  defp bytes_from_kb(value) when is_integer(value), do: value * 1024
  defp bytes_from_kb(value) when is_binary(value), do: value |> parse_int() |> bytes_from_kb()

  defp sum_present(values) do
    if Enum.any?(values, &is_nil/1), do: nil, else: Enum.sum(values)
  end

  defp subtract_present(total, available) when is_integer(total) and is_integer(available) do
    max(total - available, 0)
  end

  defp subtract_present(_total, _available), do: nil

  defp numeric?(value), do: String.match?(value, ~r/^\d+$/)

  defp state_code(nil), do: nil
  defp state_code(<<state::binary-size(1), _rest::binary>>), do: state

  defp first_integer(nil), do: nil

  defp first_integer(value) do
    value
    |> String.split()
    |> List.first()
    |> parse_int()
  end

  defp parse_int(nil), do: nil

  defp parse_int(value) when is_integer(value), do: value

  defp parse_int(value) when is_binary(value) do
    value
    |> String.trim()
    |> String.split()
    |> List.first()
    |> case do
      nil ->
        nil

      token ->
        case Integer.parse(token) do
          {number, _rest} -> number
          :error -> nil
        end
    end
  end

  defp parse_float(nil), do: nil

  defp parse_float(value) when is_float(value), do: value

  defp parse_float(value) when is_binary(value) do
    case Float.parse(String.trim(value)) do
      {number, _rest} -> number
      :error -> nil
    end
  end

  defp blank_to_nil(nil), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(value), do: value
end
