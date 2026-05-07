defmodule SesameDvr.Ingest.FFmpegNifProducerLicenseTest do
  use ExUnit.Case, async: false

  alias SesameDvr.Config
  alias SesameDvr.Config.Camera
  alias SesameDvr.Ingest.FFmpegNifProducer
  alias SesameDvr.License
  alias SesameDvr.LicenseGuard
  alias SesameDvr.LicenseLease

  @now ~U[2026-04-28 12:00:00Z]
  @version_info %{
    buildId: "build-20260428",
    channel: "bootstrap-customer-specific",
    commitSha: "abcdef1234567890",
    protected: true,
    target: %{os: "linux", arch: "amd64"}
  }

  test "does not start or fallback when ffmpeg_nif license lease is expired after grace" do
    configure_license_guard!(
      ["protected", "ffmpeg_nif"],
      lease_features: ["protected", "ffmpeg_nif"],
      lease_valid_until: "2026-04-28T10:30:00Z",
      grace_period_seconds: 3_600
    )

    config = %Config{dvr_root: System.tmp_dir!(), cameras: []}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    assert FFmpegNifProducer.start(config, camera, DateTime.to_unix(@now)) ==
             {:error, "lease_expired"}
  end

  test "does not start ffmpeg_nif when feature is disabled" do
    configure_license_guard!(["protected", "webrtc"])

    config = %Config{dvr_root: System.tmp_dir!(), cameras: []}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    assert FFmpegNifProducer.start(config, camera, DateTime.to_unix(@now)) ==
             {:error, {:feature_disabled, ["ffmpeg_nif", "ffmpeg_ingest"]}}
  end

  test "enforces maxStreams license limit before starting ffmpeg_nif" do
    configure_license_guard!(["protected", "ffmpeg_nif"], limits: %{"maxStreams" => 0})

    config = %Config{dvr_root: System.tmp_dir!(), cameras: []}
    camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

    assert FFmpegNifProducer.start(config, camera, DateTime.to_unix(@now)) ==
             {:error, :max_streams_exceeded}
  end

  test "protected runtime does not fallback to CLI when native ingest is unavailable" do
    configure_license_guard!(["protected", "ffmpeg_nif"])

    with_protected_version(fn ->
      with_native_available(false, fn ->
        root =
          Path.join(
            System.tmp_dir!(),
            "sms_ingest_protected_no_fallback_#{System.unique_integer([:positive])}"
          )

        on_exit(fn -> File.rm_rf(root) end)

        config = %Config{dvr_root: root, cameras: []}
        camera = %Camera{name: "cam1", source: "rtsp://example.invalid/stream"}

        assert FFmpegNifProducer.start(config, camera, DateTime.to_unix(@now)) ==
                 {:error, :ffmpeg_nif_unavailable}
      end)
    end)
  end

  defp configure_license_guard!(features, opts \\ []) do
    old_state = :sys.get_state(LicenseGuard)
    {private_key, public_key} = rsa_key_pair()

    license_path =
      write_license_document(
        valid_license_document(private_key, features, Keyword.get(opts, :limits, %{}))
      )

    lease_opts =
      case Keyword.fetch(opts, :lease_valid_until) do
        {:ok, valid_until} ->
          lease_path =
            write_license_document(
              valid_lease_document(
                private_key,
                Keyword.get(opts, :lease_features, features),
                valid_until,
                Keyword.get(opts, :lease_limits)
              )
            )

          [
            path: lease_path,
            required: true,
            now: @now,
            version_info: @version_info,
            grace_period_seconds: Keyword.get(opts, :grace_period_seconds, 86_400)
          ]

        :error ->
          [
            path: missing_license_path(),
            required: false,
            now: @now,
            version_info: @version_info
          ]
      end

    :sys.replace_state(LicenseGuard, fn state ->
      %{
        state
        | status_opts: [
            path: license_path,
            required: true,
            fingerprint: "host-fp",
            now: @now,
            public_key: public_key,
            version_info: @version_info
          ],
          lease_opts: lease_opts,
          refresh_interval_ms: 0
      }
    end)

    LicenseGuard.refresh()

    on_exit(fn ->
      :sys.replace_state(LicenseGuard, fn state ->
        %{
          state
          | status_opts: old_state.status_opts,
            lease_opts: old_state.lease_opts,
            refresh_interval_ms: old_state.refresh_interval_ms
        }
      end)

      LicenseGuard.refresh()
    end)
  end

  defp valid_license_document(private_key, features, limits) do
    payload =
      %{
        "schema" => "sesame-dvr-license-v2",
        "licenseId" => "lic-ingest-test",
        "customerId" => "customer-test",
        "serverName" => "ingest-test",
        "fingerprints" => ["host-fp"],
        "issuedAt" => "2026-04-28T00:00:00Z",
        "keyId" => "production-test",
        "features" => features,
        "artifact" => %{"channels" => ["bootstrap-customer-specific"], "protected" => true}
      }

    payload =
      if map_size(limits) == 0 do
        payload
      else
        Map.put(payload, "limits", limits)
      end

    License.build_document(payload, private_key)
  end

  defp valid_lease_document(private_key, features, valid_until, limits) do
    payload =
      %{
        "schema" => LicenseLease.schema(),
        "licenseId" => "lic-ingest-test",
        "fingerprint" => "host-fp",
        "features" => features,
        "issuedAt" => "2026-04-28T11:00:00Z",
        "validUntil" => valid_until,
        "buildChannel" => "bootstrap-customer-specific",
        "keyId" => "production-test"
      }

    payload =
      if is_map(limits) and map_size(limits) > 0 do
        Map.put(payload, "limits", limits)
      else
        payload
      end

    License.build_document(payload, private_key)
  end

  defp write_license_document(document) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_ingest_license_#{System.unique_integer([:positive])}.json"
      )

    File.write!(path, Jason.encode!(document))
    on_exit(fn -> File.rm(path) end)
    path
  end

  defp missing_license_path do
    Path.join(
      System.tmp_dir!(),
      "sms_missing_ingest_lease_#{System.unique_integer([:positive])}.json"
    )
  end

  defp rsa_key_pair do
    private_key = :public_key.generate_key({:rsa, 1024, 65_537})
    public_key = License.public_key_from_private(private_key)
    {private_key, public_key}
  end

  defp with_protected_version(fun) when is_function(fun, 0) do
    path =
      Path.join(
        System.tmp_dir!(),
        "sms_ingest_version_#{System.unique_integer([:positive])}.json"
      )

    old_path = System.get_env("SESAME_DVR_VERSION_INFO_PATH")

    File.write!(
      path,
      Jason.encode!(%{
        "buildId" => "build-protected-test",
        "channel" => "protected",
        "protected" => true
      })
    )

    System.put_env("SESAME_DVR_VERSION_INFO_PATH", path)

    try do
      fun.()
    after
      restore_env("SESAME_DVR_VERSION_INFO_PATH", old_path)
      File.rm(path)
    end
  end

  defp with_native_available(value, fun) when is_boolean(value) and is_function(fun, 0) do
    old_available = Application.get_env(:sesame_dvr, :ffmpeg_ingest_available?)
    Application.put_env(:sesame_dvr, :ffmpeg_ingest_available?, fn -> value end)

    try do
      fun.()
    after
      restore_app_env(:ffmpeg_ingest_available?, old_available)
    end
  end

  defp restore_env(name, nil), do: System.delete_env(name)
  defp restore_env(name, value), do: System.put_env(name, value)
  defp restore_app_env(name, nil), do: Application.delete_env(:sesame_dvr, name)
  defp restore_app_env(name, value), do: Application.put_env(:sesame_dvr, name, value)
end
