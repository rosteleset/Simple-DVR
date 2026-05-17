System.delete_env("SESAME_DVR_CONFIG_PATH")

System.put_env(
  "SESAME_DVR_CONFIG_PATH",
  Path.expand("fixtures/test_config.json", __DIR__)
)

System.delete_env("SESAME_DVR_STATE_DIR")

System.put_env(
  "SESAME_DVR_STATE_DIR",
  Path.join(System.tmp_dir!(), "sesame_dvr_test_state")
)

Application.put_env(:sesame_dvr, :segment_index_apply_delay_ms, 0)

ExUnit.start()
