defmodule SesameDvr.VersionTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Version

  test "reads generated server version file" do
    path = Path.join(System.tmp_dir!(), "sms_version_#{System.unique_integer([:positive])}.json")
    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "commit" => "abcdef123456",
        "commitSha" => "abcdef1234567890",
        "commitDate" => "2026-04-30T12:34:56Z",
        "branch" => "elexir-membrane",
        "dirty" => false,
        "buildId" => "abcdef123456-20260430123500Z",
        "channel" => "bootstrap-customer-specific",
        "protected" => true,
        "target" => %{
          "os" => "linux",
          "arch" => "amd64",
          "distribution" => "Ubuntu 24.04.4 LTS",
          "otp" => "25.3.2.8+dfsg-1ubuntu4.6",
          "erts" => "13.2.2.5",
          "includeErts" => false
        },
        "runtime" => %{
          "nifName" => "sesame_dvr_native.so",
          "nifSha256" => "abc123sha",
          "nifTarget" => "linux-amd64",
          "nifAbi" => "sesame_dvr_native:v1"
        },
        "anchor" => %{
          "required" => false,
          "requiredId" => "anchor-prod",
          "requiredAbi" => "license_anchor:v1",
          "minVersion" => "2026.05.0",
          "maxVersion" => "2026.09.x"
        },
        "licensePublicKeyId" => "sha256:1234567890abcdef",
        "licensePublicKeyVersion" => "production",
        "licensePublicKeySha256" => "1234567890abcdef1234567890abcdef",
        "generatedAt" => "2026-04-30T12:35:00Z"
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end)

    assert %{
             commit: "abcdef123456",
             commitSha: "abcdef1234567890",
             commitDate: "2026-04-30T12:34:56Z",
             branch: "elexir-membrane",
             dirty: false,
             buildId: "abcdef123456-20260430123500Z",
             channel: "bootstrap-customer-specific",
             protected: true,
             target: %{
               os: "linux",
               arch: "amd64",
               distribution: "Ubuntu 24.04.4 LTS",
               otp: "25.3.2.8+dfsg-1ubuntu4.6",
               erts: "13.2.2.5",
               includeErts: false
             },
             runtime: %{
               nifName: "sesame_dvr_native.so",
               nifSha256: "abc123sha",
               nifTarget: "linux-amd64",
               nifAbi: "sesame_dvr_native:v1"
             },
             anchor: %{
               required: false,
               requiredId: "anchor-prod",
               requiredAbi: "license_anchor:v1",
               minVersion: "2026.05.0",
               maxVersion: "2026.09.x"
             },
             licensePublicKeyId: "sha256:1234567890abcdef",
             licensePublicKeyVersion: "production",
             licensePublicKeySha256: "1234567890abcdef1234567890abcdef",
             generatedAt: "2026-04-30T12:35:00Z",
             source: "file"
           } = Version.info()

    assert Version.protected?() == true
  end

  test "protected? is false without protected runtime metadata" do
    path = Path.join(System.tmp_dir!(), "sms_version_#{System.unique_integer([:positive])}.json")
    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(path, Jason.encode!(%{"buildId" => "dev-build", "protected" => false}))
    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end)

    assert Version.protected?() == false
  end

  test "raises when version info is required but missing" do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_missing_version_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")
    old_required = System.get_env("SESAME_DVR_VERSION_INFO_REQUIRED")

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)
    System.put_env("SESAME_DVR_VERSION_INFO_REQUIRED", "true")

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      restore_env("SESAME_DVR_VERSION_INFO_REQUIRED", old_required)
    end)

    assert_raise RuntimeError, ~r/version info is required.*does not exist/, fn ->
      Version.info()
    end
  end

  test "protected runtime rejects unprotected version metadata" do
    path = Path.join(System.tmp_dir!(), "sms_version_#{System.unique_integer([:positive])}.json")
    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")
    old_protected_runtime = System.get_env("SESAME_DVR_PROTECTED_RUNTIME")

    File.write!(path, Jason.encode!(%{"buildId" => "dev-build", "protected" => false}))
    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)
    System.put_env("SESAME_DVR_PROTECTED_RUNTIME", "true")

    on_exit(fn ->
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      restore_env("SESAME_DVR_PROTECTED_RUNTIME", old_protected_runtime)
      File.rm(path)
    end)

    assert_raise RuntimeError, ~r/protected runtime requires protected version info/, fn ->
      Version.info()
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
end
