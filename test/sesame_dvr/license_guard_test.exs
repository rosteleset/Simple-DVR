defmodule SesameDvr.LicenseGuardTest do
  use ExUnit.Case, async: false

  alias SesameDvr.License
  alias SesameDvr.LicenseGuard

  @now ~U[2026-04-28 12:00:00Z]
  @version_info %{
    buildId: "build-20260428",
    channel: "bootstrap-customer-specific",
    commitSha: "abcdef1234567890",
    protected: true,
    target: %{os: "linux", arch: "amd64"}
  }

  test "reports valid offline license in lease-ready status shape" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, pid} = start_guard(path, public_key, "host-fp")

    status = LicenseGuard.status(pid)

    assert status.status == "valid"
    assert status.valid == true
    assert status.effective == %{valid: true, reason: nil, message: nil}
    assert status.lease.status == "not_configured"
    assert status.lease.valid == nil
    assert status.offline.status == "valid"
    assert status.license.licenseId == "lic-test"
    assert status.license.artifactMatched == true
    assert is_binary(status.nextRefreshAt)
  end

  test "reports invalid fingerprint" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, pid} = start_guard(path, public_key, "other-fp")

    status = LicenseGuard.status(pid)

    assert status.status == "invalid"
    assert status.valid == false
    assert status.effective.reason == "fingerprint_mismatch"
    assert LicenseGuard.require_valid(pid) == {:error, "fingerprint_mismatch"}
  end

  test "reports expired license" do
    {private_key, public_key} = rsa_key_pair()

    path =
      write_license_document(
        License.build_document(
          %{
            "schema" => "sesame-dvr-license-v2",
            "licenseId" => "lic-test",
            "fingerprints" => ["host-fp"],
            "expiresAt" => "2026-04-27T00:00:00Z"
          },
          private_key
        )
      )

    {:ok, pid} = start_guard(path, public_key, "host-fp")

    status = LicenseGuard.status(pid)

    assert status.status == "invalid"
    assert status.effective.reason == "expired"
  end

  test "reports missing required license" do
    {_private_key, public_key} = rsa_key_pair()

    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_license_guard_#{System.unique_integer([:positive])}.json"
      )

    {:ok, pid} = start_guard(path, public_key, "host-fp")

    status = LicenseGuard.status(pid)

    assert status.status == "missing"
    assert status.required == true
    assert status.configured == false
    assert status.effective.reason == "missing_license"
  end

  test "checks features and limits" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, pid} = start_guard(path, public_key, "host-fp")

    assert LicenseGuard.require_feature("webrtc", pid) == :ok
    assert LicenseGuard.require_feature(:webrtc, pid) == :ok
    assert LicenseGuard.require_feature("ptz", pid) == {:error, {:feature_disabled, "ptz"}}
    assert LicenseGuard.limit("maxStreams", nil, pid) == 4
    assert LicenseGuard.limit(:missing, 9, pid) == 9
  end

  test "refreshes after license file changes" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, pid} = start_guard(path, public_key, "host-fp", refresh_interval_ms: 0)

    assert LicenseGuard.status(pid).status == "valid"

    File.write!(
      path,
      Jason.encode!(
        License.build_document(
          %{
            "schema" => "sesame-dvr-license-v2",
            "licenseId" => "lic-test",
            "fingerprints" => ["other-fp"]
          },
          private_key
        )
      )
    )

    status = LicenseGuard.refresh(pid)

    assert status.status == "invalid"
    assert status.effective.reason == "fingerprint_mismatch"
    assert status.nextRefreshAt == nil
  end

  defp start_guard(path, public_key, fingerprint, opts \\ []) do
    LicenseGuard.start_link(
      [
        name: nil,
        status_opts: [
          path: path,
          required: true,
          fingerprint: fingerprint,
          now: @now,
          public_key: public_key,
          version_info: @version_info
        ]
      ] ++ opts
    )
  end

  defp valid_document(private_key) do
    License.build_document(
      %{
        "schema" => "sesame-dvr-license-v2",
        "licenseId" => "lic-test",
        "customerId" => "customer-test",
        "serverName" => "test-server",
        "fingerprints" => ["host-fp"],
        "issuedAt" => "2026-04-28T00:00:00Z",
        "features" => ["protected", "webrtc"],
        "limits" => %{"maxStreams" => 4},
        "artifact" => %{
          "channels" => ["bootstrap-customer-specific"],
          "protected" => true,
          "target" => %{"os" => "linux", "arch" => "amd64"}
        }
      },
      private_key
    )
  end

  defp write_license_document(document) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_license_guard_#{System.unique_integer([:positive])}.json"
      )

    File.write!(path, Jason.encode!(document))
    on_exit(fn -> File.rm(path) end)
    path
  end

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 1024, 65_537})
    public_key = License.public_key_from_private(private_key)
    {private_key, public_key}
  end
end
