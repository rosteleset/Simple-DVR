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
      extra_applications: [:logger, :inets, :ssl],
      mod: {SimpleMediaServer.Application, []}
    ]
  end

  defp deps do
    [
      {:bandit, "~> 1.10"},
      {:file_system, "~> 1.1"},
      {:plug, "~> 1.19"},
      {:jason, "~> 1.4"}
    ]
  end
end
