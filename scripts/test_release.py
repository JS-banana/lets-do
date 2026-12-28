"""Fast, offline checks for candidate metadata and the two download pages."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import re
from types import SimpleNamespace
import unittest
from unittest.mock import patch
from xml.etree import ElementTree as ET

from build_inputs import current_model, source_hashes, source_state
import mac_update_feed as feed
import release
from license_files import LICENSE_NAMES, source_notice, verify_archive_notices, write_notices
from sparkle import VERSION


ROOT = Path(__file__).resolve().parents[1]


class ReleaseTests(unittest.TestCase):
    def test_candidate_uses_the_larger_minor_version_and_increments_the_build(self):
        refs = {"refs/heads/main": "next", "refs/tags/v1.9.9": "last"}
        with patch.object(release, "remote_refs", return_value=refs), \
             patch.object(release, "tagged_version", return_value=release.ReleaseVersion("v1.9.9", "42")), \
             patch.object(release, "source_version", return_value=release.ReleaseVersion("v1.10.0", "32")):
            self.assertEqual(release.plan_candidate("next"), release.ReleaseVersion("v1.10.0", "43", True))

    def test_draft_uses_only_the_exact_entry_at_the_candidate_commit(self):
        text = "# Changes\n\n## 1.0.10\nFuture\n\n## 1.0.1\nSelected\n### Detail\nNotes\n\n## 1.0.0\nPast"
        version = release.ReleaseVersion("v1.0.1", "42")
        with patch.object(release, "run", return_value=SimpleNamespace(returncode=0, stdout=text)) as read:
            notes = release.release_notes("example/app", version, "abc")
        self.assertEqual(read.call_args.args[1][-1], "abc:CHANGELOG.md")
        self.assertIn("Selected\n### Detail\nNotes", notes)
        self.assertIn("Build `42`", notes)
        self.assertNotIn("Future", notes)
        self.assertNotIn("Past", notes)
        self.assertEqual(release.changelog_entry(text, "v1.0.2"), "")
        with self.assertRaisesRegex(RuntimeError, "Duplicate entry"):
            release.changelog_entry(text + "\n## 1.0.1\nDuplicate", version.tag)

    def test_old_tags_without_a_changelog_still_get_install_instructions(self):
        with patch.object(release, "run", return_value=SimpleNamespace(returncode=1)):
            notes = release.release_notes("example/app", release.ReleaseVersion("v0.1.0", "1"), "old")
        self.assertIn("SHA256SUMS", notes)
        self.assertIn("DMG", notes)

    def test_auto_incremented_patch_uses_the_correct_commit_when_no_entry_matches(self):
        responses = [SimpleNamespace(returncode=0, stdout="## 1.0.1\nPrevious notes"),
                     SimpleNamespace(stdout="fix(editor): preserve a draft when switching windows (#42)\n")]
        with patch.object(release, "run", side_effect=responses) as read:
            entry = release.tagged_entry("abc", "v1.0.2")
        self.assertEqual(read.call_args.args[1][-1], "abc")
        self.assertEqual(entry, "- preserve a draft when switching windows (#42)")
        item = ET.Element("item")
        feed.add_release_notes(item, "https://github.com/example/app/releases/tag/v1.0.2", entry)
        self.assertIn("preserve a draft", item.findtext("description"))
        self.assertNotIn("Previous notes", item.findtext("description"))

    def test_update_summary_is_plain_content_with_one_trusted_link(self):
        node = ET.Element("item")
        url = "https://github.com/example/app/releases/tag/v1.0.1"
        feed.add_release_notes(node, url, '- A & B\n- <img src="https://example.net">\n\n升级前请备份。')
        text = node.findtext("description")
        self.assertIn("<li>A &amp; B</li>", text)
        self.assertIn("&lt;img", text)
        self.assertNotIn("<img", text)
        self.assertIn("<p>升级前请备份。</p>", text)
        self.assertEqual(text.count("<a "), 1)
        self.assertIn(url, text)
        legacy = ET.Element("item")
        feed.add_release_notes(legacy, url, "")
        self.assertIn("查看 v1.0.1 的发行说明", legacy.findtext("description"))

    def test_legacy_updaters_receive_chinese_first_when_offered_051(self):
        # The 0.5.0 helper picks English even on a Chinese Mac when both nodes exist.
        entry = release.changelog_entry((ROOT / "CHANGELOG.md").read_text(), "v0.5.1")
        item = ET.Element("item")
        feed.add_release_notes(item, "https://github.com/example/app/releases/tag/v0.5.1", entry)
        self.assertEqual(len(item.findall("description")), 1)
        text = item.findtext("description")
        self.assertLess(text.index("手写体"), text.index("Handwriting"))
        self.assertIn("导出备份", text)
        self.assertIn("完整发行说明", text)

    def test_license_migration_preserves_exact_texts_and_source_reference(self):
        sources = source_hashes(ROOT)
        self.assertEqual(sources["LICENSE"], "0d96a4ff68ad6d4b6f1f30f713b18d5184912ba8dd389f86aa7710db079abcb0")
        self.assertEqual(sources["LICENSE-MIT"], "d912a6c1e5f7c390d65abea290fc9403b0c9bbf9046083f693962c4b10035522")
        commit = "f" * 40
        notice = source_notice(commit, True)
        self.assertIn(f"/archive/{commit}.tar.gz", notice)
        self.assertIn(f"Sparkle/tree/{VERSION}", notice)
        self.assertIn("AGPL-3.0-only", notice)
        self.assertNotIn("Local test build", notice)
        dirty = source_notice(commit, False)
        self.assertIn("Do not distribute", dirty)
        self.assertIn(f"Base commit: {commit}", dirty)
        self.assertNotIn("Corresponding source:", dirty)
        with self.assertRaises(ValueError):
            source_notice("main", True)

    def test_source_archive_has_no_release_identity_or_parent_commit(self):
        with TemporaryDirectory() as directory, patch("build_inputs.subprocess.run") as git:
            root = Path(directory)
            self.assertEqual(source_state(root), (None, False))
            git.assert_not_called()
            write_notices(ROOT, root, *source_state(root))
            notice = (root / "SOURCE.txt").read_text()
            self.assertIn("Do not distribute", notice)
            self.assertIn("AGPL-3.0-only", notice)
            self.assertNotIn("lets-do/archive/", notice)
            self.assertNotIn("Source commit:", notice)
            with self.assertRaises(ValueError):
                source_notice(None, True)

    def test_package_license_notices_are_required_at_both_zip_locations(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            resources = root / "Resources"
            resources.mkdir()
            archive = root / "app.zip"
            write_notices(ROOT, resources, "a" * 40, True)
            with ZipFile(archive, "w") as zipped:
                for name in LICENSE_NAMES:
                    zipped.write(resources / name, name)
                    zipped.write(resources / name, f"App.app/Contents/Resources/{name}")
            verify_archive_notices(archive, resources, "App.app")
            (resources / "SOURCE.txt").write_text("changed")
            with self.assertRaises(ValueError):
                verify_archive_notices(archive, resources, "App.app")

    def test_unchanged_upstream_fonts_and_licenses_are_build_inputs(self):
        sources = source_hashes(ROOT)
        fonts = {"Xiaolai-Regular.ttf": "e2f68daf0e72777a8cf58bc83de1b98634b251e537ddbfca24b0ae50d1802da2",
                 "Excalifont-Regular.woff2": "ee41ec4c06bfa0728665499de6f4b4019e7953119ab20b5aeb5917f1609c3b2a"}
        for name, digest in fonts.items():
            self.assertEqual(sources["App/Fonts/" + name], digest)
            license_path = "App/Fonts/" + name.split("-")[0] + "-OFL.txt"
            self.assertIn(license_path, sources)
            notice = (ROOT / license_path).read_text()
            self.assertIn("Copyright", notice)
            self.assertIn("SIL OPEN FONT LICENSE Version 1.1", notice)
            self.assertIn("DISCLAIMER", notice)

    def test_selected_model_matches_the_store_and_build_evidence(self):
        sources = source_hashes(ROOT)
        model = current_model(ROOT)
        self.assertIn("Shared/Model.xcdatamodeld/.xccurrentversion", sources)
        self.assertIn(f"Shared/Model.xcdatamodeld/{model}.xcdatamodel/contents", sources)
        self.assertIn(".github/workflows/release.yml", sources)
        self.assertIn("CHANGELOG.md", sources)
        session = (ROOT / "Shared/StoreSession.swift").read_text()
        self.assertRegex(session, rf"static let modelVersion = {model.removeprefix('ModelV')}\b")

    def test_marketing_version_has_release_notes(self):
        config = (ROOT / "Config/Base.xcconfig").read_text()
        version = re.search(r"^MARKETING_VERSION\s*=\s*(\S+)", config, flags=re.MULTILINE)[1]
        self.assertTrue(release.changelog_entry((ROOT / "CHANGELOG.md").read_text(), f"v{version}"))

    def test_both_readmes_link_to_the_same_local_screenshots(self):
        pages = []
        for name in ("README.md", "README.en.md"):
            text = (ROOT / name).read_text()
            targets = re.findall(r'(?:\]\(|(?:href|src|srcset)=")([^\s")]+)', text)
            local = {url.split("#", 1)[0] for url in targets if not url.startswith(("https://", "#"))}
            for path in local:
                with self.subTest(readme=name, path=path):
                    self.assertTrue((ROOT / path).is_file())
            pages.append({path for path in local if path.startswith("docs/images/")})
        self.assertTrue(pages[0])
        self.assertEqual(*pages)


if __name__ == "__main__":
    unittest.main()
