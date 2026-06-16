defmodule SesameDvr.UpdateCheckerTest do
  use ExUnit.Case, async: false

  alias SesameDvr.HotPatch
  alias SesameDvr.UpdateChecker

  @os_release %{
    "ID" => "ubuntu",
    "VERSION_ID" => "24.04",
    "PRETTY_NAME" => "Ubuntu 24.04 LTS"
  }

  @current_version %{
    buildId: "build-current",
    commit: "abc123",
    commitSha: "abc123456",
    channel: "protected",
    protected: true,
    target: %{os: "linux", arch: "amd64", distribution: "Ubuntu 24.04 LTS"}
  }

  setup do
    HotPatch.reset_for_test()

    on_exit(fn ->
      HotPatch.reset_for_test()
    end)

    :ok
  end

  test "reports current when latest matching artifact has same build id" do
    status =
      UpdateChecker.status(
        index: index("build-current"),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version,
        index_url: "https://example.test/index.json"
      )

    assert status.status == "current"
    assert status.available == false
    assert status.current.buildId == "build-current"
    assert status.latest.buildId == "build-current"
    assert status.latest.artifactJsonUrl == "https://example.test/build-current/artifact.json"

    assert status.host == %{
             os: "ubuntu",
             version: "24.04",
             prettyName: "Ubuntu 24.04 LTS",
             arch: "amd64"
           }
  end

  test "reports current when matching artifact has same source commit and newer build id" do
    status =
      UpdateChecker.status(
        index: index("build-new"),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.status == "current"
    assert status.available == false
    assert status.latest.buildId == "build-new"
    assert status.latest.sourceCommit == "abc123456"
  end

  test "reports available when matching artifact has a newer source commit" do
    status =
      UpdateChecker.status(
        index: index([artifact("build-new", source_commit: "def789")]),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.status == "available"
    assert status.available == true
    assert status.latest.buildId == "build-new"
    assert status.latest.sourceCommit == "def789"
  end

  test "selects chained hot patch from effective applied build id" do
    :persistent_term.put(
      {HotPatch, :status},
      %{
        status: "applied",
        fromBuildId: "build-current",
        toBuildId: "build-next",
        commitSha: "def789def789"
      }
    )

    status =
      UpdateChecker.status(
        index:
          index_with_patches(
            [artifact("build-latest", source_commit: "fedcba")],
            [hot_patch("build-next", "build-latest", source_commit: "fedcba")]
          ),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.current.buildId == "build-next"
    assert status.current.commitSha == "def789def789"
    assert status.hotPatch.fromBuildId == "build-next"
    assert status.hotPatch.toBuildId == "build-latest"
    assert status.hotPatch.sourceCommit == "fedcba"
  end

  test "selects newest hot patch when several patches match effective build id" do
    :persistent_term.put(
      {HotPatch, :status},
      %{
        status: "applied",
        fromBuildId: "build-current",
        toBuildId: "build-next",
        commitSha: "def789def789"
      }
    )

    status =
      UpdateChecker.status(
        index:
          index_with_patches(
            [artifact("build-latest", source_commit: "fedcba")],
            [
              hot_patch("build-next", "build-mid",
                source_commit: "111111",
                source_commit_date: "2026-06-15T10:00:00Z"
              ),
              hot_patch("build-next", "build-latest",
                source_commit: "222222",
                source_commit_date: "2026-06-15T11:00:00Z"
              )
            ]
          ),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.hotPatch.fromBuildId == "build-next"
    assert status.hotPatch.toBuildId == "build-latest"
    assert status.hotPatch.sourceCommit == "222222"
  end

  test "returns hot patch chain from current effective build id" do
    status =
      UpdateChecker.status(
        index:
          index_with_patches(
            [artifact("build-c", source_commit: "cccccc")],
            [
              hot_patch("build-current", "build-b",
                source_commit: "bbbbbb",
                source_commit_date: "2026-06-15T10:00:00Z"
              ),
              hot_patch("build-b", "build-c",
                source_commit: "cccccc",
                source_commit_date: "2026-06-15T11:00:00Z"
              )
            ]
          ),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.hotPatch.fromBuildId == "build-current"
    assert status.hotPatch.toBuildId == "build-b"
    assert Enum.map(status.hotPatchChain, & &1.toBuildId) == ["build-b", "build-c"]
  end

  test "defaults to release update channel and hides devel artifacts" do
    status =
      UpdateChecker.status(
        index:
          index([
            artifact("build-devel", update_channel: "devel"),
            artifact("build-current", update_channel: "release")
          ]),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version
      )

    assert status.status == "current"
    assert status.current.allowedUpdateChannels == ["release"]
    assert status.latest.buildId == "build-current"
    assert status.latest.updateChannel == "release"
  end

  test "uses license update channel order to prefer selected devel artifacts" do
    status =
      UpdateChecker.status(
        index:
          index([
            artifact("build-current", update_channel: "release"),
            artifact("build-devel", update_channel: "devel", source_commit: "def789")
          ]),
        os_release: @os_release,
        arch: "amd64",
        version_info: @current_version,
        license_status: %{
          lease: %{
            lease: %{
              artifact: %{
                updateChannels: ["devel", "release"]
              }
            }
          }
        }
      )

    assert status.status == "available"
    assert status.current.allowedUpdateChannels == ["devel", "release"]
    assert status.latest.buildId == "build-devel"
    assert status.latest.updateChannel == "devel"
  end

  test "reports available when same build now requires a missing anchor" do
    status =
      UpdateChecker.status(
        index: index("build-current"),
        os_release: @os_release,
        arch: "amd64",
        version_info: Map.put(@current_version, :anchor, %{required: true}),
        license_status: %{
          anchor: %{
            required: true,
            configured: false,
            loaded: false,
            valid: false,
            reason: "missing_anchor"
          }
        },
        http_get: fn "https://example.test/build-current/artifact.json" ->
          {:ok, %{"runtime" => %{"anchor" => %{"required" => true, "requiredAbi" => "1"}}}}
        end
      )

    assert status.status == "available"
    assert status.available == true
    assert status.availableReason == "anchor_required"
    assert status.current.buildId == "build-current"
    assert status.current.anchor.reason == "missing_anchor"
    assert status.latest.buildId == "build-current"
    assert status.latest.anchor.required == true
  end

  test "reports available when same build has anchor without required functions" do
    status =
      UpdateChecker.status(
        index: index("build-current"),
        os_release: @os_release,
        arch: "amd64",
        version_info: Map.put(@current_version, :anchor, %{required: true}),
        license_status: %{
          anchor: %{
            required: true,
            configured: true,
            loaded: true,
            valid: true,
            functions: %{
              anchorChallengeResponse: true,
              hlsPlaylistFinalize: true,
              ingestTimestampPlan: false
            }
          }
        },
        http_get: fn "https://example.test/build-current/artifact.json" ->
          {:ok, %{"runtime" => %{"anchor" => %{"required" => true, "requiredAbi" => "1"}}}}
        end
      )

    assert status.status == "available"
    assert status.available == true
    assert status.availableReason == "anchor_required"
  end

  test "reports unsupported host when index has no matching artifact" do
    status =
      UpdateChecker.status(
        index: index("build-new"),
        os_release: %{"ID" => "debian", "VERSION_ID" => "12"},
        arch: "arm64",
        version_info: @current_version
      )

    assert status.status == "unsupported_host"
    assert status.available == false
    assert status.error.code == "no_matching_artifact"
    assert "ubuntu 24.04 amd64" in status.error.available
  end

  test "parses os-release key value content" do
    assert %{
             "ID" => "ubuntu",
             "VERSION_ID" => "24.04",
             "PRETTY_NAME" => "Ubuntu 24.04.4 LTS"
           } =
             UpdateChecker.parse_os_release("""
             PRETTY_NAME="Ubuntu 24.04.4 LTS"
             ID=ubuntu
             VERSION_ID="24.04"
             """)
  end

  defp index(build_id) when is_binary(build_id), do: index([artifact(build_id)])

  defp index(artifacts) when is_list(artifacts) do
    %{
      "schema" => "sesame-dvr-protected-artifact-index-v1",
      "artifacts" => artifacts
    }
  end

  defp index_with_patches(artifacts, hot_patches) do
    %{
      "schema" => "sesame-dvr-protected-artifact-index-v1",
      "artifacts" => artifacts,
      "hotPatches" => hot_patches
    }
  end

  defp artifact(build_id, opts \\ []) do
    update_channel = Keyword.get(opts, :update_channel)
    source_commit = Keyword.get(opts, :source_commit, "abc123456")

    %{
      "os" => "ubuntu",
      "version" => "24.04",
      "arch" => "amd64",
      "profile" => "ubuntu24-amd64",
      "channel" => "protected",
      "buildId" => build_id,
      "sourceCommit" => source_commit,
      "artifactJsonUrl" => "https://example.test/#{build_id}/artifact.json",
      "artifactSha256" => "sha256",
      "artifactBytes" => 123
    }
    |> then(fn artifact ->
      if update_channel do
        Map.put(artifact, "updateChannel", update_channel)
      else
        artifact
      end
    end)
  end

  defp hot_patch(from_build_id, to_build_id, opts) do
    update_channel = Keyword.get(opts, :update_channel)
    source_commit = Keyword.get(opts, :source_commit, "abc123456")
    source_commit_date = Keyword.get(opts, :source_commit_date)

    %{
      "artifactType" => "beam_hot_patch",
      "patchId" => "#{from_build_id}-to-#{to_build_id}",
      "fromBuildId" => from_build_id,
      "toBuildId" => to_build_id,
      "sourceCommit" => source_commit,
      "os" => "ubuntu",
      "version" => "24.04",
      "arch" => "amd64",
      "profile" => "ubuntu24-amd64",
      "channel" => "protected",
      "sourceCommitDate" => source_commit_date,
      "manifestJsonUrl" =>
        "https://example.test/#{from_build_id}-to-#{to_build_id}/manifest.json",
      "manifestSha256" => "sha256",
      "manifestBytes" => 123
    }
    |> then(fn patch ->
      if update_channel do
        Map.put(patch, "updateChannel", update_channel)
      else
        patch
      end
    end)
  end
end
