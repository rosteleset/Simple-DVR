defmodule SimpleMediaServer.MixProject do
  use Mix.Project

  def project do
    [
      app: :simple_media_server,
      version: "0.1.0",
      elixir: "~> 1.14",
      start_permanent: Mix.env() == :prod,
      deps: deps()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :inets, :ssl, :crypto, :public_key],
      mod: {SimpleMediaServer.Application, []}
    ]
  end

  defp deps do
    [
      {:bandit, "~> 1.10"},
      {:plug, "~> 1.19"},
      {:jason, "~> 1.4"},
      {:membrane_core, "~> 1.1"},
      {:membrane_rtsp, path: "vendor/membrane_rtsp", override: true},
      {:membrane_rtp_plugin, path: "vendor/membrane_rtp_plugin", override: true},
      {:membrane_rtsp_plugin, path: "vendor/membrane_rtsp_plugin"},
      {:membrane_http_adaptive_stream_plugin,
       path: "vendor/membrane_http_adaptive_stream_plugin"},
      {:membrane_h26x_plugin, path: "vendor/membrane_h26x_plugin", override: true},
      {:membrane_rtmp_plugin, "~> 0.29.3"},
      {:membrane_udp_plugin, "~> 0.14.0"},
      {:membrane_hackney_plugin, "~> 0.11.0"},
      {:membrane_mpeg_ts_plugin, "~> 2.4"}
    ]
  end
end
