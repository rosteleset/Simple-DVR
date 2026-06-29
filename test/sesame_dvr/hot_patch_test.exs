defmodule SesameDvr.HotPatchTest do
  use ExUnit.Case, async: false

  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.VolumeIndexMaterializer

  setup do
    old_allowed = Application.get_env(:sesame_dvr, :hot_patch_allowed_modules)
    old_status_path = Application.get_env(:sesame_dvr, :hot_patch_status_path)
    old_staging_dir = Application.get_env(:sesame_dvr, :hot_patch_staging_dir)
    old_journal_path = Application.get_env(:sesame_dvr, :hot_patch_journal_path)
    old_version_info_path = Application.get_env(:sesame_dvr, :version_info_path)
    old_release_root = Application.get_env(:sesame_dvr, :release_root)

    state_dir =
      Path.join(
        System.tmp_dir!(),
        "sesame_hot_patch_state_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(state_dir)
    Application.put_env(:sesame_dvr, :hot_patch_status_path, Path.join(state_dir, "status.json"))
    Application.put_env(:sesame_dvr, :hot_patch_staging_dir, Path.join(state_dir, "patches"))

    Application.put_env(
      :sesame_dvr,
      :hot_patch_journal_path,
      Path.join(state_dir, "journal.json")
    )

    HotPatch.reset_for_test()

    on_exit(fn ->
      restore_app_env(:hot_patch_allowed_modules, old_allowed)
      restore_app_env(:hot_patch_status_path, old_status_path)
      restore_app_env(:hot_patch_staging_dir, old_staging_dir)
      restore_app_env(:hot_patch_journal_path, old_journal_path)
      restore_app_env(:version_info_path, old_version_info_path)
      restore_app_env(:release_root, old_release_root)
      HotPatch.reset_for_test()
      File.rm_rf(state_dir)
    end)
  end

  test "rejects denied modules" do
    assert {:error, {:module_denied, "SesameDvr.Native.FFmpegIngest"}} =
             HotPatch.plan(
               %{
                 "artifactType" => "beam_hot_patch",
                 "fromBuildId" => "build-a",
                 "beamFiles" => [
                   %{
                     "module" => "SesameDvr.Native.FFmpegIngest",
                     "path" => "/tmp/does-not-matter.beam",
                     "sha256" => "abc"
                   }
                 ]
               },
               version_info: %{buildId: "build-a"}
             )
  end

  test "default allowlist includes player controller hot patch target" do
    assert "SesameDvr.Web.PlayerController" in HotPatch.status().allowedModules
  end

  test "default allowlist includes preview index cache diagnostics target" do
    assert "SesameDvr.Storage.PreviewIndexCache" in HotPatch.status().allowedModules
  end

  test "validates manifest and supports dry-run without loading beams" do
    dir = tmp_dir()
    beam = compile_module(dir, "SesameDvr.HotPatchTest.DryRunTarget", 1)

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [
      SesameDvr.HotPatchTest.DryRunTarget
    ])

    manifest = manifest(dir, "build-a", [beam])

    assert {:ok, status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => dir, "dryRun" => true},
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "applied"
    assert status.dryRun == true
    assert status.loadedModules == []
    assert status.rollbackAvailable == false
  end

  test "downloads compatible available hot patch manifest and beams" do
    dir = tmp_dir()
    source_dir = Path.join(dir, "source")
    staging_dir = Path.join(dir, "staging")
    File.mkdir_p!(Path.join(source_dir, "beams"))

    beam = compile_module(source_dir, "SesameDvr.HotPatchTest.AvailableTarget", 1)
    relative_beam = "beams/#{Path.basename(beam.path)}"
    File.cp!(beam.path, Path.join(source_dir, relative_beam))

    manifest =
      manifest(source_dir, "build-a", [
        %{beam | path: Path.join(source_dir, relative_beam), manifest_path: relative_beam}
      ])

    manifest_body = Jason.encode!(manifest)
    manifest_sha = :crypto.hash(:sha256, manifest_body) |> Base.encode16(case: :lower)

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [
      SesameDvr.HotPatchTest.AvailableTarget
    ])

    Application.put_env(:sesame_dvr, :hot_patch_staging_dir, staging_dir)

    patch = %{
      hotPatch: %{
        manifestJsonUrl: "https://license.test/patches/manifest.json",
        manifestSha256: manifest_sha,
        manifestBytes: byte_size(manifest_body)
      }
    }

    beam_url = "https://license.test/patches/#{relative_beam}"

    http_get = fn
      "https://license.test/patches/manifest.json" -> {:ok, manifest_body}
      ^beam_url -> File.read(Path.join(source_dir, relative_beam))
    end

    assert {:ok, plan} =
             HotPatch.plan(%{"source" => "available", "dryRun" => true},
               update_status: patch,
               http_get: http_get,
               version_info: %{buildId: "build-a"}
             )

    assert plan.source == "available"

    assert [%{moduleName: "SesameDvr.HotPatchTest.AvailableTarget", bytes: _bytes}] =
             plan.modules
  end

  test "downloads compatible available static-only hot patch manifest and files" do
    dir = tmp_dir()
    source_dir = Path.join(dir, "source")
    staging_dir = Path.join(dir, "staging")
    release_root = Path.join(dir, "release")
    release_path = "lib/sesame_dvr-0.1.0/priv/dashboard/app.js"
    patch_path = "static/#{release_path}"
    File.mkdir_p!(Path.dirname(Path.join(source_dir, patch_path)))
    File.write!(Path.join(source_dir, patch_path), "console.log('new');\n")

    manifest =
      static_manifest("build-a", [
        static_entry(source_dir, release_path, patch_path)
      ])

    manifest_body = Jason.encode!(manifest)
    manifest_sha = :crypto.hash(:sha256, manifest_body) |> Base.encode16(case: :lower)

    Application.put_env(:sesame_dvr, :hot_patch_staging_dir, staging_dir)

    patch = %{
      hotPatch: %{
        manifestJsonUrl: "https://license.test/static/manifest.json",
        manifestSha256: manifest_sha,
        manifestBytes: byte_size(manifest_body)
      }
    }

    static_url = "https://license.test/static/#{patch_path}"

    http_get = fn
      "https://license.test/static/manifest.json" -> {:ok, manifest_body}
      ^static_url -> File.read(Path.join(source_dir, patch_path))
    end

    assert {:ok, plan} =
             HotPatch.plan(%{"source" => "available", "dryRun" => true},
               update_status: patch,
               http_get: http_get,
               release_root: release_root,
               version_info: %{buildId: "build-a"}
             )

    assert plan.modules == []
    assert [%{path: ^release_path, bytes: _bytes}] = plan.staticFiles
  end

  test "applies available hot patch chain in order" do
    dir = tmp_dir()
    source_dir = Path.join(dir, "source")
    File.mkdir_p!(Path.join(source_dir, "beams"))
    File.mkdir_p!(Path.join(dir, "v1"))
    File.mkdir_p!(Path.join(dir, "v2"))
    File.mkdir_p!(Path.join(dir, "v3"))

    module = SesameDvr.HotPatchTest.AvailableChainTarget

    beam_v1 =
      compile_module(Path.join(dir, "v1"), "SesameDvr.HotPatchTest.AvailableChainTarget", 1)

    beam_v2 =
      compile_module(Path.join(dir, "v2"), "SesameDvr.HotPatchTest.AvailableChainTarget", 2)

    beam_v3 =
      compile_module(Path.join(dir, "v3"), "SesameDvr.HotPatchTest.AvailableChainTarget", 3)

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])

    rel_v2 = "beams/v2/#{Path.basename(beam_v2.path)}"
    rel_v3 = "beams/v3/#{Path.basename(beam_v3.path)}"
    File.mkdir_p!(Path.dirname(Path.join(source_dir, rel_v2)))
    File.mkdir_p!(Path.dirname(Path.join(source_dir, rel_v3)))
    File.cp!(beam_v2.path, Path.join(source_dir, rel_v2))
    File.cp!(beam_v3.path, Path.join(source_dir, rel_v3))

    manifest1 =
      source_dir
      |> manifest("build-a", [
        %{beam_v2 | path: Path.join(source_dir, rel_v2), manifest_path: rel_v2}
      ])
      |> Map.put("patchId", "available-a-b")
      |> Map.put("toBuildId", "build-b")
      |> Map.put("commitSha", "bbbbbbbbbbbbbbbb")

    manifest2 =
      source_dir
      |> manifest("build-b", [
        %{beam_v3 | path: Path.join(source_dir, rel_v3), manifest_path: rel_v3}
      ])
      |> Map.put("patchId", "available-b-c")
      |> Map.put("toBuildId", "build-c")
      |> Map.put("commitSha", "cccccccccccccccc")

    body1 = Jason.encode!(manifest1)
    body2 = Jason.encode!(manifest2)

    patch1 =
      available_patch(
        "available-a-b",
        "build-a",
        "build-b",
        "https://license.test/a-b/manifest.json",
        body1
      )

    patch2 =
      available_patch(
        "available-b-c",
        "build-b",
        "build-c",
        "https://license.test/b-c/manifest.json",
        body2
      )

    beam_v2_url = "https://license.test/a-b/#{rel_v2}"
    beam_v3_url = "https://license.test/b-c/#{rel_v3}"

    http_get = fn
      "https://license.test/a-b/manifest.json" -> {:ok, body1}
      "https://license.test/b-c/manifest.json" -> {:ok, body2}
      ^beam_v2_url -> File.read(Path.join(source_dir, rel_v2))
      ^beam_v3_url -> File.read(Path.join(source_dir, rel_v3))
    end

    assert {:ok, status} =
             HotPatch.run(%{"source" => "available"},
               update_status: %{hotPatchChain: [patch1, patch2]},
               http_get: http_get,
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert status.status == "applied"
    assert status.stage == "applied_chain"
    assert status.chainAppliedPatchCount == 2
    assert status.effectiveBuildId == "build-c"
    assert apply(module, :version, []) == 3
  end

  test "uses applied patch build as effective build for chained patches" do
    dir = tmp_dir()
    module = SesameDvr.HotPatchTest.ChainTarget
    beam = compile_module(dir, "SesameDvr.HotPatchTest.ChainTarget", 1)

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])
    Application.put_env(:sesame_dvr, :hot_patch_status_path, Path.join(dir, "status.json"))

    manifest =
      dir
      |> manifest("build-a", [beam])
      |> Map.put("toBuildId", "build-b")
      |> Map.put("commitSha", "bbbbbbbbbbbbbbbb")

    assert {:ok, status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => dir, "dryRun" => true},
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert status.status == "applied"
    assert status.toBuildId == "build-b"

    effective =
      HotPatch.effective_version_info(%{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"})

    assert effective.buildId == "build-b"
    assert effective.commitSha == "bbbbbbbbbbbbbbbb"
    assert effective.commit == "bbbbbbbbbbbb"
    assert effective.physicalBuildId == "build-a"
    assert effective.physicalCommitSha == "aaaaaaaaaaaaaaaa"
    assert effective.hotPatch.toBuildId == "build-b"

    assert HotPatch.compatible_artifact?(
             %{"artifactType" => "beam_hot_patch", "fromBuildId" => "build-b"},
             %{buildId: "build-a"}
           )
  end

  test "ignores persisted applied status from a previous physical build" do
    dir = tmp_dir()
    status_path = Path.join(dir, "status.json")
    version_path = Path.join(dir, "server-version.json")

    Application.put_env(:sesame_dvr, :hot_patch_status_path, status_path)
    Application.put_env(:sesame_dvr, :version_info_path, version_path)
    write_version_info(version_path, "build-new", "cccccccccccccccc")

    File.write!(
      status_path,
      Jason.encode!(%{
        status: "applied",
        stage: "applied",
        currentBuildId: "build-old",
        fromBuildId: "build-old",
        toBuildId: "build-hot",
        commitSha: "bbbbbbbbbbbbbbbb",
        loadedModules: ["SesameDvr.Failover.BackupCleanup"]
      })
    )

    effective =
      HotPatch.effective_version_info(%{buildId: "build-new", commitSha: "cccccccccccccccc"})

    refute Map.has_key?(effective, :hotPatch)
    assert effective.buildId == "build-new"
    assert effective.commitSha == "cccccccccccccccc"
    assert HotPatch.status().status == "idle"
  end

  test "uses persisted applied status for the current physical build" do
    dir = tmp_dir()
    status_path = Path.join(dir, "status.json")
    version_path = Path.join(dir, "server-version.json")

    Application.put_env(:sesame_dvr, :hot_patch_status_path, status_path)
    Application.put_env(:sesame_dvr, :version_info_path, version_path)
    write_version_info(version_path, "build-a", "aaaaaaaaaaaaaaaa")

    File.write!(
      status_path,
      Jason.encode!(%{
        status: "applied",
        stage: "applied",
        currentBuildId: "build-a",
        fromBuildId: "build-a",
        toBuildId: "build-b",
        commitSha: "bbbbbbbbbbbbbbbb",
        loadedModules: ["SesameDvr.Failover.BackupCleanup"]
      })
    )

    effective =
      HotPatch.effective_version_info(%{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"})

    assert effective.buildId == "build-b"
    assert effective.commitSha == "bbbbbbbbbbbbbbbb"
    assert effective.physicalBuildId == "build-a"
    assert effective.hotPatch.toBuildId == "build-b"
  end

  test "loads an allowed beam and rolls it back" do
    dir = tmp_dir()
    v1_dir = Path.join(dir, "v1")
    v2_dir = Path.join(dir, "v2")
    File.mkdir_p!(v1_dir)
    File.mkdir_p!(v2_dir)

    module = SesameDvr.HotPatchTest.Target
    beam_v1 = compile_module(v1_dir, "SesameDvr.HotPatchTest.Target", 1)
    beam_v2 = compile_module(v2_dir, "SesameDvr.HotPatchTest.Target", 2)

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))

    assert apply(module, :version, []) == 1

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])
    Application.put_env(:sesame_dvr, :hot_patch_status_path, Path.join(dir, "status.json"))

    patch_dir = Path.join(dir, "patch")
    File.mkdir_p!(Path.join(patch_dir, "beams"))
    patch_beam_path = Path.join(["beams", Path.basename(beam_v2.path)])
    File.cp!(beam_v2.path, Path.join(patch_dir, patch_beam_path))

    manifest =
      manifest(patch_dir, "build-a", [
        %{beam_v2 | path: Path.join(patch_dir, patch_beam_path), manifest_path: patch_beam_path}
      ])

    assert {:ok, status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => patch_dir},
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "applied"
    assert status.loadedModules == ["SesameDvr.HotPatchTest.Target"]
    assert status.rollbackAvailable == true
    assert apply(module, :version, []) == 2

    assert {:ok, rollback_status} =
             HotPatch.rollback(version_info: %{buildId: "build-a"})

    assert rollback_status.status == "rolled_back"
    assert apply(module, :version, []) == 1
  end

  test "applies static files and rolls them back" do
    dir = tmp_dir()
    patch_dir = Path.join(dir, "patch")
    release_root = Path.join(dir, "release")
    version_info_path = Path.join(dir, "server-version.json")

    release_path =
      Path.join([
        "lib",
        Path.basename(Application.app_dir(:sesame_dvr)),
        "priv",
        "dashboard",
        "app.js"
      ])

    patch_path = "static/#{release_path}"
    target_path = Path.join(release_root, release_path)
    source_path = Path.join(patch_dir, patch_path)

    File.mkdir_p!(Path.dirname(target_path))
    File.mkdir_p!(Path.dirname(source_path))
    File.write!(target_path, "console.log('old');\n")
    File.write!(source_path, "console.log('new');\n")
    write_version_info(version_info_path, "build-a", "aaaaaaaaaaaaaaaa")
    Application.put_env(:sesame_dvr, :release_root, release_root)
    Application.put_env(:sesame_dvr, :version_info_path, version_info_path)

    manifest =
      static_manifest("build-a", [
        static_entry(patch_dir, release_path, patch_path)
      ])

    assert {:ok, status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => patch_dir},
               release_root: release_root,
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "applied"
    assert status.loadedModules == []
    assert status.appliedStaticFiles == [release_path]
    assert status.rollbackAvailable == true
    assert File.read!(target_path) == "console.log('old');\n"

    assert File.read!(HotPatch.static_asset_path("dashboard", "app.js")) ==
             "console.log('new');\n"

    assert {:ok, rollback_status} =
             HotPatch.rollback(release_root: release_root, version_info: %{buildId: "build-a"})

    assert rollback_status.status == "rolled_back"
    assert File.read!(target_path) == "console.log('old');\n"

    refute File.read!(HotPatch.static_asset_path("dashboard", "app.js")) ==
             "console.log('new');\n"
  end

  test "ignores static overlays from a mismatched physical build" do
    dir = tmp_dir()
    patch_dir = Path.join(dir, "patch")
    release_root = Path.join(dir, "release")
    version_info_path = Path.join(dir, "server-version.json")

    release_path =
      Path.join([
        "lib",
        Path.basename(Application.app_dir(:sesame_dvr)),
        "priv",
        "dashboard",
        "app.js"
      ])

    patch_path = "static/#{release_path}"
    target_path = Path.join(release_root, release_path)
    source_path = Path.join(patch_dir, patch_path)

    File.mkdir_p!(Path.dirname(target_path))
    File.mkdir_p!(Path.dirname(source_path))
    File.write!(target_path, "console.log('release');\n")
    File.write!(source_path, "console.log('overlay');\n")
    write_version_info(version_info_path, "build-a", "aaaaaaaaaaaaaaaa")
    Application.put_env(:sesame_dvr, :release_root, release_root)
    Application.put_env(:sesame_dvr, :version_info_path, version_info_path)

    manifest =
      static_manifest("build-a", [
        static_entry(patch_dir, release_path, patch_path)
      ])

    assert {:ok, %{status: "applied"}} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => patch_dir},
               release_root: release_root,
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert File.read!(HotPatch.static_asset_path("dashboard", "app.js")) ==
             "console.log('overlay');\n"

    write_version_info(version_info_path, "build-c", "cccccccccccccccc")

    assert {:ok, %{stage: "journal_skipped", journalSkippedReason: "installed_build_mismatch"}} =
             HotPatch.replay_journal(
               release_root: release_root,
               version_info: %{buildId: "build-c", commitSha: "cccccccccccccccc"}
             )

    refute HotPatch.static_asset_path("dashboard", "app.js") == source_path

    refute File.read!(HotPatch.static_asset_path("dashboard", "app.js")) ==
             "console.log('overlay');\n"
  end

  test "persists applied patch chain and replays it after restart" do
    dir = tmp_dir()
    v1_dir = Path.join(dir, "chain-v1")
    v2_dir = Path.join(dir, "chain-v2")
    v3_dir = Path.join(dir, "chain-v3")
    File.mkdir_p!(v1_dir)
    File.mkdir_p!(v2_dir)
    File.mkdir_p!(v3_dir)

    module = SesameDvr.HotPatchTest.ReplayTarget
    beam_v1 = compile_module(v1_dir, "SesameDvr.HotPatchTest.ReplayTarget", 1)
    beam_v2 = compile_module(v2_dir, "SesameDvr.HotPatchTest.ReplayTarget", 2)
    beam_v3 = compile_module(v3_dir, "SesameDvr.HotPatchTest.ReplayTarget", 3)

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])

    patch1_dir = stage_patch_beam(dir, "patch-a-b", beam_v2)
    patch2_dir = stage_patch_beam(dir, "patch-b-c", beam_v3)

    patch1 =
      patch1_dir
      |> manifest("build-a", [%{beam_v2 | manifest_path: "beams/#{Path.basename(beam_v2.path)}"}])
      |> Map.put("patchId", "patch-a-b")
      |> Map.put("toBuildId", "build-b")
      |> Map.put("commitSha", "bbbbbbbbbbbbbbbb")

    assert {:ok, status1} =
             HotPatch.run(
               %{"manifest" => patch1, "artifactDir" => patch1_dir},
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert status1.status == "applied"
    assert apply(module, :version, []) == 2

    patch2 =
      patch2_dir
      |> manifest("build-b", [%{beam_v3 | manifest_path: "beams/#{Path.basename(beam_v3.path)}"}])
      |> Map.put("patchId", "patch-b-c")
      |> Map.put("toBuildId", "build-c")
      |> Map.put("commitSha", "cccccccccccccccc")

    assert {:ok, status2} =
             HotPatch.run(
               %{"manifest" => patch2, "artifactDir" => patch2_dir},
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert status2.status == "applied"
    assert status2.appliedPatchCount == 2
    assert status2.effectiveBuildId == "build-c"
    assert apply(module, :version, []) == 3

    HotPatch.reset_for_test()
    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))
    assert apply(module, :version, []) == 1

    assert {:ok, %{appliedCount: 2, effectiveBuildId: "build-c"}} =
             HotPatch.replay_journal(
               version_info: %{buildId: "build-a", commitSha: "aaaaaaaaaaaaaaaa"}
             )

    assert apply(module, :version, []) == 3

    status = HotPatch.status()
    assert status.status == "applied"
    assert status.stage == "replayed"
    assert status.appliedPatchCount == 2
    assert status.effectiveBuildId == "build-c"
  end

  test "aborts when current code cannot be soft-purged" do
    dir = tmp_dir()
    v1_dir = Path.join(dir, "busy-v1")
    v2_dir = Path.join(dir, "busy-v2")
    File.mkdir_p!(v1_dir)
    File.mkdir_p!(v2_dir)

    module = SesameDvr.HotPatchTest.BusyTarget

    beam_v2 = compile_module(v2_dir, "SesameDvr.HotPatchTest.BusyTarget", 2)

    beam_v1 =
      compile_module(v1_dir, "SesameDvr.HotPatchTest.BusyTarget", 1, """
        def hold(parent) do
          send(parent, :holding)
          receive do
            :release -> :ok
          end
        end
      """)

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))

    test_pid = self()

    holder =
      spawn(fn ->
        apply(module, :hold, [test_pid])
      end)

    assert_receive :holding

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])
    manifest = manifest(dir, "build-a", [beam_v2])

    assert {:error, {:load_failed, "SesameDvr.HotPatchTest.BusyTarget", :soft_purge_failed},
            status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => dir},
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "failed"
    assert apply(module, :version, []) == 1

    send(holder, :release)
  end

  test "rolls back loaded code and resumes quiesced subsystem after smoke failure" do
    dir = tmp_dir()
    v1_dir = Path.join(dir, "smoke-v1")
    v2_dir = Path.join(dir, "smoke-v2")
    File.mkdir_p!(v1_dir)
    File.mkdir_p!(v2_dir)

    module = SesameDvr.HotPatchTest.SmokeTarget
    beam_v1 = compile_module(v1_dir, "SesameDvr.HotPatchTest.SmokeTarget", 1)

    beam_v2 =
      compile_module(v2_dir, "SesameDvr.HotPatchTest.SmokeTarget", 2, """
        def hot_patch_smoke, do: {:error, :boom}
      """)

    on_exit(fn ->
      :code.purge(module)
      :code.delete(module)
    end)

    :code.purge(module)
    :code.delete(module)
    {:module, ^module} = :code.load_abs(String.to_charlist(Path.rootname(beam_v1.path)))

    before_enabled = Map.get(VolumeIndexMaterializer.stats(), :enabled)

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])

    manifest =
      dir
      |> manifest("build-a", [beam_v2])
      |> Map.put("requiresQuiesce", ["volume_index_materializer"])

    assert {:error, {:smoke_failed, "SesameDvr.HotPatchTest.SmokeTarget", {:error, :boom}},
            status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => dir},
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "failed"
    assert apply(module, :version, []) == 1

    if is_boolean(before_enabled) do
      assert Map.get(VolumeIndexMaterializer.stats(), :enabled) == before_enabled
    end
  end

  defp compile_module(dir, module_name, version, extra_body \\ "") do
    source_path = Path.join(dir, "#{String.replace(module_name, ".", "_")}.ex")

    File.write!(source_path, """
    defmodule #{module_name} do
      def version, do: #{version}
      #{extra_body}
    end
    """)

    compiler_options = Code.compiler_options()

    try do
      Code.compiler_options(ignore_module_conflict: true)

      {:ok, _modules, _warnings} =
        Kernel.ParallelCompiler.compile_to_path([source_path], dir, return_diagnostics: true)
    after
      Code.compiler_options(compiler_options)
    end

    path = Path.join(dir, "Elixir.#{module_name}.beam")
    bytes = File.read!(path)

    %{
      module: module_name,
      path: path,
      manifest_path: path,
      sha256: :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower),
      bytes: byte_size(bytes)
    }
  end

  defp manifest(_dir, from_build_id, beams) do
    %{
      "schema" => "sesame-dvr-beam-hot-patch-v1",
      "artifactType" => "beam_hot_patch",
      "patchId" => "test-patch",
      "fromBuildId" => from_build_id,
      "toBuildId" => "build-b",
      "beamFiles" =>
        Enum.map(beams, fn beam ->
          %{
            "module" => beam.module,
            "path" => Map.get(beam, :manifest_path, beam.path),
            "sha256" => beam.sha256,
            "bytes" => beam.bytes
          }
        end)
    }
  end

  defp static_manifest(from_build_id, static_files) do
    %{
      "schema" => "sesame-dvr-beam-hot-patch-v1",
      "artifactType" => "beam_hot_patch",
      "patchId" => "test-static-patch",
      "fromBuildId" => from_build_id,
      "toBuildId" => "build-b",
      "beamFiles" => [],
      "staticFiles" => static_files
    }
  end

  defp static_entry(root, release_path, patch_path) do
    path = Path.join(root, patch_path)
    bytes = File.read!(path)

    %{
      "path" => release_path,
      "patchPath" => patch_path,
      "sha256" => :crypto.hash(:sha256, bytes) |> Base.encode16(case: :lower),
      "bytes" => byte_size(bytes)
    }
  end

  defp stage_patch_beam(root, name, beam) do
    patch_dir = Path.join(root, name)
    File.mkdir_p!(Path.join(patch_dir, "beams"))
    File.cp!(beam.path, Path.join([patch_dir, "beams", Path.basename(beam.path)]))
    patch_dir
  end

  defp available_patch(patch_id, from_build_id, to_build_id, manifest_url, manifest_body) do
    %{
      artifactType: "beam_hot_patch",
      patchId: patch_id,
      fromBuildId: from_build_id,
      toBuildId: to_build_id,
      manifestJsonUrl: manifest_url,
      manifestSha256: :crypto.hash(:sha256, manifest_body) |> Base.encode16(case: :lower),
      manifestBytes: byte_size(manifest_body)
    }
  end

  defp write_version_info(path, build_id, commit_sha) do
    File.write!(
      path,
      Jason.encode!(%{
        "appVersion" => "0.1.0",
        "buildId" => build_id,
        "commitSha" => commit_sha,
        "commit" => String.slice(commit_sha, 0, 12),
        "protected" => true
      })
    )
  end

  defp tmp_dir do
    path =
      Path.join(
        System.tmp_dir!(),
        "sesame_hot_patch_test_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(path)
    on_exit(fn -> File.rm_rf(path) end)
    path
  end

  defp restore_app_env(key, nil), do: Application.delete_env(:sesame_dvr, key)
  defp restore_app_env(key, value), do: Application.put_env(:sesame_dvr, key, value)
end
