#!/usr/bin/env python3

import json
import os
import stat
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
AUTO_BUILDER = ROOT / "scripts" / "auto-build-devel-artifact.sh"


def run(*args, cwd):
    return subprocess.run(
        list(args),
        cwd=cwd,
        text=True,
        capture_output=True,
        check=True,
    )


class AutoBuildDevelArtifactTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = Path(self.tmp.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        run("git", "init", "-b", "elexir-webrtc", cwd=self.repo)
        run("git", "config", "user.email", "test@example.invalid", cwd=self.repo)
        run("git", "config", "user.name", "Test", cwd=self.repo)

        (self.repo / "lib").mkdir()
        (self.repo / "lib" / "app.ex").write_text("defmodule App do\nend\n", encoding="utf-8")
        run("git", "add", "lib/app.ex", cwd=self.repo)
        run("git", "commit", "-m", "runtime base", cwd=self.repo)
        self.base_commit = run("git", "rev-parse", "HEAD", cwd=self.repo).stdout.strip()

        self.registry_root = self.root / "registry"
        index_dir = self.registry_root / "protected"
        index_dir.mkdir(parents=True)
        (index_dir / "index.json").write_text(
            json.dumps(
                {
                    "artifacts": [
                        {
                            "profile": profile,
                            "updateChannel": "devel",
                            "sourceCommit": self.base_commit,
                        }
                        for profile in ("ubuntu22-amd64", "ubuntu24-amd64", "ubuntu26-amd64")
                    ]
                }
            ),
            encoding="utf-8",
        )

        self.builder = self.root / "builder.sh"
        self.builder.write_text("#!/usr/bin/env bash\necho builder should not run\n", encoding="utf-8")
        self.builder.chmod(self.builder.stat().st_mode | stat.S_IXUSR)
        self.license_json = self.root / "license.json"
        self.license_json.write_text("{}", encoding="utf-8")
        self.public_key = self.root / "public.pem"
        self.public_key.write_text("fake public key\n", encoding="utf-8")
        self.config_path = self.root / "config.json"
        self.config_path.write_text(
            json.dumps(
                {
                    "artifactRegistry": {
                        "root": str(self.registry_root),
                        "publicBaseUrl": "https://example.test/artifacts",
                        "git": {
                            "repoPath": str(self.repo),
                            "branch": "elexir-webrtc",
                        },
                        "builder": {
                            "scriptPath": str(self.builder),
                            "jobRoot": str(self.root / "jobs"),
                            "licenseJsonPath": str(self.license_json),
                            "licensePublicKeyPath": str(self.public_key),
                            "client": "test-client",
                        },
                    }
                }
            ),
            encoding="utf-8",
        )

    def tearDown(self):
        self.tmp.cleanup()

    def run_auto_builder(self):
        return subprocess.run(
            [
                str(AUTO_BUILDER),
                "--config",
                str(self.config_path),
                "--state-dir",
                str(self.root / "state"),
                "--lock-dir",
                str(self.root / "auto.lock"),
                "--no-git-sync",
                "--dry-run",
            ],
            cwd=self.repo,
            text=True,
            capture_output=True,
            check=False,
        )

    def test_skips_doc_only_commit_since_latest_built_commit(self):
        (self.repo / "docs").mkdir()
        (self.repo / "docs" / "note.md").write_text("operator note\n", encoding="utf-8")
        run("git", "add", "docs/note.md", cwd=self.repo)
        run("git", "commit", "-m", "docs only", cwd=self.repo)

        result = self.run_auto_builder()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("skipped_non_artifact_changes=1", result.stdout)
        self.assertIn("skipped_non_artifact_profile=ubuntu22-amd64", result.stdout)
        self.assertIn("skipped_non_artifact_profile=ubuntu24-amd64", result.stdout)
        self.assertIn("skipped_non_artifact_profile=ubuntu26-amd64", result.stdout)
        self.assertIn("no artifact-relevant changes", result.stderr)
        self.assertIn("non-artifact change: docs/note.md", result.stderr)

    def test_builds_when_runtime_file_changes_since_latest_built_commit(self):
        (self.repo / "docs").mkdir()
        (self.repo / "docs" / "note.md").write_text("operator note\n", encoding="utf-8")
        (self.repo / "lib" / "app.ex").write_text("defmodule App do\n  def ok, do: :ok\nend\n", encoding="utf-8")
        run("git", "add", "docs/note.md", "lib/app.ex", cwd=self.repo)
        run("git", "commit", "-m", "runtime change", cwd=self.repo)

        result = self.run_auto_builder()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("dry_run=1", result.stdout)
        self.assertNotIn("skipped_non_artifact_changes=1", result.stdout)
        self.assertIn("artifact change: lib/app.ex", result.stderr)
        self.assertIn("command=", result.stdout)

    def test_uses_devel_profiles_from_license_config(self):
        config = json.loads(self.config_path.read_text(encoding="utf-8"))
        config["artifactRegistry"]["builder"]["develProfiles"] = [
            "ubuntu24-amd64",
            "debian13-amd64",
        ]
        self.config_path.write_text(json.dumps(config), encoding="utf-8")

        (self.repo / "lib" / "app.ex").write_text("defmodule App do\n  def changed, do: :ok\nend\n", encoding="utf-8")
        run("git", "add", "lib/app.ex", cwd=self.repo)
        run("git", "commit", "-m", "runtime change for configured profiles", cwd=self.repo)

        result = self.run_auto_builder()

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("--profile ubuntu24-amd64", result.stdout)
        self.assertIn("--profile debian13-amd64", result.stdout)
        self.assertNotIn("--profile ubuntu22-amd64", result.stdout)
        self.assertNotIn("--profile ubuntu26-amd64", result.stdout)


if __name__ == "__main__":
    unittest.main()
