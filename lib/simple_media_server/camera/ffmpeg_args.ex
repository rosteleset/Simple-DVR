defmodule SimpleMediaServer.Camera.FFmpegArgs do
  @moduledoc false

  alias SimpleMediaServer.Config
  alias SimpleMediaServer.Config.Camera
  alias SimpleMediaServer.Ingest.FileContract

  @hls_list_size "120"

  def build(%Config{} = config, %Camera{} = camera, init_filename)
      when is_binary(init_filename) do
    output_dir = FileContract.producer_camera_path(config, camera)
    segment_duration = number_to_string(config.segment_duration)

    args =
      ["-hide_banner", "-loglevel", "warning"]
      |> maybe_add_rtsp_transport(camera.source)
      |> Kernel.++(camera.ffmpeg_input_args)
      |> Kernel.++(["-i", camera.source, "-map", "0:v:0", "-c:v", "copy"])
      |> add_audio_args(camera)
      |> add_output_args(config, camera, output_dir, segment_duration, init_filename)

    {:ok, args}
  end

  defp maybe_add_rtsp_transport(args, source) do
    if rtsp_source?(source), do: args ++ ["-rtsp_transport", "tcp"], else: args
  end

  defp add_audio_args(args, %Camera{audio_args: [_ | _] = audio_args}) do
    args ++ audio_args
  end

  defp add_audio_args(args, %Camera{disable_audio: true}) do
    args ++ ["-an"]
  end

  defp add_audio_args(args, _camera) do
    args ++ ["-c:a", "copy"]
  end

  defp add_output_args(
         args,
         %Config{} = config,
         %Camera{} = camera,
         output_dir,
         segment_duration,
         init_filename
       ) do
    common_hls_segment_path = "#{output_dir}/%Y-%m-%d/%H/%Y%m%d_%H%M%S.m4s"

    if rtmp_push_enabled?(config, camera) do
      tee_outputs =
        [
          "[f=hls:onfail=ignore:hls_time=#{segment_duration}:hls_segment_type=fmp4:hls_list_size=#{@hls_list_size}:hls_fmp4_init_filename=#{init_filename}:strftime=1:strftime_mkdir=1:hls_segment_filename=#{common_hls_segment_path}]#{output_dir}/index.m3u8",
          "[f=flv:onfail=ignore]#{camera.rtmp_push_url}"
        ]
        |> Enum.join("|")

      args ++ camera.ffmpeg_args ++ ["-f", "tee", tee_outputs]
    else
      args ++
        [
          "-f",
          "hls",
          "-hls_time",
          segment_duration,
          "-hls_segment_type",
          "fmp4",
          "-hls_list_size",
          @hls_list_size,
          "-hls_fmp4_init_filename",
          init_filename,
          "-strftime",
          "1",
          "-strftime_mkdir",
          "1",
          "-hls_segment_filename",
          common_hls_segment_path
        ] ++ camera.ffmpeg_args ++ ["#{output_dir}/index.m3u8"]
    end
  end

  defp rtsp_source?(source) do
    String.match?(source, ~r/^rtsps?:\/\//i)
  end

  defp rtmp_push_enabled?(%Config{rtmp_push_enabled: true}, %Camera{rtmp_push_url: url})
       when is_binary(url) do
    String.trim(url) != ""
  end

  defp rtmp_push_enabled?(%Config{}, %Camera{}), do: false

  defp number_to_string(value) when is_integer(value), do: Integer.to_string(value)

  defp number_to_string(value) when is_float(value),
    do: :erlang.float_to_binary(value, [:compact])
end
