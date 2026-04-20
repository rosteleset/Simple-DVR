System.put_env(
  "SIMPLE_MEDIA_SERVER_CONFIG_PATH",
  Path.expand("fixtures/test_config.json", __DIR__)
)

ExUnit.start()
