defmodule SesameDvr.HotPatchTest do
  use ExUnit.Case, async: false

  alias SesameDvr.HotPatch
  alias SesameDvr.Storage.CameraIndexMaterializer

  setup do
    old_allowed = Application.get_env(:sesame_dvr, :hot_patch_allowed_modules)
    old_status_path = Application.get_env(:sesame_dvr, :hot_patch_status_path)
    old_staging_dir = Application.get_env(:sesame_dvr, :hot_patch_staging_dir)

    HotPatch.reset_for_test()

    on_exit(fn ->
      restore_app_env(:hot_patch_allowed_modules, old_allowed)
      restore_app_env(:hot_patch_status_path, old_status_path)
      restore_app_env(:hot_patch_staging_dir, old_staging_dir)
      HotPatch.reset_for_test()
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

    before_enabled = Map.get(CameraIndexMaterializer.stats(), :enabled)

    Application.put_env(:sesame_dvr, :hot_patch_allowed_modules, [module])

    manifest =
      dir
      |> manifest("build-a", [beam_v2])
      |> Map.put("requiresQuiesce", ["camera_index_materializer"])

    assert {:error, {:smoke_failed, "SesameDvr.HotPatchTest.SmokeTarget", {:error, :boom}},
            status} =
             HotPatch.run(
               %{"manifest" => manifest, "artifactDir" => dir},
               version_info: %{buildId: "build-a"}
             )

    assert status.status == "failed"
    assert apply(module, :version, []) == 1

    if is_boolean(before_enabled) do
      assert Map.get(CameraIndexMaterializer.stats(), :enabled) == before_enabled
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
