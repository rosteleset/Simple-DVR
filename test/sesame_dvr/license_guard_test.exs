defmodule SesameDvr.LicenseGuardTest do
  use ExUnit.Case, async: false

  alias SesameDvr.License
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LicenseLease
  alias SesameDvr.LicenseRenewal
  alias SesameDvr.Native.FFmpegIngest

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
    assert LicenseGuard.require_any_feature(["ptz", "webrtc"], pid) == :ok
    assert LicenseGuard.require_feature("ptz", pid) == {:error, {:feature_disabled, "ptz"}}

    assert LicenseGuard.require_any_feature(["ptz", "audio"], pid) ==
             {:error, {:feature_disabled, ["ptz", "audio"]}}

    assert LicenseGuard.limit("maxStreams", nil, pid) == 4
    assert LicenseGuard.limit(:missing, 9, pid) == 9
    assert LicenseGuard.require_limit_available("maxStreams", 3, pid) == :ok
    assert LicenseGuard.retention_days_limit(pid) == nil

    assert LicenseGuard.require_limit_available("maxStreams", 4, pid) ==
             {:error, :max_streams_exceeded}
  end

  test "parses retentionDays license limit as days" do
    {private_key, public_key} = rsa_key_pair()

    path =
      write_license_document(
        valid_document(private_key, %{
          "limits" => %{"maxStreams" => 4, "retentionDays" => "6h"}
        })
      )

    {:ok, pid} = start_guard(path, public_key, "host-fp")

    assert LicenseGuard.retention_days_limit(pid) == 0.25
  end

  test "denies feature checks when a valid required license omits features" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key, %{"features" => :delete}))
    {:ok, pid} = start_guard(path, public_key, "host-fp")

    assert LicenseGuard.status(pid).effective.valid == true
    assert LicenseGuard.require_feature("webrtc", pid) == {:error, {:feature_disabled, "webrtc"}}
  end

  test "denies feature checks when a valid required license has empty features" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key, %{"features" => []}))
    {:ok, pid} = start_guard(path, public_key, "host-fp")

    assert LicenseGuard.status(pid).effective.valid == true
    assert LicenseGuard.require_feature("webrtc", pid) == {:error, {:feature_disabled, "webrtc"}}
  end

  test "allows feature checks when license is explicitly not required" do
    {_private_key, public_key} = rsa_key_pair()
    path = tmp_json_path("sms_not_required_license_guard")

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        status_opts: [
          required: false,
          version_info: %{@version_info | protected: false}
        ]
      )

    assert LicenseGuard.status(pid).status == "not_required"
    assert LicenseGuard.require_feature("webrtc", pid) == :ok
  end

  test "reports valid signed lease" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    lease_path = write_lease_document(valid_lease_document(private_key))

    {:ok, pid} =
      start_guard(path, public_key, "host-fp", lease_opts: lease_opts(lease_path))

    status = LicenseGuard.status(pid)

    assert status.status == "valid"
    assert status.valid == true
    assert status.effective == %{valid: true, reason: nil, message: nil}
    assert status.lease.status == "valid"
    assert status.lease.valid == true
    assert status.lease.validUntil == "2026-04-28T13:00:00Z"
    assert status.lease.lease.trusted == true
    assert status.lease.lease.licenseIdMatched == true
    assert status.lease.lease.keyIdMatched == true
    assert status.lease.lease.buildChannelMatched == true
  end

  test "verifies offline license and lease through keyring" do
    {_old_private_key, old_public_key} = rsa_key_pair()
    {new_private_key, new_public_key} = rsa_key_pair()

    keyring = [
      %{id: "production-old", public_key: old_public_key},
      %{id: "production-test", public_key: new_public_key}
    ]

    path = write_license_document(valid_document(new_private_key))
    lease_path = write_lease_document(valid_lease_document(new_private_key))

    {:ok, pid} =
      start_guard(path, keyring, "host-fp", lease_opts: lease_opts(lease_path))

    status = LicenseGuard.status(pid)

    assert status.status == "valid"
    assert status.offline.status == "valid"
    assert status.lease.status == "valid"
    assert status.lease.lease.keyId == "production-test"
  end

  test "keeps effective license valid while expired lease is inside grace" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{"validUntil" => "2026-04-28T11:30:00Z"})
      )

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        lease_opts: lease_opts(lease_path, grace_period_seconds: 3_600)
      )

    status = LicenseGuard.status(pid)

    assert status.status == "valid"
    assert status.valid == true
    assert status.effective.valid == true
    assert status.effective.reason == "lease_grace"
    assert status.lease.status == "grace"
    assert status.lease.valid == true
    assert status.lease.error.reason == "lease_grace"
    assert LicenseGuard.require_valid(pid) == :ok
  end

  test "blocks effective license after lease grace expires" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{"validUntil" => "2026-04-28T10:30:00Z"})
      )

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        lease_opts: lease_opts(lease_path, grace_period_seconds: 3_600)
      )

    status = LicenseGuard.status(pid)

    assert status.status == "invalid"
    assert status.valid == false
    assert status.offline.status == "valid"
    assert status.lease.status == "invalid"
    assert status.effective.reason == "lease_expired"
    assert LicenseGuard.require_valid(pid) == {:error, "lease_expired"}
  end

  test "rejects lease with mismatched fingerprint" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(valid_lease_document(private_key, %{"fingerprint" => "other-fp"}))

    {:ok, pid} =
      start_guard(path, public_key, "host-fp", lease_opts: lease_opts(lease_path))

    status = LicenseGuard.status(pid)

    assert status.status == "invalid"
    assert status.offline.status == "valid"
    assert status.lease.status == "invalid"
    assert status.lease.error.reason == "fingerprint_mismatch"
    assert status.effective.reason == "fingerprint_mismatch"
  end

  test "uses valid lease features and limits as runtime override" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{
          "features" => ["protected"],
          "limits" => %{"maxStreams" => 2}
        })
      )

    {:ok, pid} =
      start_guard(path, public_key, "host-fp", lease_opts: lease_opts(lease_path))

    assert LicenseGuard.require_feature("protected", pid) == :ok
    assert LicenseGuard.require_feature("webrtc", pid) == {:error, {:feature_disabled, "webrtc"}}
    assert LicenseGuard.limit("maxStreams", nil, pid) == 2

    if FFmpegIngest.license_api_available?() do
      assert FFmpegIngest.license_require_limit_available("maxStreams", 1) == :ok

      assert FFmpegIngest.license_require_limit_available("maxStreams", 2) ==
               {:error, :max_streams_exceeded}
    end
  end

  test "publishes effective license capabilities to native guard when available" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, pid} = start_guard(path, public_key, "host-fp")

    if FFmpegIngest.license_api_available?() do
      assert LicenseGuard.status(pid).valid == true

      assert %{
               loaded: true,
               valid: true,
               reason: nil,
               licenseId: "lic-test",
               features: ["protected", "webrtc"]
             } = FFmpegIngest.license_status()

      assert %{
               native: %{
                 available: true,
                 license: %{
                   loaded: true,
                   valid: true,
                   reason: nil,
                   licenseId: "lic-test",
                   features: ["protected", "webrtc"]
                 },
                 capabilities: %{ok: true, features: ["protected", "webrtc"], reason: nil}
               }
             } = LicenseGuard.status(pid)

      assert FFmpegIngest.license_require_feature("webrtc") == :ok
      assert FFmpegIngest.license_require_feature("ptz") == {:error, {:feature_disabled, "ptz"}}
      assert FFmpegIngest.license_require_limit_available("maxStreams", 3) == :ok

      assert FFmpegIngest.license_require_limit_available("maxStreams", 4) ==
               {:error, :max_streams_exceeded}
    else
      assert FFmpegIngest.license_status().valid == false
    end
  end

  test "publishes invalid effective license to native guard when available" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    {:ok, _pid} = start_guard(path, public_key, "other-fp")

    if FFmpegIngest.license_api_available?() do
      assert %{loaded: true, valid: false, reason: "fingerprint_mismatch"} =
               FFmpegIngest.license_status()

      assert FFmpegIngest.license_require_feature("webrtc") == {:error, "fingerprint_mismatch"}

      assert FFmpegIngest.segment_index_ranges_from_entries([], 4.0) ==
               {:error, "fingerprint_mismatch"}
    else
      assert FFmpegIngest.license_status().valid == false
    end
  end

  test "native guard blocks protected capabilities when anchor is required and missing" do
    if FFmpegIngest.license_api_available?() and FFmpegIngest.anchor_api_available?() do
      anchor_path = tmp_json_path("sms_native_anchor")
      anchor_body = "native-anchor-test"
      File.write!(anchor_path, anchor_body)
      anchor_sha = :crypto.hash(:sha256, anchor_body) |> Base.encode16(case: :lower)

      on_exit(fn ->
        FFmpegIngest.anchor_clear()
        FFmpegIngest.license_clear()
      end)

      assert :ok = FFmpegIngest.anchor_clear()

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-anchor", features: ["webrtc"]},
                 version: %{anchor: %{required: true}}
               })

      assert %{loaded: true, valid: true, anchorRequired: true} = FFmpegIngest.license_status()
      assert FFmpegIngest.license_require_feature("webrtc") == {:error, "anchor_required"}
      assert FFmpegIngest.license_capabilities() == {:error, "anchor_required"}

      assert FFmpegIngest.anchor_load(anchor_path, String.duplicate("0", 64)) ==
               {:error, "anchor_sha256_mismatch"}

      assert %{loaded: true, valid: false, reason: "anchor_sha256_mismatch"} =
               FFmpegIngest.anchor_status()

      assert :ok = FFmpegIngest.anchor_load(anchor_path, anchor_sha)

      assert %{loaded: true, valid: true, reason: nil, sha256: ^anchor_sha} =
               FFmpegIngest.anchor_status()

      assert FFmpegIngest.license_require_feature("webrtc") == :ok
      assert FFmpegIngest.license_capabilities() == ["webrtc"]
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "native HLS playlist finalizer enforces loaded license capabilities" do
    playlist = "#EXTM3U\n#EXT-X-VERSION:7\n"

    if FFmpegIngest.license_api_available?() do
      on_exit(fn -> FFmpegIngest.license_clear() end)

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-webrtc", features: ["webrtc"]},
                 version: %{anchor: %{required: false}}
               })

      assert FFmpegIngest.hls_playlist_finalize(playlist) ==
               {:error, {:feature_disabled, ["hls_playlist", "archive", "protected"]}}

      entries = [%{segment_uri: "/dvr/cam1/segment.fmp4", duration: 4}]

      assert FFmpegIngest.hls_playlist_build_entries(entries, :vod, 4, 0) ==
               {:error, {:feature_disabled, ["hls_playlist", "archive", "protected"]}}

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-hls", features: ["hls_playlist"]},
                 version: %{anchor: %{required: false}}
               })

      assert FFmpegIngest.hls_playlist_finalize(playlist) == {:ok, playlist}
      assert {:ok, built_playlist} = FFmpegIngest.hls_playlist_build_entries(entries, :vod, 4, 0)
      assert built_playlist =~ "/dvr/cam1/segment.fmp4"
    else
      assert FFmpegIngest.hls_playlist_finalize(playlist) == {:ok, playlist}
    end
  end

  test "native WHEP and MP4 export enforce loaded license capabilities" do
    if FFmpegIngest.license_api_available?() do
      on_exit(fn -> FFmpegIngest.license_clear() end)

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-protected", features: ["protected"]},
                 version: %{anchor: %{required: false}}
               })

      assert FFmpegIngest.webrtc_whep_offer("cam1", "bad-offer") ==
               {:error, "feature_disabled:webrtc_whep,webrtc"}

      assert FFmpegIngest.export_mp4(
               "http://127.0.0.1:1/missing.m3u8",
               Path.join(System.tmp_dir!(), "sms_blocked_export.mp4")
             ) == {:error, {:feature_disabled, ["mp4_export", "archive"]}}
    else
      assert {:error, _reason} = FFmpegIngest.webrtc_whep_offer("cam1", "bad-offer")
    end
  end

  test "native guard loads anchor metadata and pins anchor key sha256" do
    if FFmpegIngest.anchor_api_available?() and System.find_executable("cargo") do
      FFmpegIngest.license_clear()

      on_exit(fn ->
        FFmpegIngest.anchor_clear()
        FFmpegIngest.license_clear()
      end)

      secret_hex = "0123456789abcdef0123456789abcdef"
      anchor_key_sha = secret_hex |> decode_hex!() |> sha256_hex()

      out_dir =
        Path.join(System.tmp_dir!(), "sms_license_anchor_#{System.unique_integer([:positive])}")

      on_exit(fn -> File.rm_rf(out_dir) end)

      {output, 0} =
        System.cmd(
          Path.expand("../../scripts/build-license-anchor.sh", __DIR__),
          [
            "--fingerprint-sha256",
            String.duplicate("a", 64),
            "--activation-id",
            "act-test",
            "--license-id",
            "lic-test",
            "--build-id",
            "build-test",
            "--build-channel",
            "protected",
            "--policy-id",
            "policy-test",
            "--secret-hex",
            secret_hex,
            "--out-dir",
            out_dir
          ],
          stderr_to_stdout: true
        )

      anchor_path = output |> String.split("\n", trim: true) |> List.last()
      anchor_sha = File.read!(anchor_path) |> sha256_hex()

      assert FFmpegIngest.anchor_load(anchor_path, anchor_sha, String.duplicate("0", 64)) ==
               {:error, "anchor_key_sha256_mismatch"}

      assert :ok = FFmpegIngest.anchor_load(anchor_path, anchor_sha, anchor_key_sha)

      assert %{
               loaded: true,
               valid: true,
               reason: nil,
               sha256: ^anchor_sha,
               abiVersion: 1,
               handshake: "hmac-sha256-v1",
               anchorKeySha256: ^anchor_key_sha,
               policyId: "policy-test",
               developmentKey: false,
               initOk: true,
               initPlanKey: init_plan_key,
               handshakeOk: true,
               handshakeChallengeSha256: handshake_challenge_sha,
               handshakeResponseSha256: handshake_response_sha,
               functions: %{anchorChallengeResponse: true, anchorInit: true}
             } = FFmpegIngest.anchor_status()

      assert byte_size(init_plan_key) == 64
      assert byte_size(handshake_challenge_sha) == 64
      assert byte_size(handshake_response_sha) == 64

      assert :ok = FFmpegIngest.anchor_refresh_handshake()

      assert %{loaded: true, valid: true, handshakeOk: true} = FFmpegIngest.anchor_status()
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "license guard loads configured anchor into native runtime" do
    if FFmpegIngest.anchor_api_available?() and System.find_executable("cargo") do
      on_exit(fn -> FFmpegIngest.anchor_clear() end)

      {private_key, public_key} = rsa_key_pair()
      license_path = write_license_document(valid_document(private_key))
      secret_hex = "fedcba9876543210fedcba9876543210"
      anchor_key_sha = secret_hex |> decode_hex!() |> sha256_hex()
      fingerprint_sha = sha256_hex("host-fp")

      out_dir =
        Path.join(
          System.tmp_dir!(),
          "sms_license_guard_anchor_#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(out_dir) end)

      {output, 0} =
        System.cmd(
          Path.expand("../../scripts/build-license-anchor.sh", __DIR__),
          [
            "--fingerprint-sha256",
            fingerprint_sha,
            "--activation-id",
            "act-test",
            "--license-id",
            "lic-test",
            "--build-id",
            Map.fetch!(@version_info, :buildId),
            "--build-channel",
            Map.fetch!(@version_info, :channel),
            "--secret-hex",
            secret_hex,
            "--out-dir",
            out_dir
          ],
          stderr_to_stdout: true
        )

      anchor_path = output |> String.split("\n", trim: true) |> List.last()
      anchor_sha = File.read!(anchor_path) |> sha256_hex()
      metadata_path = tmp_json_path("sms_license_guard_anchor_metadata")

      File.write!(
        metadata_path,
        Jason.encode!(%{
          "anchorId" => "anc-test",
          "artifactStatus" => "ready",
          "sha256" => anchor_sha,
          "anchorKeySha256" => anchor_key_sha,
          "abiVersion" => 1
        })
      )

      {:ok, pid} =
        start_guard(license_path, public_key, "host-fp",
          anchor_opts: [path: anchor_path, metadata_path: metadata_path]
        )

      status = LicenseGuard.status(pid)

      assert %{
               configured: true,
               loaded: true,
               valid: true,
               reason: nil,
               sha256: ^anchor_sha,
               abiVersion: 1,
               anchorKeySha256: ^anchor_key_sha,
               fingerprintSha256: ^fingerprint_sha,
               expectedSha256: ^anchor_sha,
               expectedAnchorKeySha256: ^anchor_key_sha,
               expectedAbiVersion: "1",
               anchorId: "anc-test",
               initOk: true,
               initPlanKey: init_plan_key,
               initJson: init_json,
               handshakeOk: true,
               handshakeResponseSha256: handshake_response_sha
             } = status.anchor

      assert byte_size(init_plan_key) == 64
      assert init_json =~ "sesame-dvr-license-anchor-init-v1"
      assert byte_size(handshake_response_sha) == 64

      assert %{
               loaded: true,
               valid: true,
               anchorKeySha256: ^anchor_key_sha,
               initOk: true,
               handshakeOk: true,
               functions: %{anchorChallengeResponse: true, anchorInit: true}
             } =
               FFmpegIngest.anchor_status()

      refreshed = LicenseGuard.refresh(pid)
      assert refreshed.anchor.loaded == true
      assert refreshed.anchor.valid == true
      assert refreshed.anchor.handshakeOk == true
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "native guard rejects anchor built for a different fingerprint" do
    if FFmpegIngest.anchor_api_available?() and System.find_executable("cargo") do
      on_exit(fn -> FFmpegIngest.anchor_clear() end)

      {private_key, public_key} = rsa_key_pair()
      license_path = write_license_document(valid_document(private_key))
      secret_hex = "102030405060708090a0b0c0d0e0f000"
      anchor_key_sha = secret_hex |> decode_hex!() |> sha256_hex()

      out_dir =
        Path.join(
          System.tmp_dir!(),
          "sms_license_guard_anchor_mismatch_#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(out_dir) end)

      {output, 0} =
        System.cmd(
          Path.expand("../../scripts/build-license-anchor.sh", __DIR__),
          [
            "--fingerprint-sha256",
            String.duplicate("d", 64),
            "--activation-id",
            "act-test",
            "--license-id",
            "lic-test",
            "--build-id",
            Map.fetch!(@version_info, :buildId),
            "--build-channel",
            Map.fetch!(@version_info, :channel),
            "--secret-hex",
            secret_hex,
            "--out-dir",
            out_dir
          ],
          stderr_to_stdout: true
        )

      anchor_path = output |> String.split("\n", trim: true) |> List.last()
      anchor_sha = File.read!(anchor_path) |> sha256_hex()
      metadata_path = tmp_json_path("sms_license_guard_anchor_mismatch_metadata")

      File.write!(
        metadata_path,
        Jason.encode!(%{
          "anchorId" => "anc-mismatch",
          "artifactStatus" => "ready",
          "sha256" => anchor_sha,
          "anchorKeySha256" => anchor_key_sha,
          "abiVersion" => 1
        })
      )

      {:ok, pid} =
        start_guard(license_path, public_key, "host-fp",
          anchor_opts: [path: anchor_path, metadata_path: metadata_path]
        )

      status = LicenseGuard.status(pid)

      assert status.anchor.valid == false
      assert status.anchor.reason == "anchor_fingerprint_mismatch"
      assert FFmpegIngest.anchor_status().reason == "anchor_fingerprint_mismatch"
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "protected SegmentIndex range path uses loaded functional anchor boundary" do
    if FFmpegIngest.license_api_available?() and FFmpegIngest.anchor_api_available?() and
         System.find_executable("cargo") do
      on_exit(fn ->
        FFmpegIngest.anchor_clear()
        FFmpegIngest.license_clear()
      end)

      secret_hex = "00112233445566778899aabbccddeeff"
      anchor_key_sha = secret_hex |> decode_hex!() |> sha256_hex()

      out_dir =
        Path.join(
          System.tmp_dir!(),
          "sms_segment_index_anchor_#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(out_dir) end)

      {output, 0} =
        System.cmd(
          Path.expand("../../scripts/build-license-anchor.sh", __DIR__),
          [
            "--fingerprint-sha256",
            String.duplicate("c", 64),
            "--activation-id",
            "act-test",
            "--license-id",
            "lic-test",
            "--build-id",
            "build-test",
            "--build-channel",
            "protected",
            "--secret-hex",
            secret_hex,
            "--out-dir",
            out_dir
          ],
          stderr_to_stdout: true
        )

      anchor_path = output |> String.split("\n", trim: true) |> List.last()
      anchor_sha = File.read!(anchor_path) |> sha256_hex()
      entries = [%{unix: 0}, %{unix: 10}, %{unix: 20}, %{unix: 30}]

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-test", features: ["protected"]},
                 version: %{anchor: %{required: true}}
               })

      assert FFmpegIngest.segment_index_ranges_from_entries(entries, 4.0) ==
               {:error, "anchor_required"}

      playlist = "#EXTM3U\n#EXT-X-VERSION:7\n"
      assert FFmpegIngest.hls_playlist_finalize(playlist) == {:error, "anchor_required"}

      assert :ok = FFmpegIngest.anchor_load(anchor_path, anchor_sha, anchor_key_sha)

      assert %{
               loaded: true,
               valid: true,
               functions: %{
                 segmentIndexRangeBoundary: true,
                 segmentIndexRangeBatchBoundary: true,
                 hlsPlaylistFinalize: true,
                 anchorChallengeResponse: true,
                 anchorInit: true,
                 anchorCapabilities: true
               },
               initOk: true,
               initPlanKey: init_plan_key,
               handshakeOk: true,
               capabilitiesJson: capabilities_json
             } = FFmpegIngest.anchor_status()

      assert byte_size(init_plan_key) == 64
      assert capabilities_json =~ "sesame-dvr-license-anchor-capabilities-v1"

      assert FFmpegIngest.segment_index_ranges_from_entries(entries, 4.0) ==
               {:ok, [%{from: 0, duration: 40}]}

      assert {:ok, finalized_playlist} = FFmpegIngest.hls_playlist_finalize(playlist)
      assert String.starts_with?(finalized_playlist, playlist)
      assert finalized_playlist =~ "# sesame-dvr-anchor:"
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "stub anchor without functional algorithms breaks guarded native compatibility paths" do
    if FFmpegIngest.license_api_available?() and FFmpegIngest.anchor_api_available?() and
         host_rustc_path() do
      on_exit(fn ->
        FFmpegIngest.anchor_clear()
        FFmpegIngest.license_clear()
      end)

      anchor_key_sha = sha256_hex("stub-anchor-key")

      metadata_json =
        Jason.encode!(%{
          schema: "sesame-dvr-license-anchor-v1",
          abiVersion: 1,
          handshake: "stub-sha256-v1",
          anchorKeySha256: anchor_key_sha,
          licenseId: "lic-test"
        })

      out_dir =
        Path.join(
          System.tmp_dir!(),
          "sms_stub_anchor_#{System.unique_integer([:positive])}"
        )

      on_exit(fn -> File.rm_rf(out_dir) end)

      {anchor_path, anchor_sha} = build_stub_anchor!(out_dir, metadata_json)

      assert :ok =
               FFmpegIngest.license_load(%{
                 effective: %{valid: true},
                 license: %{licenseId: "lic-test", features: ["protected"]},
                 version: %{anchor: %{required: true}}
               })

      assert :ok = FFmpegIngest.anchor_load(anchor_path, anchor_sha, anchor_key_sha)

      assert %{
               loaded: true,
               valid: true,
               functions: %{
                 anchorChallengeResponse: true,
                 segmentIndexRangeBatchBoundary: false,
                 segmentIndexNormalizeEntriesBatch: false,
                 hlsPlaylistFinalize: false
               }
             } = FFmpegIngest.anchor_status()

      entries = [%{unix: 0}, %{unix: 10}]

      assert FFmpegIngest.segment_index_ranges_from_entries(entries, 4.0) ==
               {:error,
                "anchor_missing_symbol:sesame_anchor_segment_index_normalize_entry_durations_us"}

      assert FFmpegIngest.hls_playlist_finalize("#EXTM3U\n#EXT-X-VERSION:7\n") ==
               {:error, "anchor_missing_symbol:sesame_anchor_hls_playlist_tag_write"}
    else
      assert FFmpegIngest.anchor_status().valid == false
    end
  end

  test "native guard rejects tampered signed license payload" do
    {private_key, public_key} = rsa_key_pair()

    tampered =
      private_key
      |> valid_document()
      |> put_in(["payload", "features"], ["protected", "webrtc", "ptz"])

    path = write_license_document(tampered)

    if FFmpegIngest.license_api_available?() do
      on_exit(fn -> FFmpegIngest.license_clear() end)

      assert :ok =
               FFmpegIngest.license_load(
                 %{
                   required: true,
                   configured: true,
                   path: path,
                   checkedAt: DateTime.to_iso8601(@now),
                   fingerprint: "host-fp",
                   effective: %{valid: true},
                   license: %{licenseId: "lic-test", features: ["protected", "webrtc", "ptz"]},
                   lease: %{required: false, status: "not_configured", valid: nil}
                 },
                 status_opts: [
                   path: path,
                   required: true,
                   fingerprint: "host-fp",
                   now: @now,
                   public_key: public_key,
                   version_info: @version_info
                 ],
                 lease_opts: [required: false, now: @now, version_info: @version_info]
               )

      assert %{loaded: true, valid: false, reason: "invalid_signature"} =
               FFmpegIngest.license_status()

      assert FFmpegIngest.license_require_feature("webrtc") == {:error, "invalid_signature"}
    else
      assert FFmpegIngest.license_status().valid == false
    end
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

  test "runs blocked runtime handler when effective license transitions invalid" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    parent = self()

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        refresh_interval_ms: 0,
        blocked_runtime: fn status ->
          send(parent, {:license_blocked, status.effective.reason})
        end
      )

    assert LicenseGuard.status(pid).effective.valid == true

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

    assert status.effective.valid == false
    assert status.effective.reason == "fingerprint_mismatch"
    assert_receive {:license_blocked, "fingerprint_mismatch"}, 1_000

    LicenseGuard.refresh(pid)
    refute_receive {:license_blocked, _reason}, 100
  end

  test "does not run blocked runtime handler while lease grace keeps license effective" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{"validUntil" => "2026-04-28T11:30:00Z"})
      )

    parent = self()

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        refresh_interval_ms: 0,
        lease_opts: lease_opts(lease_path, grace_period_seconds: 3_600),
        blocked_runtime: fn status ->
          send(parent, {:license_blocked, status.effective.reason})
        end
      )

    status = LicenseGuard.status(pid)

    assert status.effective.valid == true
    assert status.effective.reason == "lease_grace"
    refute_receive {:license_blocked, _reason}, 100
  end

  test "renews lease online and stores server renewal interval" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    lease_path = tmp_json_path("sms_license_renewed_lease")
    state_path = tmp_json_path("sms_license_renewal_state")

    http_client = fn url, request, _opts ->
      assert url == "https://license.example.test/v1/lease/renew"
      assert request["licenseId"] == "lic-test"
      assert request["fingerprint"] == "host-fp"
      assert request["buildChannel"] == "bootstrap-customer-specific"
      assert request["buildId"] == "build-20260428"
      assert request["telemetry"]["schema"] == "sesame-dvr-runtime-telemetry-v1"
      assert request["telemetry"]["streams"]["total"] == 4

      lease =
        valid_lease_document(private_key, %{
          "issuedAt" => "2026-04-28T12:00:00Z",
          "validUntil" => "2026-04-29T12:00:00Z"
        })

      {:ok,
       %{
         "ok" => true,
         "lease" => lease,
         "renewalIntervalSeconds" => 900
       }}
    end

    {:ok, pid} =
      start_guard(path, public_key, "host-fp",
        lease_opts: lease_opts(lease_path),
        renewal_opts: [
          renew_url: "https://license.example.test/v1/lease/renew",
          state_path: state_path,
          http_client: http_client,
          telemetry_payload: %{
            "schema" => "sesame-dvr-runtime-telemetry-v1",
            "streams" => %{"total" => 4}
          }
        ]
      )

    status = LicenseGuard.status(pid)

    assert status.status == "valid"
    assert status.lease.status == "valid"
    assert status.lease.validUntil == "2026-04-29T12:00:00Z"
    assert status.renewal.status == "ok"
    assert status.renewal.renewalIntervalSeconds == 900

    state = File.read!(state_path) |> Jason.decode!()
    assert state["renewalIntervalSeconds"] == 900
    assert state["nextAttemptAt"] == "2026-04-28T12:15:00Z"
  end

  test "tries reserve renewal URL after primary transport error" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    lease_path = tmp_json_path("sms_license_renewed_lease")
    state_path = tmp_json_path("sms_license_renewal_state")
    parent = self()

    http_client = fn url, _request, _opts ->
      send(parent, {:renewal_url, url})

      if url == "https://license.sesameware.com/sesame-dvr-license/v1/lease/renew" do
        {:error, {:http_error, :timeout}}
      else
        lease =
          valid_lease_document(private_key, %{
            "issuedAt" => "2026-04-28T12:00:00Z",
            "validUntil" => "2026-04-29T12:00:00Z"
          })

        {:ok,
         %{
           "ok" => true,
           "lease" => lease,
           "renewalIntervalSeconds" => 900
         }}
      end
    end

    assert LicenseRenewal.renew_now(
             [
               path: path,
               required: true,
               fingerprint: "host-fp",
               now: @now,
               public_key: public_key,
               version_info: @version_info
             ],
             lease_opts(lease_path),
             server_urls: [
               "https://license.sesameware.com/sesame-dvr-license",
               "https://license-2.sesameware.com/sesame-dvr-license"
             ],
             state_path: state_path,
             http_client: http_client,
             telemetry_payload: %{}
           ) == {
             :ok,
             %{
               "status" => "ok",
               "url" => "https://license-2.sesameware.com/sesame-dvr-license/v1/lease/renew",
               "lastAttemptAt" => "2026-04-28T12:00:00Z",
               "lastSuccessAt" => "2026-04-28T12:00:00Z",
               "nextAttemptAt" => "2026-04-28T12:15:00Z",
               "leaseValidUntil" => "2026-04-29T12:00:00Z",
               "renewalIntervalSeconds" => 900,
               "failureCount" => 0,
               "lastErrorAt" => nil,
               "lastError" => nil
             }
           }

    assert_receive {:renewal_url,
                    "https://license.sesameware.com/sesame-dvr-license/v1/lease/renew"}

    assert_receive {:renewal_url,
                    "https://license-2.sesameware.com/sesame-dvr-license/v1/lease/renew"}
  end

  test "renews expired offline license when server returns replacement license" do
    {private_key, public_key} = rsa_key_pair()

    path =
      write_license_document(
        valid_document(private_key, %{
          "customerId" => "trial",
          "expiresAt" => "2026-04-27T00:00:00Z",
          "limits" => %{"maxStreams" => 4}
        })
      )

    replacement =
      valid_document(private_key, %{
        "customerId" => "customer-acme",
        "expiresAt" => "2031-01-01T00:00:00Z",
        "features" => ["protected", "webrtc", "onvif"],
        "limits" => %{"maxStreams" => 64, "retentionDays" => 365}
      })

    lease =
      valid_lease_document(private_key, %{
        "features" => ["protected", "webrtc", "onvif"],
        "limits" => %{"maxStreams" => 64, "retentionDays" => 365},
        "issuedAt" => "2026-04-28T12:00:00Z",
        "validUntil" => "2026-04-29T12:00:00Z"
      })

    lease_path = tmp_json_path("sms_license_replacement_lease")
    state_path = tmp_json_path("sms_license_replacement_state")
    parent = self()

    http_client = fn url, request, _opts ->
      send(parent, {:renewal_request, url, request})

      {:ok,
       %{
         "ok" => true,
         "lease" => lease,
         "replacementLicense" => replacement,
         "renewalIntervalSeconds" => 900
       }}
    end

    assert {:ok, %{"status" => "ok", "leaseValidUntil" => "2026-04-29T12:00:00Z"}} =
             LicenseRenewal.renew_now(
               [
                 path: path,
                 required: true,
                 fingerprint: "host-fp",
                 now: @now,
                 public_key: public_key,
                 version_info: @version_info
               ],
               lease_opts(lease_path),
               renew_url: "https://license.example.test/v1/lease/renew",
               state_path: state_path,
               http_client: http_client,
               telemetry_payload: %{}
             )

    assert_receive {:renewal_request, "https://license.example.test/v1/lease/renew",
                    %{
                      "licenseId" => "lic-test",
                      "fingerprint" => "host-fp",
                      "buildChannel" => "bootstrap-customer-specific"
                    }}

    installed = File.read!(path) |> Jason.decode!()
    assert installed["payload"]["customerId"] == "customer-acme"
    assert installed["payload"]["expiresAt"] == "2031-01-01T00:00:00Z"
    assert installed["payload"]["limits"] == %{"maxStreams" => 64, "retentionDays" => 365}

    status =
      License.status(
        path: path,
        required: true,
        fingerprint: "host-fp",
        now: @now,
        public_key: public_key,
        version_info: @version_info
      )

    assert status.valid == true
    assert status.license.customerId == "customer-acme"
  end

  test "does not try reserve renewal URL after non-retryable primary rejection" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))
    lease_path = tmp_json_path("sms_license_renewed_lease")
    state_path = tmp_json_path("sms_license_renewal_state")
    parent = self()

    http_client = fn url, _request, _opts ->
      send(parent, {:renewal_url, url})
      {:error, {:http_status, 403, %{"error" => "license_revoked"}}}
    end

    assert LicenseRenewal.renew_now(
             [
               path: path,
               required: true,
               fingerprint: "host-fp",
               now: @now,
               public_key: public_key,
               version_info: @version_info
             ],
             lease_opts(lease_path),
             renew_urls: [
               "https://license.sesameware.com/sesame-dvr-license/v1/lease/renew",
               "https://license-2.sesameware.com/sesame-dvr-license/v1/lease/renew"
             ],
             state_path: state_path,
             http_client: http_client,
             telemetry_payload: %{}
           ) == {:error, {:http_status, 403, %{"error" => "license_revoked"}}}

    assert_receive {:renewal_url,
                    "https://license.sesameware.com/sesame-dvr-license/v1/lease/renew"}

    refute_receive {:renewal_url,
                    "https://license-2.sesameware.com/sesame-dvr-license/v1/lease/renew"},
                   100

    state = File.read!(state_path) |> Jason.decode!()
    assert state["status"] == "error"
    assert state["url"] == "https://license.sesameware.com/sesame-dvr-license/v1/lease/renew"
    assert state["lastError"]["httpStatus"] == 403
    assert state["lastError"]["retryable"] == false
  end

  test "honors renewal interval previously returned by server" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{
          "issuedAt" => "2026-04-28T12:00:00Z",
          "validUntil" => "2026-04-30T12:00:00Z"
        })
      )

    state_path =
      write_renewal_state(%{
        "status" => "ok",
        "lastAttemptAt" => "2026-04-28T12:00:00Z",
        "lastSuccessAt" => "2026-04-28T12:00:00Z",
        "renewalIntervalSeconds" => 86_400
      })

    http_client = fn _url, _request, _opts ->
      flunk("renewal should stay throttled until the server-provided interval passes")
    end

    assert LicenseRenewal.maybe_renew(
             [
               path: path,
               required: true,
               fingerprint: "host-fp",
               now: ~U[2026-04-28 19:00:00Z],
               public_key: public_key,
               version_info: @version_info
             ],
             [
               path: lease_path,
               required: true,
               now: ~U[2026-04-28 19:00:00Z],
               version_info: @version_info
             ],
             renew_url: "https://license.example.test/v1/lease/renew",
             state_path: state_path,
             http_client: http_client
           ) == {:ok, :throttled}
  end

  test "keeps last successful lease metadata after transient renewal error" do
    {private_key, public_key} = rsa_key_pair()
    path = write_license_document(valid_document(private_key))

    lease_path =
      write_lease_document(
        valid_lease_document(private_key, %{
          "issuedAt" => "2026-04-28T12:00:00Z",
          "validUntil" => "2026-04-30T12:00:00Z"
        })
      )

    state_path =
      write_renewal_state(%{
        "status" => "ok",
        "lastAttemptAt" => "2026-04-28T12:00:00Z",
        "lastSuccessAt" => "2026-04-28T12:00:00Z",
        "leaseValidUntil" => "2026-04-30T12:00:00Z",
        "renewalIntervalSeconds" => 900
      })

    http_client = fn _url, _request, _opts -> {:error, {:http_error, :timeout}} end

    assert LicenseRenewal.maybe_renew(
             [
               path: path,
               required: true,
               fingerprint: "host-fp",
               now: ~U[2026-04-28 12:30:00Z],
               public_key: public_key,
               version_info: @version_info
             ],
             [
               path: lease_path,
               required: true,
               now: ~U[2026-04-28 12:30:00Z],
               version_info: @version_info
             ],
             renew_url: "https://license.example.test/v1/lease/renew",
             state_path: state_path,
             http_client: http_client
           ) == {:error, {:http_error, :timeout}}

    state = File.read!(state_path) |> Jason.decode!()
    assert state["status"] == "error"
    assert state["lastSuccessAt"] == "2026-04-28T12:00:00Z"
    assert state["leaseValidUntil"] == "2026-04-30T12:00:00Z"
    assert state["nextAttemptAt"] == "2026-04-28T12:45:00Z"
    assert state["failureCount"] == 1
    assert state["lastErrorAt"] == "2026-04-28T12:30:00Z"
    assert state["lastError"]["reason"] == "http_error"
    assert state["lastError"]["retryable"] == true

    status = LicenseRenewal.status(state_path: state_path)
    assert status.status == "error"
    assert status.lastSuccessAt == "2026-04-28T12:00:00Z"
    assert status.leaseValidUntil == "2026-04-30T12:00:00Z"
    assert status.failureCount == 1
    assert status.lastError["reason"] == "http_error"
  end

  defp start_guard(path, public_key, fingerprint, opts \\ []) do
    {status_opts, opts} = Keyword.pop(opts, :status_opts, [])

    on_exit(fn ->
      if Process.whereis(LicenseGuard) do
        LicenseGuard.refresh()
      else
        FFmpegIngest.license_clear()
      end
    end)

    LicenseGuard.start_link(
      [
        name: nil,
        status_opts:
          Keyword.merge(
            [
              path: path,
              required: true,
              fingerprint: fingerprint,
              now: @now,
              public_key: public_key,
              version_info: @version_info
            ],
            status_opts
          )
      ] ++ opts
    )
  end

  defp valid_document(private_key, overrides \\ %{}) do
    License.build_document(
      apply_payload_overrides(
        %{
          "schema" => "sesame-dvr-license-v2",
          "licenseId" => "lic-test",
          "customerId" => "customer-test",
          "serverName" => "test-server",
          "fingerprints" => ["host-fp"],
          "issuedAt" => "2026-04-28T00:00:00Z",
          "keyId" => "production-test",
          "features" => ["protected", "webrtc"],
          "limits" => %{"maxStreams" => 4},
          "artifact" => %{
            "channels" => ["bootstrap-customer-specific"],
            "protected" => true,
            "target" => %{"os" => "linux", "arch" => "amd64"}
          }
        },
        overrides
      ),
      private_key
    )
  end

  defp apply_payload_overrides(payload, overrides) do
    Enum.reduce(overrides, payload, fn
      {key, :delete}, payload -> Map.delete(payload, key)
      {key, value}, payload -> Map.put(payload, key, value)
    end)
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

  defp write_lease_document(document) do
    path = tmp_json_path("sms_license_lease")

    File.write!(path, Jason.encode!(document))
    path
  end

  defp write_renewal_state(state) do
    path = tmp_json_path("sms_license_renewal_state")
    File.write!(path, Jason.encode!(state))
    path
  end

  defp tmp_json_path(prefix) do
    path =
      Path.join(
        System.tmp_dir!(),
        "#{prefix}_#{System.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(path) end)
    path
  end

  defp decode_hex!(value), do: Base.decode16!(value, case: :mixed)

  defp sha256_hex(value), do: :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)

  defp build_stub_anchor!(out_dir, metadata_json) do
    File.mkdir_p!(out_dir)
    source_path = Path.join(out_dir, "stub_anchor.rs")
    anchor_path = Path.join(out_dir, "license_anchor_stub.so")

    File.write!(
      source_path,
      """
      use std::fmt::Write;
      use std::ptr;
      use std::slice;

      const METADATA: &str = r###"#{metadata_json}"###;

      #[no_mangle]
      pub extern "C" fn sesame_anchor_abi_version() -> u32 {
          1
      }

      #[no_mangle]
      pub unsafe extern "C" fn sesame_anchor_metadata_json_write(
          out: *mut u8,
          capacity: usize,
      ) -> usize {
          write_bytes(METADATA.as_bytes(), out, capacity)
      }

      #[no_mangle]
      pub unsafe extern "C" fn sesame_anchor_challenge_response_write(
          challenge_ptr: *const u8,
          challenge_len: usize,
          out: *mut u8,
          capacity: usize,
      ) -> usize {
          let challenge = if challenge_ptr.is_null() || challenge_len == 0 {
              &[]
          } else {
              slice::from_raw_parts(challenge_ptr, challenge_len)
          };

          let mut response = String::with_capacity(64);

          for seed in 0..4_u64 {
              let mut hash = 0xcbf29ce484222325_u64 ^ seed;

              for byte in challenge {
                  hash ^= *byte as u64;
                  hash = hash.wrapping_mul(0x100000001b3);
              }

              write!(&mut response, "{:016x}", hash).unwrap();
          }

          write_bytes(response.as_bytes(), out, capacity)
      }

      unsafe fn write_bytes(bytes: &[u8], out: *mut u8, capacity: usize) -> usize {
          if out.is_null() || capacity == 0 {
              return bytes.len();
          }

          if capacity < bytes.len() {
              return 0;
          }

          ptr::copy_nonoverlapping(bytes.as_ptr(), out, bytes.len());
          bytes.len()
      }
      """
    )

    {output, status} =
      System.cmd(
        host_rustc_path(),
        ["--crate-type", "cdylib", "-O", source_path, "-o", anchor_path],
        stderr_to_stdout: true
      )

    assert status == 0, output
    {anchor_path, File.read!(anchor_path) |> sha256_hex()}
  end

  defp host_rustc_path do
    cond do
      darwin_arm64?() and File.exists?("/opt/homebrew/bin/rustc") ->
        "/opt/homebrew/bin/rustc"

      true ->
        System.find_executable("rustc")
    end
  end

  defp darwin_arm64? do
    match?({:unix, :darwin}, :os.type()) and
      match?({"arm64\n", 0}, System.cmd("uname", ["-m"], stderr_to_stdout: true))
  rescue
    _error -> false
  end

  defp valid_lease_document(private_key, overrides \\ %{}) do
    payload =
      %{
        "schema" => LicenseLease.schema(),
        "licenseId" => "lic-test",
        "fingerprint" => "host-fp",
        "features" => ["protected", "webrtc"],
        "limits" => %{"maxStreams" => 4},
        "issuedAt" => "2026-04-28T11:00:00Z",
        "validUntil" => "2026-04-28T13:00:00Z",
        "buildChannel" => "bootstrap-customer-specific",
        "keyId" => "production-test"
      }
      |> Map.merge(overrides)

    License.build_document(payload, private_key)
  end

  defp lease_opts(path, opts \\ []) do
    [
      path: path,
      required: true,
      now: @now,
      version_info: @version_info
    ] ++ opts
  end

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 1024, 65_537})
    public_key = License.public_key_from_private(private_key)
    {private_key, public_key}
  end
end
