System.put_env(
  "SIMPLE_MEDIA_SERVER_CONFIG_PATH",
  Path.expand("fixtures/test_config.json", __DIR__)
)

System.put_env(
  "SIMPLE_MEDIA_SERVER_STATE_DIR",
  Path.join(System.tmp_dir!(), "simple_media_server_test_state")
)

ExUnit.start()
