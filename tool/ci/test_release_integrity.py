#!/usr/bin/env python3
"""Guard the release-critical invariants that CI cannot exercise on a device.

Two bugs slipped through to the ``v0.4.0`` tag:

1. ``android/app/src/main/AndroidManifest.xml`` did not declare
   ``android.permission.INTERNET``. Only the ``debug``/``profile`` source sets
   did, so every *release* APK shipped without network access and the opt-in
   OTA updater, community preset hub and AI plugin downloads all failed with
   a ``SocketException`` (silently reported as "you are up to date").

2. ``app/CHANGELOG.md`` had no ``## [<version>]`` section for the tagged
   version, so the "Prepare release body from CHANGELOG" step aborted and the
   GitHub Release was never published.

Both are silent failures: the build is green, the tag exists, and the release
is simply missing or broken. These checks make them loud.
"""

from __future__ import annotations

import os
import re
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
APP = REPO_ROOT / "app"
PUBSPEC = APP / "pubspec.yaml"
MAIN_MANIFEST = APP / "android" / "app" / "src" / "main" / "AndroidManifest.xml"
DEBUG_MANIFEST = APP / "android" / "app" / "src" / "debug" / "AndroidManifest.xml"
PROFILE_MANIFEST = APP / "android" / "app" / "src" / "profile" / "AndroidManifest.xml"
CI_WORKFLOW = REPO_ROOT / ".github" / "workflows" / "ci.yml"
PRIVACY_POLICY = REPO_ROOT / "PRIVACY.md"
FASTLANE_FULL_DESCRIPTION = (
    REPO_ROOT / "fastlane" / "metadata" / "android" / "en-US" / "full_description.txt"
)
SCREENSHOT_DIR = (
    REPO_ROOT
    / "fastlane"
    / "metadata"
    / "android"
    / "en-US"
    / "images"
    / "phoneScreenshots"
)


def pubspec_version() -> str:
    text = PUBSPEC.read_text(encoding="utf-8")
    match = re.search(r"^version:\s*([0-9]+\.[0-9]+\.[0-9]+)", text, re.MULTILINE)
    assert match is not None, "app/pubspec.yaml has no version"
    return match.group(1)


def manifest_permissions(path: Path) -> set[str]:
    text = path.read_text(encoding="utf-8")
    return set(re.findall(r'android:name="(android\.permission\.[A-Z_]+)"', text))


class AndroidManifestTest(unittest.TestCase):
    def test_main_manifest_declares_internet(self) -> None:
        perms = manifest_permissions(MAIN_MANIFEST)
        self.assertIn(
            "android.permission.INTERNET",
            perms,
            "the release manifest must declare INTERNET — the OTA updater, "
            "community preset hub and AI plugin downloads are dead without it",
        )

    def test_main_manifest_declares_post_notifications(self) -> None:
        perms = manifest_permissions(MAIN_MANIFEST)
        self.assertIn(
            "android.permission.POST_NOTIFICATIONS",
            perms,
            "the background export notification needs POST_NOTIFICATIONS on "
            "Android 13+ (API 33)",
        )

    def test_main_manifest_declares_foreground_service_permissions(self) -> None:
        perms = manifest_permissions(MAIN_MANIFEST)
        for permission in (
            "android.permission.FOREGROUND_SERVICE",
            "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
            "android.permission.WAKE_LOCK",
        ):
            self.assertIn(
                permission,
                perms,
                f"the background export service needs {permission}",
            )

    def test_debug_and_profile_manifests_still_declare_internet(self) -> None:
        for path in (DEBUG_MANIFEST, PROFILE_MANIFEST):
            self.assertIn(
                "android.permission.INTERNET",
                manifest_permissions(path),
                f"{path} must keep INTERNET for the Dart VM service",
            )

    def test_manifest_does_not_request_blanket_storage(self) -> None:
        text = MAIN_MANIFEST.read_text(encoding="utf-8")
        self.assertNotIn(
            'android:name="android.permission.MANAGE_EXTERNAL_STORAGE"',
            text,
            "all-files access is not F-Droid/Play friendly",
        )


