defmodule SimpleMediaServer.Ingest.Membrane.RtmpFailure do
  @moduledoc false

  @base_delay_ms 30_000
  @max_delay_ms 5 * 60_000

  def classify_exit({:membrane_child_crash, child, _reason}) do
    if rtmp_sink_child?(child), do: :rtmp_sink, else: :media
  end

  def classify_exit(_reason), do: :media

  def reconnect_delay_ms(failures) when is_integer(failures) and failures > 0 do
    @base_delay_ms
    |> Kernel.*(Bitwise.bsl(1, min(failures - 1, 4)))
    |> min(@max_delay_ms)
  end

  defp rtmp_sink_child?(:rtmp_sink), do: true
  defp rtmp_sink_child?({:rtmp_sink, _id}), do: true
  defp rtmp_sink_child?(_child), do: false
end
