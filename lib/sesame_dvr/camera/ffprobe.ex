defmodule SesameDvr.Camera.FFprobe do
  @moduledoc false

  require Logger

  alias SesameDvr.Camera.FFmpegLogStore
  alias SesameDvr.Camera.FFprobeStore
  alias SesameDvr.Config.Camera
  alias SesameDvr.Config.Store
  alias SesameDvr.EventLogStore

  @timeout_ms 60_000
  @min_interval_ms 60_000
  @max_output_bytes 200_000

  def start_async(%Camera{} = camera, opts \\ []) do
    case start_task(camera, opts) do
      {:ok, _pid} -> :ok
      {:skip, reason} -> {:skip, reason}
    end
  end

  def start_task(%Camera{} = camera, opts \\ []) do
    min_interval_ms = Keyword.get(opts, :min_interval_ms, @min_interval_ms)
    max_concurrency = ffprobe_max_concurrency(opts)

    case FFprobeStore.reserve(
           camera.name,
           camera.source,
           min_interval_ms,
           max_concurrency
         ) do
      :ok ->
        case Task.Supervisor.start_child(SesameDvr.FFprobeTaskSupervisor, fn ->
               run(camera, opts)
             end) do
          {:ok, pid} ->
            {:ok, pid}

          {:error, reason} ->
            :ok = FFprobeStore.cancel(camera.name, camera.source)
            message = "failed to start ffprobe task: #{inspect(reason)}"
            Logger.warning("#{camera.name} #{message}")
            FFmpegLogStore.append(camera.name, :warning, message, %{source: "ffprobe"})

            EventLogStore.append(:warning, "#{camera.name}: #{message}", %{
              source: "ffprobe",
              event: "ffprobe_start_failed",
              camera: camera.name,
              reason: inspect(reason)
            })

            {:skip, :start_failed}
        end

      {:skip, reason} ->
        {:skip, reason}
    end
  end

  def start_result_task(%Camera{} = camera, opts \\ [], tag \\ :ffprobe_result) do
    min_interval_ms = Keyword.get(opts, :min_interval_ms, @min_interval_ms)
    max_concurrency = ffprobe_max_concurrency(opts)

    case FFprobeStore.reserve(
           camera.name,
           camera.source,
           min_interval_ms,
           max_concurrency
         ) do
      :ok ->
        try do
          task =
            Task.Supervisor.async_nolink(SesameDvr.FFprobeTaskSupervisor, fn ->
              {tag, run(camera, opts)}
            end)

          {:ok, task.ref}
        rescue
          error ->
            cancel_after_result_task_start_failure(camera, Exception.message(error))
        catch
          kind, reason ->
            cancel_after_result_task_start_failure(camera, "#{kind}: #{inspect(reason)}")
        end

      {:skip, reason} ->
        {:skip, reason}
    end
  end

  defp cancel_after_result_task_start_failure(%Camera{} = camera, reason) do
    :ok = FFprobeStore.cancel(camera.name, camera.source)
    message = "failed to start ffprobe task: #{reason}"
    Logger.warning("#{camera.name} #{message}")
    FFmpegLogStore.append(camera.name, :warning, message, %{source: "ffprobe"})

    EventLogStore.append(:warning, "#{camera.name}: #{message}", %{
      source: "ffprobe",
      event: "ffprobe_start_failed",
      camera: camera.name,
      reason: reason
    })

    {:skip, :start_failed}
  end

  defp ffprobe_max_concurrency(opts) do
    opts
    |> Keyword.get(:max_concurrency, Store.get().ffprobe_max_concurrency)
    |> normalize_max_concurrency()
  end

  defp normalize_max_concurrency(value) when is_integer(value) and value > 0, do: value
  defp normalize_max_concurrency(_value), do: 3

  def run(%Camera{} = camera, opts \\ []) do
    timeout_ms = Keyword.get(opts, :timeout_ms, @timeout_ms)

    case System.find_executable("ffprobe") do
      nil ->
        result =
          error_result(camera, [], %{
            error: "ffprobe executable not found",
            output: "",
            exitStatus: nil,
            timeoutMs: timeout_ms
          })

        persist_and_log(camera, result)
        result

      ffprobe ->
        args = build_args(camera)
        FFmpegLogStore.append(camera.name, :info, "Starting ffprobe", %{source: "ffprobe"})

        EventLogStore.append(:info, "Starting ffprobe: #{camera.name}", %{
          source: "ffprobe",
          event: "ffprobe_started",
          camera: camera.name
        })

        result =
          ffprobe
          |> run_command(args, timeout_ms)
          |> result_from_command(camera, args, timeout_ms)

        persist_and_log(camera, result)
        result
    end
  end

  defp build_args(%Camera{} = camera) do
    ["-hide_banner", "-v", "error"]
    |> maybe_add_rtsp_transport(camera.source)
    |> Kernel.++([
      "-show_format",
      "-show_streams",
      "-show_programs",
      "-print_format",
      "json",
      "-i",
      camera.source
    ])
  end

  defp maybe_add_rtsp_transport(args, source) do
    if String.match?(source, ~r/^rtsps?:\/\//i),
      do: args ++ ["-rtsp_transport", "tcp"],
      else: args
  end

  defp run_command(ffprobe, args, timeout_ms) do
    task =
      Task.async(fn ->
        try do
          {:ok, run_with_stderr_capture(ffprobe, args)}
        rescue
          error -> {:error, Exception.message(error)}
        catch
          kind, reason -> {:error, "#{kind}: #{inspect(reason)}"}
        end
      end)

    case Task.yield(task, timeout_ms) || Task.shutdown(task, :brutal_kill) do
      {:ok, result} -> result
      nil -> {:timeout, timeout_ms}
    end
  end

  defp result_from_command({:ok, {output, 0}}, %Camera{} = camera, args, timeout_ms) do
    case Jason.decode(output) do
      {:ok, decoded} when is_map(decoded) ->
        ok_result(camera, args, decoded, "", timeout_ms)

      {:error, reason} ->
        error_result(camera, args, %{
          error: "failed to decode ffprobe JSON: #{Exception.message(reason)}",
          output: truncate_output(output),
          exitStatus: 0,
          timeoutMs: timeout_ms
        })
    end
  end

  defp result_from_command({:ok, {output, stderr, 0}}, %Camera{} = camera, args, timeout_ms) do
    case Jason.decode(output) do
      {:ok, decoded} when is_map(decoded) ->
        ok_result(camera, args, decoded, stderr, timeout_ms)

      {:error, reason} ->
        error_result(camera, args, %{
          error: "failed to decode ffprobe JSON: #{Exception.message(reason)}",
          output: truncate_output(output),
          stderr: truncate_output(stderr),
          exitStatus: 0,
          timeoutMs: timeout_ms
        })
    end
  end

  defp result_from_command({:ok, {output, status}}, %Camera{} = camera, args, timeout_ms) do
    error_result(camera, args, %{
      error: "ffprobe exited with status #{status}",
      output: truncate_output(output),
      exitStatus: status,
      timeoutMs: timeout_ms
    })
  end

  defp result_from_command({:ok, {output, stderr, status}}, %Camera{} = camera, args, timeout_ms) do
    error_result(camera, args, %{
      error: "ffprobe exited with status #{status}",
      output: truncate_output(output),
      stderr: truncate_output(stderr),
      exitStatus: status,
      timeoutMs: timeout_ms
    })
  end

  defp result_from_command({:error, reason}, %Camera{} = camera, args, timeout_ms) do
    error_result(camera, args, %{
      error: reason,
      output: "",
      exitStatus: nil,
      timeoutMs: timeout_ms
    })
  end

  defp result_from_command({:timeout, timeout_ms}, %Camera{} = camera, args, _timeout_ms) do
    error_result(camera, args, %{
      error: "ffprobe timed out after #{timeout_ms}ms",
      output: "",
      exitStatus: nil,
      timeoutMs: timeout_ms
    })
  end

  defp ok_result(%Camera{} = camera, args, decoded, stderr, timeout_ms) do
    result = %{
      status: "ok",
      timestamp: timestamp(),
      source: camera.source,
      args: args,
      exitStatus: 0,
      timeoutMs: timeout_ms,
      streams: Map.get(decoded, "streams", []),
      programs: Map.get(decoded, "programs", []),
      chapters: Map.get(decoded, "chapters", []),
      format: Map.get(decoded, "format", %{})
    }

    if stderr == "" do
      result
    else
      Map.put(result, :stderr, truncate_output(stderr))
    end
  end

  defp error_result(%Camera{} = camera, args, fields) do
    Map.merge(
      %{
        status: "error",
        timestamp: timestamp(),
        source: camera.source,
        args: args
      },
      fields
    )
  end

  defp persist_and_log(%Camera{} = camera, %{status: "ok"} = result) do
    if current_camera?(camera) do
      :ok = FFprobeStore.complete(camera.name, camera.source, result)
      Logger.info("ffprobe completed for #{camera.name}: #{probe_summary(result)}")

      FFmpegLogStore.append(camera.name, :info, "ffprobe completed: #{probe_summary(result)}", %{
        source: "ffprobe"
      })

      EventLogStore.append(
        :info,
        "ffprobe completed for #{camera.name}: #{probe_summary(result)}",
        %{
          source: "ffprobe",
          event: "ffprobe_completed",
          camera: camera.name
        }
      )
    else
      :ok = FFprobeStore.cancel(camera.name, camera.source)
    end

    :ok
  end

  defp persist_and_log(%Camera{} = camera, %{status: "error"} = result) do
    if current_camera?(camera) do
      :ok = FFprobeStore.complete(camera.name, camera.source, result)
      Logger.warning("ffprobe failed for #{camera.name}: #{result.error}")

      FFmpegLogStore.append(camera.name, :warning, "ffprobe failed: #{result.error}", %{
        source: "ffprobe"
      })

      EventLogStore.append(:warning, "ffprobe failed for #{camera.name}: #{result.error}", %{
        source: "ffprobe",
        event: "ffprobe_failed",
        camera: camera.name
      })
    else
      :ok = FFprobeStore.cancel(camera.name, camera.source)
    end

    :ok
  end

  defp current_camera?(%Camera{} = camera) do
    case Store.fetch_camera(camera.name) do
      {:ok, %Camera{source: source}} ->
        source == camera.source

      :error ->
        false
    end
  end

  defp run_with_stderr_capture(ffprobe, args) do
    stderr_path =
      Path.join(
        System.tmp_dir!(),
        "sesame_dvr_ffprobe_#{System.unique_integer([:positive])}.stderr"
      )

    try do
      {output, status} =
        System.cmd(
          "sh",
          [
            "-c",
            "err=$1; shift; \"$@\" 2>\"$err\"",
            "sesame-dvr-ffprobe",
            stderr_path,
            ffprobe | args
          ],
          stderr_to_stdout: false
        )

      stderr =
        case File.read(stderr_path) do
          {:ok, data} -> data
          {:error, _reason} -> ""
        end

      {output, stderr, status}
    after
      File.rm(stderr_path)
    end
  end

  defp probe_summary(%{streams: streams}) when is_list(streams) do
    streams
    |> Enum.map(&stream_summary/1)
    |> Enum.reject(&(&1 == ""))
    |> case do
      [] -> "no streams"
      parts -> Enum.join(parts, ", ")
    end
  end

  defp probe_summary(_result), do: "no streams"

  defp stream_summary(stream) when is_map(stream) do
    [
      Map.get(stream, "codec_type"),
      Map.get(stream, "codec_name"),
      resolution(stream),
      Map.get(stream, "avg_frame_rate")
    ]
    |> Enum.reject(&blank?/1)
    |> Enum.join(" ")
  end

  defp stream_summary(_stream), do: ""

  defp resolution(%{"width" => width, "height" => height})
       when is_integer(width) and is_integer(height) do
    "#{width}x#{height}"
  end

  defp resolution(_stream), do: nil

  defp blank?(nil), do: true
  defp blank?(""), do: true
  defp blank?("0/0"), do: true
  defp blank?(_value), do: false

  defp truncate_output(output) when byte_size(output) <= @max_output_bytes, do: output

  defp truncate_output(output) do
    String.slice(output, 0, @max_output_bytes) <> "\n... ffprobe output truncated ..."
  end

  defp timestamp do
    DateTime.utc_now() |> DateTime.to_iso8601()
  end
end
