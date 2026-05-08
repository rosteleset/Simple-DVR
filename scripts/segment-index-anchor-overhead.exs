defmodule SesameDvr.SegmentIndexAnchorOverhead do
  @moduledoc false

  alias SesameDvr.Native.FFmpegIngest

  @defaults %{
    entries: 10_000,
    iterations: 200,
    segment_duration: 4,
    noise_multiple: 2.0,
    noise_floor_us: 100,
    json_out: nil,
    out_dir: nil,
    require_within_noise: false
  }

  def main(argv) do
    {opts, _args, invalid} =
      OptionParser.parse(argv,
        aliases: [e: :entries, i: :iterations, o: :json_out],
        strict: [
          entries: :integer,
          iterations: :integer,
          segment_duration: :integer,
          noise_multiple: :float,
          noise_floor_us: :integer,
          json_out: :string,
          out_dir: :string,
          require_within_noise: :boolean,
          help: :boolean
        ]
      )

    if opts[:help] do
      IO.puts(usage())
      System.halt(0)
    end

    if invalid != [] do
      raise ArgumentError, "invalid options: #{inspect(invalid)}\n\n#{usage()}"
    end

    opts =
      @defaults
      |> Map.merge(Map.new(opts))
      |> validate_opts()

    result = run(opts)
    maybe_halt_on_noise_acceptance(result, opts)
  end

  defp usage do
    """
    Usage:
      mix run --no-start scripts/segment-index-anchor-overhead.exs [options]

    Options:
      --entries, -e N         Entry count. Default: #{@defaults.entries}
      --iterations, -i N      Measured iterations per path. Default: #{@defaults.iterations}
      --segment-duration N    Segment duration seconds. Default: #{@defaults.segment_duration}
      --noise-multiple N      Allowed overhead vs core/core noise. Default: #{@defaults.noise_multiple}
      --noise-floor-us N      Minimum allowed overhead floor in microseconds. Default: #{@defaults.noise_floor_us}
      --json-out, -o PATH     Write JSON result to path.
      --out-dir PATH          Anchor build output dir.
      --require-within-noise  Exit 2 when guarded overhead is outside the core/core noise envelope.
    """
  end

  defp validate_opts(opts) do
    opts
    |> positive_int!(:entries)
    |> positive_int!(:iterations)
    |> positive_int!(:segment_duration)
    |> positive_float!(:noise_multiple)
    |> non_negative_int!(:noise_floor_us)
  end

  defp positive_int!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_integer(value) and value > 0 do
      opts
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a positive integer"
    end
  end

  defp non_negative_int!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_integer(value) and value >= 0 do
      opts
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a non-negative integer"
    end
  end

  defp positive_float!(opts, key) do
    value = Map.fetch!(opts, key)

    if is_number(value) and value > 0 do
      Map.put(opts, key, value * 1.0)
    else
      raise ArgumentError,
            "--#{String.replace(to_string(key), "_", "-")} must be a positive number"
    end
  end

  defp run(opts) do
    unless FFmpegIngest.license_api_available?() and FFmpegIngest.anchor_api_available?() do
      raise "native license/anchor API is unavailable"
    end

    unless System.find_executable("cargo") do
      raise "cargo is required to build test license anchor"
    end

    out_dir =
      opts[:out_dir] ||
        Path.join(
          System.tmp_dir!(),
          "sesame-dvr-segment-index-anchor-overhead-#{System.unique_integer([:positive])}"
        )

    keep_out_dir? = is_binary(opts[:out_dir])
    started_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    try do
      {anchor_path, anchor_sha, anchor_key_sha} = build_anchor!(out_dir)
      load_license_and_anchor!(anchor_path, anchor_sha, anchor_key_sha)

      entries = synthetic_entries(opts[:entries], opts[:segment_duration])

      assert_equivalent!(entries, opts[:segment_duration])

      warmup(entries, opts[:segment_duration])

      core_a =
        measure(opts[:iterations], fn ->
          {:ok, _ranges} =
            FFmpegIngest.segment_index_core_ranges_from_entries(
              entries,
              opts[:segment_duration]
            )
        end)

      core_b =
        measure(opts[:iterations], fn ->
          {:ok, _ranges} =
            FFmpegIngest.segment_index_core_ranges_from_entries(
              entries,
              opts[:segment_duration]
            )
        end)

      guarded =
        measure(opts[:iterations], fn ->
          {:ok, _ranges} =
            FFmpegIngest.segment_index_ranges_from_entries(entries, opts[:segment_duration])
        end)

      noise = noise_summary(core_a, core_b, opts)
      overhead = overhead_summary(guarded, core_b)

      result = %{
        schema: "sesame-dvr-segment-index-anchor-overhead-v1",
        startedAt: started_at,
        finishedAt: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
        options:
          Map.take(opts, [
            :entries,
            :iterations,
            :segment_duration,
            :noise_multiple,
            :noise_floor_us,
            :require_within_noise
          ]),
        anchor: %{
          path: anchor_path,
          sha256: anchor_sha,
          status: FFmpegIngest.anchor_status()
        },
        core: core_b,
        coreNoiseBaseline: %{first: core_a, second: core_b},
        guarded: guarded,
        noise: noise,
        overhead: overhead,
        withinNoise: within_noise_summary(overhead, noise)
      }

      emit_result(result, opts[:json_out])
      result
    after
      FFmpegIngest.anchor_clear()
      FFmpegIngest.license_clear()

      unless keep_out_dir? do
        File.rm_rf(out_dir)
      end
    end
  end

  defp maybe_halt_on_noise_acceptance(result, %{require_within_noise: true}) do
    if get_in(result, [:withinNoise, :ok]) == true do
      result
    else
      IO.puts(:stderr, "SegmentIndex anchor overhead is outside the core/core noise envelope")
      System.halt(2)
    end
  end

  defp maybe_halt_on_noise_acceptance(result, _opts), do: result

  defp build_anchor!(out_dir) do
    secret_hex = "00112233445566778899aabbccddeeff"
    anchor_key_sha = secret_hex |> Base.decode16!(case: :lower) |> sha256_hex()
    script = Path.join(__DIR__, "build-license-anchor.sh")

    {output, status} =
      System.cmd(
        script,
        [
          "--fingerprint-sha256",
          String.duplicate("a", 64),
          "--activation-id",
          "act-overhead",
          "--license-id",
          "lic-overhead",
          "--build-id",
          "build-overhead",
          "--build-channel",
          "protected",
          "--policy-id",
          "segment-index-overhead",
          "--secret-hex",
          secret_hex,
          "--out-dir",
          out_dir
        ],
        stderr_to_stdout: true
      )

    if status != 0 do
      raise "anchor build failed:\n#{output}"
    end

    anchor_path = output |> String.split("\n", trim: true) |> List.last()
    anchor_sha = File.read!(anchor_path) |> sha256_hex()
    {anchor_path, anchor_sha, anchor_key_sha}
  end

  defp load_license_and_anchor!(anchor_path, anchor_sha, anchor_key_sha) do
    :ok = FFmpegIngest.anchor_clear()
    :ok = FFmpegIngest.license_clear()

    :ok =
      FFmpegIngest.license_load(%{
        effective: %{valid: true},
        license: %{licenseId: "lic-overhead", features: ["protected"]},
        version: %{anchor: %{required: true}}
      })

    :ok = FFmpegIngest.anchor_load(anchor_path, anchor_sha, anchor_key_sha)
  end

  defp synthetic_entries(count, segment_duration) do
    for index <- 0..(count - 1) do
      %{unix: index * segment_duration}
    end
  end

  defp assert_equivalent!(entries, segment_duration) do
    core = FFmpegIngest.segment_index_core_ranges_from_entries(entries, segment_duration)
    guarded = FFmpegIngest.segment_index_ranges_from_entries(entries, segment_duration)

    if core != guarded do
      raise "guarded SegmentIndex output differs from common core output"
    end
  end

  defp warmup(entries, segment_duration) do
    for _ <- 1..10 do
      {:ok, _ranges} =
        FFmpegIngest.segment_index_core_ranges_from_entries(entries, segment_duration)

      {:ok, _ranges} = FFmpegIngest.segment_index_ranges_from_entries(entries, segment_duration)
    end
  end

  defp measure(iterations, fun) do
    samples =
      for _ <- 1..iterations do
        {us, _result} = :timer.tc(fun)
        us
      end

    summarize_us(samples)
    |> Map.put(:iterations, iterations)
  end

  defp noise_summary(left, right, opts) do
    avg_delta = abs(right.avgUs - left.avgUs)
    p95_delta = abs(right.p95Us - left.p95Us)
    p99_delta = abs(right.p99Us - left.p99Us)

    %{
      avgDeltaUs: avg_delta,
      p95DeltaUs: p95_delta,
      p99DeltaUs: p99_delta,
      allowedAvgDeltaUs: allowed_noise_delta(avg_delta, opts),
      allowedP95DeltaUs: allowed_noise_delta(p95_delta, opts),
      allowedP99DeltaUs: allowed_noise_delta(p99_delta, opts)
    }
  end

  defp overhead_summary(guarded, core) do
    %{
      avgRatio: ratio(guarded.avgUs, core.avgUs),
      p95Ratio: ratio(guarded.p95Us, core.p95Us),
      p99Ratio: ratio(guarded.p99Us, core.p99Us),
      avgDeltaUs: guarded.avgUs - core.avgUs,
      p95DeltaUs: guarded.p95Us - core.p95Us,
      p99DeltaUs: guarded.p99Us - core.p99Us
    }
  end

  defp within_noise_summary(overhead, noise) do
    avg_ok = overhead.avgDeltaUs <= noise.allowedAvgDeltaUs
    p95_ok = overhead.p95DeltaUs <= noise.allowedP95DeltaUs
    p99_ok = overhead.p99DeltaUs <= noise.allowedP99DeltaUs

    %{
      ok: avg_ok and p95_ok and p99_ok,
      avg: avg_ok,
      p95: p95_ok,
      p99: p99_ok
    }
  end

  defp allowed_noise_delta(delta, opts) do
    max(round(delta * opts[:noise_multiple]), opts[:noise_floor_us])
  end

  defp summarize_us(samples) do
    sorted = Enum.sort(samples)

    %{
      minUs: List.first(sorted),
      p50Us: percentile(sorted, 0.50),
      p95Us: percentile(sorted, 0.95),
      p99Us: percentile(sorted, 0.99),
      maxUs: List.last(sorted),
      avgUs: div(Enum.sum(sorted), max(length(sorted), 1))
    }
  end

  defp percentile(sorted, ratio) do
    index =
      ((length(sorted) - 1) * ratio)
      |> Float.ceil()
      |> trunc()

    Enum.at(sorted, index)
  end

  defp ratio(_left, 0), do: nil
  defp ratio(left, right), do: left / right

  defp sha256_hex(value), do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

  defp emit_result(result, nil) do
    IO.puts(Jason.encode!(result, pretty: true))
  end

  defp emit_result(result, path) do
    File.mkdir_p!(Path.dirname(path))
    File.write!(path, Jason.encode!(result, pretty: true) <> "\n")
    IO.puts("Wrote SegmentIndex anchor overhead report: #{path}")
  end
end

SesameDvr.SegmentIndexAnchorOverhead.main(System.argv())
