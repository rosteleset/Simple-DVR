defmodule SimpleMediaServer.Native.FFmpegIngest do
  @moduledoc false

  @on_load :load_nif

  @type ingest_ref :: reference()

  def available? do
    case version() do
      version when is_binary(version) -> version != ""
      _other -> false
    end
  rescue
    _error -> false
  end

  def version, do: nif_version()

  def start(opts) when is_map(opts) do
    nif_start(
      Map.fetch!(opts, :camera_name),
      Map.fetch!(opts, :source),
      Map.fetch!(opts, :playlist_path),
      Map.fetch!(opts, :segment_pattern),
      Map.fetch!(opts, :init_filename),
      Map.fetch!(opts, :segment_duration),
      Map.get(opts, :rtsp_transport_tcp, false),
      Map.get(opts, :copy_audio, true),
      Map.get(opts, :rtmp_url)
    )
  rescue
    error -> {:error, error}
  end

  def stop(ref), do: nif_stop(ref)
  def alive?(ref), do: nif_alive(ref)
  def status(ref), do: nif_status(ref)
  def stats(ref), do: decode_stats(nif_stats(ref))

  def export_mp4(input_url, output_path) when is_binary(input_url) and is_binary(output_path) do
    case nif_export_mp4(input_url, output_path) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  def export_jpeg(input_url, output_path) when is_binary(input_url) and is_binary(output_path) do
    case nif_export_jpeg(input_url, output_path) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
      other -> {:error, {:unexpected_result, other}}
    end
  rescue
    error -> {:error, error}
  end

  defp load_nif do
    with nif_path <- nif_path(),
         :ok <- :erlang.load_nif(nif_path, 0) do
      :ok
    else
      _other -> :ok
    end
  rescue
    _error -> :ok
  end

  defp nif_path do
    case :code.priv_dir(:simple_media_server) do
      priv when is_list(priv) ->
        :filename.join(priv, ~c"native/ffmpeg_ingest_nif")

      _other ->
        __DIR__
        |> Path.expand("../../../priv/native/ffmpeg_ingest_nif")
        |> String.to_charlist()
    end
  end

  defp nif_version, do: :erlang.nif_error(:nif_not_loaded)

  defp nif_start(
         _camera_name,
         _source,
         _playlist_path,
         _segment_pattern,
         _init_filename,
         _duration,
         _rtsp,
         _audio,
         _rtmp_url
       ),
       do: :erlang.nif_error(:nif_not_loaded)

  defp nif_stop(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_alive(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_status(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_stats(_ref), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_export_mp4(_input_url, _output_path), do: :erlang.nif_error(:nif_not_loaded)
  defp nif_export_jpeg(_input_url, _output_path), do: :erlang.nif_error(:nif_not_loaded)

  defp decode_stats(stats) when is_map(stats) do
    %{
      cameraName: get_stat(stats, "cameraName"),
      nativeThreadId: positive_int(get_stat(stats, "nativeThreadId")),
      nativeThreadName: blank_to_nil(get_stat(stats, "nativeThreadName")),
      rtmpEnabled: get_stat(stats, "rtmpEnabled") == true,
      copyAudio: get_stat(stats, "copyAudio") == true,
      packetsTotal: non_negative_int(get_stat(stats, "packetsTotal")),
      videoPackets: non_negative_int(get_stat(stats, "videoPackets")),
      audioPackets: non_negative_int(get_stat(stats, "audioPackets")),
      skippedPackets: non_negative_int(get_stat(stats, "skippedPackets")),
      inputOpenNs: non_negative_int(get_stat(stats, "inputOpenNs")),
      outputSetupNs: non_negative_int(get_stat(stats, "outputSetupNs")),
      writeHeaderNs: non_negative_int(get_stat(stats, "writeHeaderNs")),
      inputReadNs: non_negative_int(get_stat(stats, "inputReadNs")),
      timestampNormalizeNs: non_negative_int(get_stat(stats, "timestampNormalizeNs")),
      writePacketNs: non_negative_int(get_stat(stats, "writePacketNs")),
      finishNs: non_negative_int(get_stat(stats, "finishNs")),
      lastPacketUnixMs: zero_to_nil(get_stat(stats, "lastPacketUnixMs"))
    }
  end

  defp decode_stats(_other), do: %{}

  defp get_stat(stats, key), do: Map.get(stats, key) || Map.get(stats, String.to_atom(key))

  defp positive_int(value) when is_integer(value) and value > 0, do: value
  defp positive_int(_value), do: nil

  defp non_negative_int(value) when is_integer(value) and value >= 0, do: value
  defp non_negative_int(_value), do: 0

  defp zero_to_nil(value) when is_integer(value) and value > 0, do: value
  defp zero_to_nil(_value), do: nil

  defp blank_to_nil(value) when is_binary(value) do
    case String.trim(value) do
      "" -> nil
      trimmed -> trimmed
    end
  end

  defp blank_to_nil(_value), do: nil
end
