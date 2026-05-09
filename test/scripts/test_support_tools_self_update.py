#!/usr/bin/env python3

import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
INSTALLER = ROOT / "scripts" / "install-protected-artifact.sh"
UPDATER = ROOT / "scripts" / "sesame-dvr-update.sh"


class SupportToolsSelfUpdateTest(unittest.TestCase):
    def test_installer_refreshes_support_tools_during_real_install(self):
        script = INSTALLER.read_text(encoding="utf-8")

        self.assertIn('UPDATER_PATH="/usr/local/sbin/sesame-dvr-update"', script)
        self.assertIn("install_support_tools()", script)
        self.assertIn(
            'install_support_tool_from_url "sesame-dvr-update" "$UPDATER_URL" "$UPDATER_PATH"',
            script,
        )
        self.assertIn('bash -n "$downloaded"', script)
        self.assertIn("--no-install-support-tools", script)

        install_release = script.index("install_release_files")
        install_support = script.index("install_support_tools", install_release)
        restart = script.index('write_update_stage "restarting"', install_support)
        self.assertLess(install_release, install_support)
        self.assertLess(install_support, restart)

    def test_updater_passes_support_tools_base_url_to_installer(self):
        script = UPDATER.read_text(encoding="utf-8")

        self.assertIn("SUPPORT_TOOLS_BASE_URL", script)
        self.assertIn("--support-tools-base-url", script)
        self.assertIn('support_tool_args+=(--support-tools-base-url "${INSTALLER_URL%/*}")', script)
        self.assertIn('"${support_tool_args[@]}"', script)


if __name__ == "__main__":
    unittest.main()
