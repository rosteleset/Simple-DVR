defmodule SesameDvr.LicenseTelemetry do
  @moduledoc false

  alias SesameDvr.Streams
  alias SesameDvr.SystemMetrics
  alias SesameDvr.Version

  @schema "sesame-dvr-runtime-telemetry-v1"
  @system_cache_ttl_ms 5_000

  def snapshot(opts \\ []) do
    system_result =
      Keyword.get_lazy(opts, :system_metrics, fn ->
        safe_system_metrics(opts)
      end)

    streams_result =
      Keyword.get_lazy(opts, :streams, fn ->
        safe_streams()
      end)

    %{
      "schema" => @schema,
      "collectedAt" => now_iso(opts),
      "version" => version_summary(Keyword.get(opts, :version_info) || Version.info())
    }
    |> put_system_telemetry(system_result)
    |> put_streams_telemetry(streams_result)
    |> compact_map()
  end

  defp safe_system_metrics(opts) do
    {:ok,
     SystemMetrics.snapshot(
       cache_ttl_ms: Keyword.get(opts, :system_cache_ttl_ms, @system_cache_ttl_ms),
       include_process_samples: false,
       include_beam_state_size: false
     )}
  rescue
    _error -> {:error, "system_metrics_unavailable"}
  catch
    _kind, _reason -> {:error, "system_metrics_unavailable"}
  end

  defp safe_streams do
    {:ok, Streams.list()}
  rescue
    _error -> {:error, "streams_unavailable"}
  catch
    _kind, _reason -> {:error, "streams_unavailable"}
  end

  defp put_system_telemetry(payload, {:ok, %{} = snapshot}) do
    payload
    |> Map.put("host", host_summary(value(snapshot, :host)))
    |> Map.put("system", system_summary(snapshot))
    |> Map.put("storage", storage_summary(snapshot))
  end

  defp put_system_telemetry(payload, {:error, error}) when is_binary(error) do
    payload
    |> Map.put("host", %{"error" => error})
    |> Map.put("system", %{"error" => error})
    |> Map.put("storage", %{"error" => error})
  end

  defp put_system_telemetry(payload, _other), do: payload

  defp put_streams_telemetry(payload, {:ok, streams}) when is_list(streams) do
    Map.put(payload, "streams", streams_summary(streams))
  end

  defp put_streams_telemetry(payload, {:error, error}) when is_binary(error) do
    Map.put(payload, "streams", %{"error" => error})
  end

  defp put_streams_telemetry(payload, _other), do: payload

  defp version_summary(%{} = version) do
    %{
      "appVersion" => value(version, :appVersion),
      "commit" => value(version, :commit),
      "commitSha" => value(version, :commitSha),
      "buildId" => value(version, :buildId),
      "channel" => value(version, :channel),
      "protected" => value(version, :protected),
      "target" => value(version, :target),
      "runtime" => value(version, :runtime)
    }
  end

  defp version_summary(_other), do: %{}

  defp host_summary(%{} = host) do
    %{
      "hostname" => value(host, :hostname),
      "os" => value(host, :os),
      "uptimeSeconds" => value(host, :uptimeSeconds),
      "beamUptimeSeconds" => value(host, :beamUptimeSeconds),
      "elixirVersion" => value(host, :elixirVersion),
      "otpRelease" => value(host, :otpRelease)
    }
  end

  defp host_summary(_other), do: %{}

  defp system_summary(%{} = snapshot) do
    cpu = value(snapshot, :cpu) || %{}
    memory = value(snapshot, :memory) || %{}

    %{
      "cpu" => %{
        "logicalCores" => value(cpu, :logicalCores),
        "schedulersOnline" => value(cpu, :schedulersOnline),
        "usagePercent" => cpu |> value(:aggregate) |> value(:usagePercent),
        "loadAverage" => value(cpu, :loadAverage)
      },
      "memory" => %{
        "totalBytes" => value(memory, :totalBytes),
        "usedBytes" => value(memory, :usedBytes),
        "availableBytes" => value(memory, :availableBytes),
        "serviceTotalRssBytes" => value(memory, :serviceTotalRssBytes),
        "beamTotalBytes" => value(memory, :beamTotalBytes)
      }
    }
  end

  defp storage_summary(%{} = snapshot) do
    disks =
      snapshot
      |> value(:disks)
      |> case do
        disks when is_list(disks) -> Enum.map(disks, &disk_summary/1)
        _other -> []
      end

    %{"disks" => disks}
  end

  defp disk_summary(%{} = disk) do
    %{
      "path" => value(disk, :path),
      "mount" => value(disk, :mount),
      "filesystem" => value(disk, :filesystem),
      "totalBytes" => value(disk, :totalBytes),
      "usedBytes" => value(disk, :usedBytes),
      "availableBytes" => value(disk, :availableBytes),
      "usedPercent" => value(disk, :usedPercent)
    }
  end

  defp disk_summary(_other), do: %{}

  defp streams_summary(streams) do
    archive_reasons =
      streams
      |> Enum.map(fn stream -> stream |> value(:archiveStatus) |> value(:reason) end)
      |> Enum.reject(&blank?/1)
      |> Enum.frequencies()

    ingest_producers =
      streams
      |> Enum.map(fn stream ->
        value(stream, :effectiveIngestProducer) || value(stream, :ingestProducer)
      end)
      |> Enum.reject(&blank?/1)
      |> Enum.frequencies()

    %{
      "total" => length(streams),
      "enabled" => count(streams, :enabled, true),
      "runtimeDesired" => count(streams, :runtimeDesired, true),
      "running" => count(streams, :running, true),
      "restarting" => count(streams, :restarting, true),
      "archiveWriting" => count_archive_writing(streams),
      "archiveProblems" => count_archive_problems(streams),
      "ffmpegNif" => count_value(streams, :effectiveIngestProducer, "ffmpeg_nif"),
      "ffmpegCli" => count_value(streams, :effectiveIngestProducer, "ffmpeg"),
      "onvifOn" => count_value(streams, :onvifStatus, "on"),
      "onvifErr" => count_value(streams, :onvifStatus, "err"),
      "ingestProducers" => ingest_producers,
      "archiveProblemReasons" => archive_reasons
    }
  end

  defp count(streams, key, expected) do
    Enum.count(streams, &(value(&1, key) == expected))
  end

  defp count_value(streams, key, expected), do: count(streams, key, expected)

  defp count_archive_writing(streams) do
    Enum.count(streams, fn stream ->
      stream
      |> value(:archiveStatus)
      |> value(:writing) == true
    end)
  end

  defp count_archive_problems(streams) do
    Enum.count(streams, fn stream ->
      stream
      |> value(:archiveStatus)
      |> value(:reason)
      |> blank?()
      |> Kernel.not()
    end)
  end

  defp now_iso(opts) do
    opts
    |> Keyword.get(:now, DateTime.utc_now())
    |> DateTime.to_iso8601()
  end

  defp value(%{} = map, key) when is_atom(key) do
    string_key = Atom.to_string(key)

    cond do
      Map.has_key?(map, key) -> Map.get(map, key)
      Map.has_key?(map, string_key) -> Map.get(map, string_key)
      true -> nil
    end
  end

  defp value(%{} = map, key) when is_binary(key), do: Map.get(map, key)
  defp value(_other, _key), do: nil

  defp blank?(nil), do: true
  defp blank?(""), do: true
  defp blank?(_other), do: false

  defp compact_map(%{} = map) do
    Enum.reduce(map, %{}, fn {key, value}, acc ->
      case compact_value(value) do
        nil -> acc
        %{} = compacted when map_size(compacted) == 0 -> acc
        [] -> acc
        compacted -> Map.put(acc, key, compacted)
      end
    end)
  end

  defp compact_value(%{} = map), do: compact_map(map)

  defp compact_value(list) when is_list(list) do
    list
    |> Enum.map(&compact_value/1)
    |> Enum.reject(fn
      nil -> true
      %{} = map -> map_size(map) == 0
      [] -> true
      _other -> false
    end)
  end

  defp compact_value(value), do: value
end
