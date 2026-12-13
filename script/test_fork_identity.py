"""Guard fork-specific isolation when integrating upstream updates."""
import pathlib
import plistlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[1]


class ForkIdentityTests(unittest.TestCase):
    def test_plist_has_no_update_feed_or_key(self):
        with (ROOT / "resources/WinMux-Info.plist").open("rb") as stream:
            info = plistlib.load(stream)
        self.assertNotIn("SUEnableAutomaticChecks", info)
        self.assertNotIn("SUFeedURL", info)
        self.assertNotIn("SUPublicEDKey", info)

    def test_project_generates_only_fork_bundle_identifiers(self):
        project = (ROOT / "project.yml").read_text()
        package = (ROOT / "Package.swift").read_text()
        self.assertIn('executable(name: "winmuxx", targets: ["Cli"])', package)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: com.gfavaro.winmuxx\n", project)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: com.gfavaro.winmuxx.debug\n", project)
        self.assertNotIn("com.zimengxiong", project)
        self.assertNotIn("SUFeedURL", project)
        self.assertNotIn("SUPublicEDKey", project)

    def test_no_automatic_updater(self):
        # Sparkle was removed: no updater target, dependency or startup,
        # and updates are manual downloads only.
        package = (ROOT / "Package.swift").read_text()
        app = (ROOT / "Sources/WinMuxApp/WinMuxApp.swift").read_text()
        self.assertNotIn("Sparkle", package)
        self.assertNotIn("AutomaticUpdates", app)
        self.assertFalse((ROOT / "Sources/SparkleSupport/AutomaticUpdates.swift").exists())

    def test_fork_does_not_delete_upstream_login_items(self):
        login = (ROOT / "Sources/AppBundle/config/startAtLogin.swift").read_text()
        self.assertNotIn("removeItem", login)

    def test_cli_name_cannot_overwrite_app_on_case_insensitive_volumes(self):
        build = (ROOT / "script/fork-build.sh").read_text()
        self.assertIn('"$fork_app/Contents/MacOS/winmuxx-cli"', build)
        self.assertIn('"$fork_bin/winmuxx"', build)
        self.assertNotIn('"$fork_app/Contents/MacOS/winmuxx"', build)
        self.assertNotEqual("WinMuxX".casefold(), "winmuxx-cli".casefold())

    def test_fork_build_accepts_a_persistent_local_signing_identity(self):
        build = (ROOT / "script/fork-build.sh").read_text()
        self.assertIn('"${CODESIGN_IDENTITY:-}"', build)
        self.assertIn("winmux-gf/signing-identity", build)
        self.assertIn('codesign --force --deep --sign "$fork_signing_identity"', build)


if __name__ == "__main__":
    unittest.main()
