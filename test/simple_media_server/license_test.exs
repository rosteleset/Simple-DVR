defmodule SimpleMediaServer.LicenseTest do
  use ExUnit.Case, async: false

  alias SimpleMediaServer.License

  @now ~U[2026-04-28 12:00:00Z]

  test "verifies a signed matching license" do
    {private_key, public_key} = rsa_key_pair()

    payload = %{
      "schema" => "simple-dvr-license-v1",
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
          "schema" => "simple-dvr-license-v1",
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
        %{"schema" => "simple-dvr-license-v1", "fingerprints" => ["host-fp"]},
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
          "schema" => "simple-dvr-license-v1",
          "fingerprints" => ["host-fp"],
          "expiresAt" => "2026-04-27T00:00:00Z"
        },
        private_key
      )

    assert {:error, :expired} = License.verify_document(document, public_key, "host-fp", @now)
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

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 1024, 65_537})
    public_key = License.public_key_from_private(private_key)
    {private_key, public_key}
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
