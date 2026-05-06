defmodule SesameDvr.LicenseTest do
  use ExUnit.Case, async: false

  alias SesameDvr.License

  @now ~U[2026-04-28 12:00:00Z]
  @version_info %{
    buildId: "build-20260428",
    channel: "bootstrap-customer-specific",
    commitSha: "abcdef1234567890",
    protected: true,
    target: %{os: "linux", arch: "amd64"}
  }

  test "verifies a signed matching license" do
    {private_key, public_key} = rsa_key_pair()

    payload = %{
      "schema" => "sesame-dvr-license-v1",
      "licenseId" => "lic-test",
      "serverName" => "test-server",
      "fingerprints" => ["host-fp"],
      "issuedAt" => "2026-04-28T00:00:00Z",
      "expiresAt" => "2026-04-29T00:00:00Z"
    }

    document = License.build_document(payload, private_key)

    assert {:ok, %{payload: ^payload, fingerprint: "host-fp"}} =
             License.verify_document(document, public_key, "host-fp", @now)
  end

  test "rejects fingerprint mismatch" do
    {private_key, public_key} = rsa_key_pair()

    document =
      License.build_document(
        %{
          "schema" => "sesame-dvr-license-v1",
          "fingerprints" => ["allowed-fp"],
          "issuedAt" => "2026-04-28T00:00:00Z"
        },
        private_key
      )

    assert {:error, :fingerprint_mismatch} =
             License.verify_document(document, public_key, "other-fp", @now)
  end

  test "rejects tampered payload" do
    {private_key, public_key} = rsa_key_pair()

    document =
      License.build_document(
        %{"schema" => "sesame-dvr-license-v1", "fingerprints" => ["host-fp"]},
        private_key
      )

    tampered = put_in(document, ["payload", "serverName"], "changed")

    assert {:error, :invalid_signature} =
             License.verify_document(tampered, public_key, "host-fp", @now)
  end

  test "rejects expired license" do
    {private_key, public_key} = rsa_key_pair()

    document =
      License.build_document(
        %{
          "schema" => "sesame-dvr-license-v1",
          "fingerprints" => ["host-fp"],
          "expiresAt" => "2026-04-27T00:00:00Z"
        },
        private_key
      )

    assert {:error, :expired} = License.verify_document(document, public_key, "host-fp", @now)
  end

  test "verifies signed v2 license with artifact constraints" do
    {private_key, public_key} = rsa_key_pair()

    payload = %{
      "schema" => "sesame-dvr-license-v2",
      "licenseId" => "lic-test",
      "customerId" => "customer-test",
      "serverName" => "test-server",
      "fingerprints" => ["host-fp"],
      "issuedAt" => "2026-04-28T00:00:00Z",
      "keyId" => "production-2026-05",
      "features" => ["protected", "webrtc"],
      "limits" => %{"maxStreams" => 4},
      "artifact" => %{
        "channels" => ["bootstrap-customer-specific"],
        "buildIds" => ["build-20260428"],
        "commitShas" => ["abcdef123456"],
        "protected" => true,
        "target" => %{"os" => "linux", "arch" => "amd64"}
      }
    }

    document = License.build_document(payload, private_key)

    assert {:ok, %{payload: ^payload, fingerprint: "host-fp"}} =
             License.verify_document(document, public_key, "host-fp", @now, @version_info)
  end

  test "selects public key by key id from keyring" do
    {old_private_key, old_public_key} = rsa_key_pair()
    {new_private_key, new_public_key} = rsa_key_pair()

    keyring = [
      %{id: "production-old", public_key: old_public_key},
      %{id: "production-new", public_key: new_public_key}
    ]

    payload = %{
      "schema" => "sesame-dvr-license-v2",
      "licenseId" => "lic-test",
      "fingerprints" => ["host-fp"],
      "keyId" => "production-new",
      "artifact" => %{"channels" => ["bootstrap-customer-specific"], "protected" => true}
    }

    document = License.build_document(payload, new_private_key)

    assert {:ok, %{payload: ^payload, fingerprint: "host-fp"}} =
             License.verify_document(document, keyring, "host-fp", @now, @version_info)

    unknown_key_document =
      payload
      |> Map.put("keyId", "production-missing")
      |> License.build_document(new_private_key)

    assert {:error, {:unknown_license_key_id, "production-missing"}} =
             License.verify_document(
               unknown_key_document,
               keyring,
               "host-fp",
               @now,
               @version_info
             )

    revoked_keyring = [
      %{id: "production-old", public_key: old_public_key, revoked_at: "2026-04-01T00:00:00Z"},
      %{id: "production-new", public_key: new_public_key}
    ]

    revoked_document =
      payload
      |> Map.put("keyId", "production-old")
      |> License.build_document(old_private_key)

    assert {:error, {:license_key_revoked, "production-old"}} =
             License.verify_document(
               revoked_document,
               revoked_keyring,
               "host-fp",
               @now,
               @version_info
             )
  end

  test "rejects v2 license when artifact channel is not allowed" do
    {private_key, public_key} = rsa_key_pair()

    document =
      License.build_document(
        %{
          "schema" => "sesame-dvr-license-v2",
          "fingerprints" => ["host-fp"],
          "artifact" => %{"channels" => ["production"]}
        },
        private_key
      )

    assert {:error, {:artifact_constraint_mismatch, "channel"}} =
             License.verify_document(document, public_key, "host-fp", @now, @version_info)
  end

  test "reports valid license status" do
    {private_key, public_key} = rsa_key_pair()

    payload = %{
      "schema" => "sesame-dvr-license-v1",
      "licenseId" => "lic-test",
      "customerId" => "customer-test",
      "serverName" => "test-server",
      "fingerprints" => ["host-fp"],
      "issuedAt" => "2026-04-28T00:00:00Z",
      "expiresAt" => "2026-04-29T00:00:00Z",
      "features" => ["protected"],
      "limits" => %{"streams" => 4}
    }

    path = write_license_document(License.build_document(payload, private_key))

    status =
      License.status(
        path: path,
        required: true,
        fingerprint: "host-fp",
        now: @now,
        public_key: public_key
      )

    assert status.status == "valid"
    assert status.valid == true
    assert status.required == true
    assert status.configured == true
    assert status.error == nil
    assert status.license.trusted == true
    assert status.license.licenseId == "lic-test"
    assert status.license.customerId == "customer-test"
    assert status.license.serverName == "test-server"
    assert status.license.fingerprintCount == 1
    assert status.license.fingerprintMatched == true
    assert status.license.features == ["protected"]
    assert status.license.limits == %{"streams" => 4}
  end

  test "reports trusted invalid license status for artifact mismatch" do
    {private_key, public_key} = rsa_key_pair()

    path =
      write_license_document(
        License.build_document(
          %{
            "schema" => "sesame-dvr-license-v2",
            "licenseId" => "lic-test",
            "serverName" => "test-server",
            "fingerprints" => ["host-fp"],
            "artifact" => %{
              "channels" => ["production"],
              "protected" => true,
              "target" => %{"os" => "linux", "arch" => "amd64"}
            }
          },
          private_key
        )
      )

    status =
      License.status(
        path: path,
        required: true,
        fingerprint: "host-fp",
        now: @now,
        public_key: public_key,
        version_info: @version_info
      )

    assert status.status == "invalid"
    assert status.valid == false
    assert status.error.reason == "artifact_constraint_mismatch"
    assert status.license.trusted == true
    assert status.license.artifactMatched == false
    assert status.license.artifactConstraints.channels == ["production"]
  end

  test "reports missing required license status" do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_license_status_#{System.unique_integer([:positive])}.json"
      )

    status = License.status(path: path, required: true, fingerprint: "host-fp", now: @now)

    assert status.status == "missing"
    assert status.valid == false
    assert status.required == true
    assert status.configured == false
    assert status.error.reason == "missing_license"
    assert status.license == nil
  end

  test "reports trusted invalid license status for fingerprint mismatch" do
    {private_key, public_key} = rsa_key_pair()

    path =
      write_license_document(
        License.build_document(
          %{
            "schema" => "sesame-dvr-license-v1",
            "licenseId" => "lic-test",
            "serverName" => "test-server",
            "fingerprints" => ["allowed-fp"],
            "issuedAt" => "2026-04-28T00:00:00Z"
          },
          private_key
        )
      )

    status =
      License.status(
        path: path,
        required: true,
        fingerprint: "other-fp",
        now: @now,
        public_key: public_key
      )

    assert status.status == "invalid"
    assert status.valid == false
    assert status.error.reason == "fingerprint_mismatch"
    assert status.license.trusted == true
    assert status.license.licenseId == "lic-test"
    assert status.license.fingerprintMatched == false
  end

  test "does not trust tampered license status payload" do
    {private_key, public_key} = rsa_key_pair()

    document =
      License.build_document(
        %{
          "schema" => "sesame-dvr-license-v1",
          "licenseId" => "lic-test",
          "serverName" => "test-server",
          "fingerprints" => ["host-fp"]
        },
        private_key
      )

    path = write_license_document(put_in(document, ["payload", "serverName"], "tampered"))

    status =
      License.status(
        path: path,
        required: true,
        fingerprint: "host-fp",
        now: @now,
        public_key: public_key
      )

    assert status.status == "invalid"
    assert status.valid == false
    assert status.error.reason == "invalid_signature"
    assert status.license == %{trusted: false}
  end

  test "startup check is no-op without required license or license file" do
    old_required = System.get_env("SESAME_DVR_LICENSE_REQUIRED")
    old_path = System.get_env("SESAME_DVR_LICENSE_PATH")

    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_license_#{System.unique_integer([:positive])}.json"
      )

    System.put_env("SESAME_DVR_LICENSE_REQUIRED", "false")
    System.put_env("SESAME_DVR_LICENSE_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_LICENSE_REQUIRED", old_required)
      restore_env("SESAME_DVR_LICENSE_PATH", old_path)
    end)

    assert :ok = License.check_startup!()
  end

  test "protected runtime metadata forces required license even when disabled" do
    old_required = System.get_env("SESAME_DVR_LICENSE_REQUIRED")
    old_required_config = Application.get_env(:sesame_dvr, :license_required)

    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_protected_license_#{System.unique_integer([:positive])}.json"
      )

    System.put_env("SESAME_DVR_LICENSE_REQUIRED", "false")
    Application.put_env(:sesame_dvr, :license_required, false)

    on_exit(fn ->
      restore_env("SESAME_DVR_LICENSE_REQUIRED", old_required)
      restore_app_env(:license_required, old_required_config)
    end)

    assert License.required?(version_info: @version_info) == true

    status =
      License.status(
        path: path,
        required: false,
        fingerprint: "host-fp",
        now: @now,
        version_info: @version_info
      )

    assert status.status == "missing"
    assert status.valid == false
    assert status.required == true
    assert status.error.reason == "missing_license"
  end

  defp write_license_document(document) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_license_status_#{System.unique_integer([:positive])}.json"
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

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
  defp restore_app_env(name, nil), do: Application.delete_env(:sesame_dvr, name)
  defp restore_app_env(name, value), do: Application.put_env(:sesame_dvr, name, value)
end
