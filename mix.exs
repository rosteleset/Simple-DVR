defmodule SesameDvr.MixProject do
  use Mix.Project

  def project do
    [
      app: :sesame_dvr,
      version: "0.1.0",
      elixir: "~> 1.14",
      elixirc_options: elixirc_options(),
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      releases: releases()
    ]
  end

  def application do
    [
      extra_applications: [:logger, :inets, :ssl, :crypto, :public_key],
      mod: {SesameDvr.Application, []}
    ]
  end

  defp deps do
    [
      {:bandit, "~> 1.10"},
      {:plug, "~> 1.19"},
      {:jason, "~> 1.4"}
    ]
  end

  defp releases do
    [
      sesame_dvr: [
        include_erts: release_include_erts?(),
        include_executables_for: [:unix]
      ]
    ]
  end

  defp elixirc_options do
    if Mix.env() == :prod do
      [debug_info: false]
    else
      []
    end
  end

  defp release_include_erts? do
    System.get_env("SESAME_DVR_RELEASE_INCLUDE_ERTS", "true") not in ["0", "false", "FALSE"]
  end
end