class ChangelogTest(unittest.TestCase):
    def assert_version_section(self, path: Path, version: str) -> None:
        text = path.read_text(encoding="utf-8")
        pattern = re.compile(rf"^## \[{re.escape(version)}\]", re.MULTILINE)
        self.assertIsNotNone(
            pattern.search(text),
            f"{path.relative_to(REPO_ROOT)} has no '## [{version}]' section — the "
            "GitHub Release job aborts on this",
        )

    def test_app_changelog_has_section_for_current_version(self) -> None:
        self.assert_version_section(APP / "CHANGELOG.md", pubspec_version())

    def test_root_changelog_has_section_for_current_version(self) -> None:
        self.assert_version_section(REPO_ROOT / "CHANGELOG.md", pubspec_version())

    def test_changelogs_agree_on_the_current_version(self) -> None:
        version = pubspec_version()
        for path in (APP / "CHANGELOG.md", REPO_ROOT / "CHANGELOG.md"):
            text = path.read_text(encoding="utf-8")
            self.assertIn(
                f"## [{version}]",
                text,
                f"{path} does not mention the current version {version}",
            )


class BetaChannelTest(unittest.TestCase):
    """The release workflow must be able to publish a beta.

    Before this, only a bare ``v<version>`` tag could produce a release:
    ``v0.4.1-beta.1`` failed the "tag matches pubspec version" check, so
    there was no way to ship a beta build to testers.
    """

    def setUp(self) -> None:
        self.text = CI_WORKFLOW.read_text(encoding="utf-8")

    def test_workflow_marks_a_suffixed_tag_as_a_prerelease(self) -> None:
        self.assertIn(
            "prerelease:",
            self.text,
            "the release job must set `prerelease` so beta tags publish to "
            "the pre-release channel",
        )

    def test_tag_check_tolerates_a_prerelease_suffix(self) -> None:
        self.assertIn(
            'TAG_BASE="${TAG%%-*}"',
            self.text,
            "the tag check must compare only the base version so "
            "v0.4.1-beta.1 can target pubspec 0.4.1",
        )

    def test_prerelease_skips_the_fdroid_metadata_check(self) -> None:
        self.assertIn(
            'PRERELEASE:-0',
            self.text,
            "the F-Droid metadata check must be skipped for a beta — the "
            "store metadata still describes the last stable version",
        )

    def test_release_body_uses_the_base_version_section(self) -> None:
        self.assertIn(
            'SECTION="${VERSION%%-*}"',
            self.text,
            "the release body must read the base version's changelog section",
        )


class PrivacyPolicyTest(unittest.TestCase):
    """The store listing needs a standalone, linked privacy policy."""

    def test_privacy_policy_exists(self) -> None:
        self.assertTrue(
            PRIVACY_POLICY.is_file(),
            "PRIVACY.md is required by the Play Store and by F-Droid's "
            "listing guidelines",
        )

    def test_privacy_policy_covers_the_required_sections(self) -> None:
        text = PRIVACY_POLICY.read_text(encoding="utf-8")
        for heading in (
            "What we collect",
            "What stays on your device",
            "Optional network access",
            "Android permissions",
            "Your rights",
            "Contact",
        ):
            self.assertIn(
                heading,
                text,
                f"PRIVACY.md is missing the '{heading}' section",
            )

    def test_privacy_policy_does_not_claim_a_data_collection(self) -> None:
        text = PRIVACY_POLICY.read_text(encoding="utf-8")
        self.assertIn(
            "Nothing.",
            text,
            "ApertureX collects no data — the policy must say so plainly",
        )

    def test_store_listing_links_the_privacy_policy(self) -> None:
        text = FASTLANE_FULL_DESCRIPTION.read_text(encoding="utf-8")
        self.assertIn(
            "PRIVACY.md",
            text,
            "the store listing must point at the privacy policy",
        )

    def test_readme_links_the_privacy_policy(self) -> None:
        text = (REPO_ROOT / "README.md").read_text(encoding="utf-8")
        self.assertIn(
            "PRIVACY.md",
            text,
            "the README must point at the privacy policy",
        )


class StoreScreenshotTest(unittest.TestCase):
    """The listing needs real screenshots; the capture tool must exist."""

    def test_capture_tool_exists_and_is_executable(self) -> None:
        script = REPO_ROOT / "tool" / "ci" / "capture_store_screenshots.sh"
        self.assertTrue(script.is_file(), f"missing {script}")
        self.assertTrue(
            os.access(script, os.X_OK),
            f"{script} must be executable",
        )

    def test_screenshot_directory_documents_how_to_capture(self) -> None:
        readme = SCREENSHOT_DIR / "README.md"
        self.assertTrue(readme.is_file(), f"missing {readme}")
        text = readme.read_text(encoding="utf-8")
        self.assertIn(
            "capture_store_screenshots.sh",
            text,
            "the screenshots README must point at the capture script",
        )


