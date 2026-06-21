import Config

config :sesame_dvr,
  config_path: Path.expand("../test/fixtures/test_config.json", __DIR__),
  config_store_fast_reads: false,
  license_guard_fast_reads: false,
  native_cidx_materializer_enabled: false,
  start_runtime: false,
  state_dir: Path.join(System.tmp_dir!(), "sesame_dvr_test_state")
