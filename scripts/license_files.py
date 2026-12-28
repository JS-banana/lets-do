"""Build and verify license/source notices for the Mac distribution."""
import re
import shutil
from zipfile import ZipFile

from sparkle import VERSION

LICENSE_NAMES = ("LICENSE", "LICENSE-MIT", "SOURCE.txt")


def source_notice(commit, clean):
    if commit is None and not clean:
        source = ("Local test build: no Git revision available. Do not distribute.\n"
                  "Build instructions: docs/RELEASING.md in the source archive.\n")
    elif not re.fullmatch(r"[0-9a-f]{40}", commit or ""):
        raise ValueError("No valid source commit for license notice.")
    elif not clean:
        source = ("Local test build: uncommitted changes. Do not distribute.\n"
                  f"Base commit: {commit}\n")
    else:
        repository = "https://github.com/JS-banana/lets-do"
        source = (f"Corresponding source: {repository}/archive/{commit}.tar.gz\n"
                  f"Build instructions: {repository}/blob/{commit}/docs/RELEASING.md\n"
                  f"Source commit: {commit}\n")
    return (
        "Let's Do — Copyright (c) 2026 JS-banana\n"
        "Project code: GNU AGPL-3.0-only (LICENSE).\n"
        "Previously MIT-licensed versions retain their original terms (LICENSE-MIT).\n"
        "This program comes WITHOUT ANY WARRANTY, to the extent permitted by law.\n"
        f"{source}"
        "Bundled fonts: SIL OFL 1.1; see the respective *-OFL.txt resources.\n"
        f"Sparkle source: https://github.com/sparkle-project/Sparkle/tree/{VERSION}\n"
        "Sparkle and its dependencies retain their original notices (Sparkle-LICENSE in Update.app).\n"
    )


def write_notices(root, resources, commit, clean):
    for name in LICENSE_NAMES[:-1]:
        shutil.copy2(root / name, resources / name)
    (resources / "SOURCE.txt").write_text(source_notice(commit, clean), encoding="utf-8")


def verify_archive_notices(archive, resources, app_name):
    with ZipFile(archive) as zipped:
        for name in LICENSE_NAMES:
            expected = (resources / name).read_bytes()
            for path in (name, f"{app_name}/Contents/Resources/{name}"):
                if zipped.read(path) != expected:
                    raise ValueError(f"Missing or changed license notice in ZIP: {path}")
