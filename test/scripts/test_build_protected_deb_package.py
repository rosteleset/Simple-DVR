#!/usr/bin/env python3

import io
import json
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
BUILDER = ROOT / "scripts" / "build-protected-deb-package.py"


def add_bytes(tar, name, data, mode=0o644):
    raw = data if isinstance(data, bytes) else data.encode("utf-8")
    info = tarfile.TarInfo(name)
    info.mode = mode
    info.uid = 0
    info.gid = 0
    info.size = len(raw)
    tar.addfile(info, io.BytesIO(raw))


def write_release_artifact(path):
    with tarfile.open(path, "w:gz") as tar:
        info = tarfile.TarInfo("sesame_dvr/")
        info.type = tarfile.DIRTYPE
        info.mode = 0o755
        tar.addfile(info)
        info = tarfile.TarInfo("sesame_dvr/bin/")
        info.type = tarfile.DIRTYPE
        info.mode = 0o755
        tar.addfile(info)
        add_bytes(tar, "sesame_dvr/bin/sesame_dvr", "#!/bin/sh\n", 0o755)


def read_ar(path):
    data = Path(path).read_bytes()
    assert data.startswith(b"!<arch>\n")
    offset = 8
    members = {}
    while offset < len(data):
        header = data[offset : offset + 60]
        offset += 60
        name = header[:16].decode("ascii").strip()
        if name.endswith("/"):
            name = name[:-1]
        size = int(header[48:58].decode("ascii").strip())
        members[name] = data[offset : offset + size]
        offset += size + (size % 2)
    return members


class BuildProtectedDebPackageTest(unittest.TestCase):
    def test_builds_deb_with_release_units_and_helpers(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            artifact_dir = tmp_path / "artifact"
            artifact_dir.mkdir()
            artifact = artifact_dir / "sesame-dvr-fake.tar.gz"
            write_release_artifact(artifact)

            contract = {
                "schema": "sesame-dvr-artifact-v1",
                "buildId": "abc123-20260506T120000Z",
                "channel": "protected",
                "files": {
                    "artifact": {
                        "path": artifact.name,
                        "format": "tar.gz",
                        "sha256": "fake",
                        "bytes": artifact.stat().st_size,
                    }
                },
                "source": {"commitShort": "abc123"},
                "target": {"arch": "amd64", "distribution": "Ubuntu 24.04"},
                "license": {
                    "publicKey": {"id": "test-key"},
                    "licenseId": "must-not-be-packaged",
                    "schema": "sesame-dvr-license-v2",
                },
            }
            manifest = {
                "buildId": "abc123-20260506T120000Z",
                "license": {"licenseId": "must-not-be-packaged"},
                "builder": {"cacheVolumes": ["secret-cache"]},
            }
            (artifact_dir / "artifact.json").write_text(json.dumps(contract), encoding="utf-8")
            (artifact_dir / "manifest.json").write_text(json.dumps(manifest), encoding="utf-8")

            helper = tmp_path / "helper.sh"
            helper.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
            deb_path = tmp_path / "sesame-dvr-test.deb"

            result = subprocess.run(
                [
                    str(BUILDER),
                    "--artifact-dir",
                    str(artifact_dir),
                    "--out",
                    str(deb_path),
                    "--updater",
                    str(helper),
                    "--license-helper",
                    str(helper),
                    "--support-diagnostics",
                    str(helper),
                    "--storage-helper",
                    str(helper),
                    "--storage-garbage-cleaner",
                    str(helper),
                    "--offline-installer",
                    str(helper),
                ],
                cwd=ROOT,
                text=True,
                capture_output=True,
                check=False,
            )

            self.assertEqual(result.returncode, 0, result.stderr)
            output = json.loads(result.stdout)
            self.assertEqual(output["architecture"], "amd64")
            self.assertTrue(deb_path.is_file())
            self.assertTrue(Path(str(deb_path) + ".sha256").is_file())

            members = read_ar(deb_path)
            self.assertEqual(members["debian-binary"], b"2.0\n")

            with tarfile.open(fileobj=io.BytesIO(members["control.tar.xz"]), mode="r:xz") as tar:
                control = tar.extractfile("./control").read().decode("utf-8")
                postinst = tar.extractfile("./postinst").read().decode("utf-8")
            self.assertIn("Package: sesame-dvr-protected", control)
            self.assertIn("Version: 0.1.0+abc123.20260506t120000z", control)
            self.assertIn("systemctl restart sesame-dvr.service", postinst)

            with tarfile.open(fileobj=io.BytesIO(members["data.tar.xz"]), mode="r:xz") as tar:
                names = set(tar.getnames())
                service_unit = (
                    tar.extractfile("./lib/systemd/system/sesame-dvr.service")
                    .read()
                    .decode("utf-8")
                )
                packaged_contract = tar.extractfile(
                    "./usr/share/doc/sesame-dvr-protected/artifact.json"
                ).read().decode("utf-8")
                needrestart_conf = tar.extractfile(
                    "./etc/needrestart/conf.d/99-sesame-dvr-no-auto-restart.conf"
                ).read().decode("utf-8")
                coredump_conf = tar.extractfile(
                    "./etc/systemd/coredump.conf.d/50-sesame-dvr.conf"
                ).read().decode("utf-8")
                tmpfiles_conf = tar.extractfile(
                    "./usr/lib/tmpfiles.d/sesame-dvr.conf"
                ).read().decode("utf-8")
            self.assertIn("./opt/sesame-dvr/bin/sesame_dvr", names)
            self.assertIn("./lib/systemd/system/sesame-dvr.service", names)
            self.assertIn("Environment=ERL_CRASH_DUMP=/var/lib/sesame-dvr/crash/erl_crash.dump", service_unit)
            self.assertIn("Environment=ERL_CRASH_DUMP_SECONDS=30", service_unit)
            self.assertIn("Environment=RUST_BACKTRACE=full", service_unit)
            self.assertIn("Environment=MALLOC_ARENA_MAX=64", service_unit)
            self.assertIn("LimitCORE=infinity", service_unit)
            self.assertIn("./usr/lib/tmpfiles.d/sesame-dvr.conf", names)
            self.assertIn("d /var/lib/sesame-dvr/crash 0750 sesame-dvr sesame-dvr -", tmpfiles_conf)
            self.assertIn("./etc/default/sesame-dvr", names)
            self.assertIn("./etc/needrestart/conf.d/99-sesame-dvr-no-auto-restart.conf", names)
            self.assertIn("./etc/systemd/coredump.conf.d/50-sesame-dvr.conf", names)
            self.assertIn("./usr/sbin/sesame-dvr-update", names)
            self.assertIn("./usr/sbin/sesame-dvr-storage", names)
            self.assertIn("./usr/sbin/sesame-dvr-clean-storage-garbage", names)
            self.assertIn("./usr/sbin/sesame-dvr-offline-install", names)
            self.assertIn("controlled updater/drain path", needrestart_conf)
            self.assertIn("$nrconf{override_rc}{qr(^sesame-dvr\\.service$)} = 0;", needrestart_conf)
            self.assertIn("ProcessSizeMax=64G", coredump_conf)
            self.assertIn("ExternalSizeMax=64G", coredump_conf)
            self.assertIn("MaxUse=48G", coredump_conf)
            self.assertIn("KeepFree=64G", coredump_conf)
            self.assertIn('"activation": "license-server"', packaged_contract)
            self.assertNotIn("must-not-be-packaged", packaged_contract)


if __name__ == "__main__":
    unittest.main()
