#!/usr/bin/env python3

import io
import gzip
import json
import subprocess
import struct
import tarfile
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
CHECKER = ROOT / "scripts" / "check-protected-artifact.py"
VERSION_MEMBER = "sesame_dvr/lib/sesame_dvr-0.1.0/priv/server-version.json"
PROTECTED_VERSION = json.dumps(
    {
        "schema": "sesame-dvr-version-v1",
        "protected": True,
        "buildId": "test-build",
        "anchor": {"required": False},
    }
)


def fake_beam(chunks):
    body = b""
    for chunk_id, payload in chunks:
        payload = bytes(payload)
        body += chunk_id.encode("ascii") + struct.pack(">I", len(payload)) + payload
        body += b"\0" * ((-len(payload)) % 4)
    return b"FOR1" + struct.pack(">I", len(body) + 4) + b"BEAM" + body


def write_artifact(path, members):
    with tarfile.open(path, "w:gz") as tar:
        for name, content in members.items():
            data = content if isinstance(content, bytes) else content.encode("utf-8")
            info = tarfile.TarInfo(name)
            info.size = len(data)
            tar.addfile(info, io.BytesIO(data))


class CheckProtectedArtifactTest(unittest.TestCase):
    def run_checker(self, members, include_version=True):
        with tempfile.TemporaryDirectory() as tmp:
            artifact = Path(tmp) / "artifact.tar.gz"
            if include_version and VERSION_MEMBER not in members:
                members = {**members, VERSION_MEMBER: PROTECTED_VERSION}
            write_artifact(artifact, members)
            return subprocess.run(
                [str(CHECKER), str(artifact)],
                cwd=ROOT,
                text=True,
                capture_output=True,
                check=False,
            )

    def test_accepts_source_less_artifact_without_app_debug_chunks(self):
        result = self.run_checker(
            {
                "sesame_dvr/bin/sesame_dvr": "#!/bin/sh\n",
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
            }
        )

        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("protected artifact check passed", result.stdout)

    def test_rejects_artifact_without_protected_version_info(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
            },
            include_version=False,
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("no protected version info", result.stderr)

    def test_rejects_unprotected_version_info(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
                VERSION_MEMBER: json.dumps(
                    {
                        "schema": "sesame-dvr-version-v1",
                        "protected": False,
                        "anchor": {"required": False},
                    }
                ),
            },
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("version info is not protected", result.stderr)

    def test_rejects_source_files(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
                "sesame_dvr/lib/sesame_dvr.ex": "defmodule SesameDvr do\nend\n",
            }
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("forbidden source suffix .ex", result.stderr)

    def test_allows_otp_headers_from_include_erts_release(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
                "sesame_dvr/lib/inets-8.3.1.2/include/httpd.hrl": "-define(HTTPD, true).\n",
            }
        )

        self.assertEqual(result.returncode, 0, result.stderr)

    def test_rejects_protected_app_headers(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
                "sesame_dvr/lib/sesame_dvr-0.1.0/include/private.hrl": "-define(SECRET, true).\n",
            }
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("forbidden source suffix .hrl", result.stderr)

    def test_rejects_protected_app_beam_debug_chunks(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok"), ("Dbgi", b"debug")]
                )
            }
        )

        self.assertNotEqual(result.returncode, 0)
        self.assertIn("protected app BEAM debug chunks", result.stderr)

    def test_accepts_gzip_stripped_beam(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": gzip.compress(
                    fake_beam([("Code", b"ok")])
                )
            }
        )

        self.assertEqual(result.returncode, 0, result.stderr)

    def test_allows_dependency_beam_debug_chunks(self):
        result = self.run_checker(
            {
                "sesame_dvr/lib/sesame_dvr-0.1.0/ebin/Elixir.SesameDvr.beam": fake_beam(
                    [("Code", b"ok")]
                ),
                "sesame_dvr/lib/jason-1.4.4/ebin/Elixir.Jason.beam": fake_beam(
                    [("Code", b"ok"), ("Dbgi", b"debug")]
                ),
            }
        )

        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == "__main__":
    unittest.main()
