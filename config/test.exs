import Config

config :sesame_dvr,
  config_path: Path.expand("../test/fixtures/test_config.json", __DIR__),
  start_runtime: false,
  state_dir: Path.join(System.tmp_dir!(), "sesame_dvr_test_state")
