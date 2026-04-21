defmodule SimpleMediaServer.Profiling do
  @moduledoc false

  require Logger

  def enabled? do
    SimpleMediaServer.profiling_enabled?()
  end

  def span(name, fun) when is_function(fun, 0) do
    span(name, %{}, fun)
  end

  def span(name, metadata, fun) when is_map(metadata) and is_function(fun, 0) do
    if enabled?() do
      do_span(name, metadata, fun)
    else
      fun.()
    end
  end

  def span(name, metadata_fun, fun)
      when is_function(metadata_fun, 0) and is_function(fun, 0) do
    if enabled?() do
      do_span(name, metadata_fun.(), fun)
    else
      fun.()
    end
  end

  defp do_span(name, metadata, fun) do
    started_at = System.monotonic_time()
    reductions_before = reductions()

    try do
      result = fun.()
      emit(name, metadata, started_at, reductions_before, :ok)
      result
    catch
      kind, reason ->
        emit(
          name,
          Map.put(metadata, :failure, Exception.format_banner(kind, reason)),
          started_at,
          reductions_before,
          kind
        )

        :erlang.raise(kind, reason, __STACKTRACE__)
    end
  end

  defp emit(name, metadata, started_at, reductions_before, outcome) do
    elapsed_ms =
      System.monotonic_time()
      |> Kernel.-(started_at)
      |> System.convert_time_unit(:native, :microsecond)
      |> Kernel./(1_000)

    if elapsed_ms >= SimpleMediaServer.profiling_log_threshold_ms() do
      reductions_delta = max(reductions() - reductions_before, 0)

      Logger.info(fn ->
        [
          "profile ",
          format_field(:span, name),
          " ",
          format_field(:result, outcome),
          " ",
          format_field(:elapsed_ms, elapsed_ms),
          " ",
          format_field(:reductions, reductions_delta),
          format_metadata(metadata)
        ]
      end)
    end
  end

  defp format_metadata(metadata) do
    metadata
    |> Enum.sort_by(fn {key, _value} -> Atom.to_string(key) end)
    |> Enum.map(fn {key, value} -> [" ", format_field(key, value)] end)
  end

  defp format_field(key, value) do
    [Atom.to_string(key), "=", format_value(value)]
  end

  defp format_value(value) when is_float(value) do
    :erlang.float_to_binary(value, decimals: 3)
  end

  defp format_value(value) when is_atom(value), do: Atom.to_string(value)
  defp format_value(value) when is_integer(value), do: Integer.to_string(value)
  defp format_value(value), do: inspect(value)

  defp reductions do
    {:reductions, reductions} = Process.info(self(), :reductions)
    reductions
  end
end