class RustToolchainTest(unittest.TestCase):
    """The engine must be built with a pinned rustc, not the drifting `stable`.

    Cargokit runs `rustup run <toolchain> cargo build` and defaults to the
    `stable` channel, so two release builds a month apart would embed
    different compiler output — the F-Droid APK would no longer match the
    published one byte for byte.
    """

    PINNED_VERSION_FILE = REPO_ROOT / "tool" / "ci" / "rust-toolchain-version"
    SETUP_SCRIPT = REPO_ROOT / "tool" / "ci" / "fdroid_rust_setup.sh"
    FDROID_METADATA = REPO_ROOT / "docs" / "fdroid-metadata.yml"

    def setUp(self) -> None:
        self.version = self.PINNED_VERSION_FILE.read_text(encoding="utf-8").strip()

    def test_pinned_version_file_exists(self) -> None:
        self.assertTrue(
            self.PINNED_VERSION_FILE.is_file(),
            f"missing {self.PINNED_VERSION_FILE}",
        )
        self.assertRegex(self.version, r"^\d+\.\d+\.\d+$")

    def test_cargokit_honours_the_environment_variable(self) -> None:
        builder = (
            REPO_ROOT
            / "app"
            / "rust_builder"
            / "cargokit"
            / "build_tool"
            / "lib"
            / "src"
            / "builder.dart"
        )
        text = builder.read_text(encoding="utf-8")
        self.assertIn(
            "CARGOKIT_TOOLCHAIN",
            text,
            "cargokit must read CARGOKIT_TOOLCHAIN, otherwise the pinned "
            "toolchain is ignored and `stable` is used",
        )

    def test_ci_passes_the_pinned_toolchain_to_cargokit(self) -> None:
        text = CI_WORKFLOW.read_text(encoding="utf-8")
        self.assertIn(
            "CARGOKIT_TOOLCHAIN:",
            text,
            "the release build must set CARGOKIT_TOOLCHAIN",
        )
        self.assertIn(
            "rust-toolchain-version",
            text,
            "CI must read the pinned version from tool/ci/rust-toolchain-version "
            "instead of hard-coding it",
        )

    def test_fdroid_recipe_installs_and_pins_the_toolchain(self) -> None:
        text = self.FDROID_METADATA.read_text(encoding="utf-8")
        self.assertIn(
            "tool/ci/fdroid_rust_setup.sh",
            text,
            "the F-Droid build must install the pinned toolchain",
        )
        self.assertIn(
            "CARGOKIT_TOOLCHAIN",
            text,
            "the F-Droid build must pass the pinned toolchain to cargokit",
        )

    def test_setup_script_exists_and_is_executable(self) -> None:
        self.assertTrue(self.SETUP_SCRIPT.is_file(), f"missing {self.SETUP_SCRIPT}")
        self.assertTrue(
            os.access(self.SETUP_SCRIPT, os.X_OK),
            f"{self.SETUP_SCRIPT} must be executable",
        )


class FdroidMetadataFormatTest(unittest.TestCase):
    """`fdroid lint` rejects metadata with trailing whitespace."""

    def test_metadata_has_no_trailing_whitespace(self) -> None:
        path = REPO_ROOT / "docs" / "fdroid-metadata.yml"
        offenders = [
            index
            for index, line in enumerate(
                path.read_text(encoding="utf-8").split("\n"), start=1
            )
            if line != line.rstrip()
        ]
        self.assertEqual(
            offenders,
            [],
            f"{path.name} has trailing whitespace on lines {offenders} — "
            "`fdroid lint --force-yamllint` rejects those",
        )

    def test_lint_script_exists_and_is_executable(self) -> None:
        script = REPO_ROOT / "tool" / "ci" / "lint_fdroid_metadata.sh"
        self.assertTrue(script.is_file(), f"missing {script}")
        self.assertTrue(
            os.access(script, os.X_OK),
            f"{script} must be executable",
        )


if __name__ == "__main__":
    unittest.main()
