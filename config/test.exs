import Config

config :simple_media_server,
  config_path: Path.expand("../test/fixtures/test_config.json", __DIR__),
  start_runtime: false,
  state_dir: Path.join(System.tmp_dir!(), "simple_media_server_test_state")
