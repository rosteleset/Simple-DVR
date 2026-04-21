defmodule SimpleMediaServer.Config do
  @moduledoc false

  alias __MODULE__.Camera

  defstruct dvr_root: "/var/dvr",
            ffmpeg_restart_delay_ms: 5_000,
            camera_stop_timeout_ms: 3_000,
            preview_duration: 0.2,
            preview_check_interval: 15_000,
            preview_max_concurrency: 1,
            segment_duration: 4,
            live_window: 6,
            cleanup_interval_minutes: 5,
            cameras: []

  defmodule Camera do
    @moduledoc false

    defstruct name: nil,
              source: nil,
              retention_days: nil,
              disable_audio: false,
              audio_args: [],
              ffmpeg_input_args: [],
              ffmpeg_args: [],
              rtmp_push_url: nil
  end

  def fetch_camera(%__MODULE__{cameras: cameras}, name) when is_binary(name) do
    case Enum.find(cameras, &(&1.name == name)) do
      nil -> :error
      camera -> {:ok, camera}
    end
  end

  def camera_names(%__MODULE__{cameras: cameras}) do
    Enum.map(cameras, & &1.name)
  end
end
