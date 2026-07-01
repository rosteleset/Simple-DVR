defmodule SesameDvr.UpdateLauncherTest do
  use ExUnit.Case, async: true

  alias SesameDvr.UpdateLauncher

  @index %{
    "artifacts" => [
      %{
        "os" => "ubuntu",
        "version" => "24.04",
        "arch" => "amd64",
        "profile" => "ubuntu24-amd64",
        "channel" => "protected",
        "buildId" => "build-new",
        "artifactJsonUrl" => "https://example.test/artifact.json"
      }
    ]
  }

  @opts [
    index: @index,
    os_release: %{"ID" => "ubuntu", "VERSION_ID" => "24.04", "PRETTY_NAME" => "Ubuntu 24.04 LTS"},
    arch: "amd64",
    version_info: %{buildId: "build-current", channel: "protected"}
  ]

  test "status includes configured launcher state and log tail" do
    dir = tmp_dir()
    status_path = Path.join(dir, "status.json")
    log_path = Path.join(dir, "update.log")

    File.write!(
      status_path,
      Jason.encode!(%{
        "status" => "success",
        "startedAt" => "2026-05-06T10:00:00Z",
        "finishedAt" => "2026-05-06T10:01:00Z",
        "exitCode" => 0
      })
    )

    File.write!(log_path, Enum.map_join(1..100, "\n", &"line #{&1}"))

    status =
      UpdateLauncher.status(
        @opts ++
          [
            status_path: status_path,
            log_path: log_path,
            systemd: %{loadState: "loaded", activeState: "inactive", result: "success"}
          ]
      )

    assert status.status == "available"
    assert status.launcher.configured == true
    assert status.launcher.running == false
    assert status.launcher.status == "success"
    assert status.launcher.state["exitCode"] == 0
    assert status.launcher.logTail =~ "line 100"
  end

  test "status hides empty update log instead of exposing eof" do
    dir = tmp_dir()
    log_path = Path.join(dir, "update.log")
    File.write!(log_path, "")

    status =
      UpdateLauncher.status(
        @opts ++
          [
            log_path: log_path,
            systemd: %{loadState: "loaded", activeState: "inactive", result: "success"}
          ]
      )

    assert status.launcher.logTail == ""
  end

  test "start runs configured unit start command" do
    test_pid = self()

    assert {:ok, status} =
             UpdateLauncher.start(
               @opts ++
                 [
                   systemd: %{loadState: "loaded", activeState: "inactive", result: "success"},
                   start_command: fn unit ->
                     send(test_pid, {:started, unit})
                     {:ok, %{exitStatus: 0, output: ""}}
                   end
                 ]
             )

    assert_receive {:started, "sesame-dvr-update.service"}
    assert status.launcher.running == true
    assert status.launcher.start.exitStatus == 0
  end

  test "status includes rollback availability" do
    dir = tmp_dir()
    release_dir = Path.join(dir, "previous-release")
    rollback_path = Path.join(dir, "rollback.json")
    File.mkdir_p!(release_dir)

    File.write!(
      rollback_path,
      Jason.encode!(%{
        "available" => true,
        "previous" => %{"releasePath" => release_dir}
      })
    )

    status =
      UpdateLauncher.status(
        @opts ++
          [
            rollback_state_path: rollback_path,
            systemd: %{loadState: "loaded", activeState: "inactive", result: "success"},
            rollback_systemd: %{loadState: "loaded", activeState: "inactive", result: "success"}
          ]
      )

    assert status.rollback.configured == true
    assert status.rollback.available == true
    assert status.rollback.unit == "sesame-dvr-rollback.service"
  end

  test "rollback runs configured rollback unit" do
    dir = tmp_dir()
    release_dir = Path.join(dir, "previous-release")
    rollback_path = Path.join(dir, "rollback.json")
    test_pid = self()
    File.mkdir_p!(release_dir)

    File.write!(
      rollback_path,
      Jason.encode!(%{
        "available" => true,
        "previous" => %{"releasePath" => release_dir}
      })
    )

    assert {:ok, status} =
             UpdateLauncher.rollback(
               @opts ++
                 [
                   rollback_state_path: rollback_path,
                   systemd: %{loadState: "loaded", activeState: "inactive", result: "success"},
                   rollback_systemd: %{
                     loadState: "loaded",
                     activeState: "inactive",
                     result: "success"
                   },
                   start_command: fn unit ->
                     send(test_pid, {:started, unit})
                     {:ok, %{exitStatus: 0, output: ""}}
                   end
                 ]
             )

    assert_receive {:started, "sesame-dvr-rollback.service"}
    assert status.launcher.running == true
    assert status.launcher.status == "rollback"
  end

  test "start queues systemd update unit without waiting for oneshot completion" do
    test_pid = self()

    assert {:ok, status} =
             UpdateLauncher.start(
               @opts ++
                 [
                   systemd: %{loadState: "loaded", activeState: "inactive", result: "success"},
                   rollback_systemd: %{loadState: "unavailable"},
                   sudo_path: "/usr/bin/sudo",
                   systemctl_path: "/usr/bin/systemctl",
                   system_cmd: fn command, args, opts ->
                     send(test_pid, {:system_cmd, command, args, opts})
                     {"", 0}
                   end
                 ]
             )

    assert_receive {:system_cmd, "/usr/bin/sudo",
                    [
                      "-n",
                      "/usr/bin/systemctl",
                      "--no-block",
                      "start",
                      "sesame-dvr-update.service"
                    ], [stderr_to_stdout: true]}

    assert status.launcher.running == true
    assert status.launcher.start.noBlock == true
  end

  test "start writes one-shot request for skipping pre-stop drain" do
    dir = tmp_dir()
    request_path = Path.join(dir, "request.json")
    test_pid = self()

    assert {:ok, status} =
             UpdateLauncher.start(
               @opts ++
                 [
                   systemd: %{loadState: "loaded", activeState: "inactive", result: "success"},
                   request_path: request_path,
                   skip_pre_stop_drain: true,
                   start_command: fn unit ->
                     send(test_pid, {:started, unit, File.read!(request_path)})
                     {:ok, %{exitStatus: 0, output: ""}}
                   end
                 ]
             )

    assert_receive {:started, "sesame-dvr-update.service", raw}
    assert %{"skipPreStopDrain" => true, "requestedAt" => requested_at} = Jason.decode!(raw)
    assert is_binary(requested_at)
    assert status.launcher.running == true
  end

  test "start rejects already running launcher" do
    assert {:error, :already_running, status} =
             UpdateLauncher.start(
               @opts ++ [systemd: %{loadState: "loaded", activeState: "activating"}]
             )

    assert status.launcher.running == true
  end

  test "status preserves updater stage while systemd unit is active" do
    dir = tmp_dir()
    status_path = Path.join(dir, "status.json")

    File.write!(
      status_path,
      Jason.encode!(%{
        "status" => "downloading",
        "startedAt" => "2026-05-06T10:00:00Z",
        "updatedAt" => "2026-05-06T10:00:05Z"
      })
    )

    status =
      UpdateLauncher.status(
        @opts ++
          [
            status_path: status_path,
            log_path: Path.join(dir, "update.log"),
            systemd: %{loadState: "loaded", activeState: "active", subState: "running"}
          ]
      )

    assert status.launcher.running == true
    assert status.launcher.status == "downloading"
  end

  defp tmp_dir do
    path =
      Path.join(
        System.tmp_dir!(),
        "sesame_update_launcher_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(path)

    on_exit(fn ->
      File.rm_rf(path)
    end)

    path
  end
end
