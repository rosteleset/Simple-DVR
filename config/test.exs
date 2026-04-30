import Config

config :simple_media_server,
  start_runtime: false,
  state_dir: Path.join(System.tmp_dir!(), "simple_media_server_test_state")
