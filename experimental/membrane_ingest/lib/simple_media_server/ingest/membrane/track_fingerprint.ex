defmodule SimpleMediaServer.Ingest.Membrane.TrackFingerprint do
  @moduledoc false

  def build(tracks) when is_list(tracks) do
    tracks
    |> Enum.uniq_by(& &1.control_path)
    |> Enum.sort_by(& &1.control_path)
    |> Enum.map(fn track ->
      {track.type, encoding_upper(track), rtp_clock(track), track.control_path}
    end)
  end

  defp encoding_upper(track) do
    case track.rtpmap do
      %{encoding: name} when is_binary(name) -> String.upcase(name)
      _other -> ""
    end
  end

  defp rtp_clock(track) do
    case track.rtpmap do
      %{clock_rate: clock_rate} when is_integer(clock_rate) -> clock_rate
      _other -> nil
    end
  end
end
