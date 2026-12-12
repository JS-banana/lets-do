"""Fast, offline checks for candidate metadata and the two download pages."""
from pathlib import Path
import re
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from build_inputs import current_model, source_hashes
import release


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
        for name in ("README.md", "README.zh.md"):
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
