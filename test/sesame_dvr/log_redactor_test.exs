defmodule SesameDvr.LogRedactorTest do
  use ExUnit.Case, async: true

  alias SesameDvr.LogRedactor

  test "redacts URL userinfo" do
    assert LogRedactor.redact_url("rtsp://video:secret@10.0.0.1/Stream0") ==
             "rtsp://<redacted>@10.0.0.1/Stream0"

    assert LogRedactor.redact_url("rtsp://10.0.0.1/Stream0") == "rtsp://10.0.0.1/Stream0"
  end

  test "redacts credentialed URLs embedded in log text" do
    text =
      "failed to open rtsp://video:secret@10.0.0.1/Stream0 and http://admin:pass@example.test/a"

    redacted = LogRedactor.redact_text(text)

    assert redacted ==
             "failed to open rtsp://<redacted>@10.0.0.1/Stream0 and http://<redacted>@example.test/a"

    refute redacted =~ "secret"
    refute redacted =~ "admin:pass"
  end
end
