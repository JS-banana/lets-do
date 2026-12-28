"""One list of source inputs for the local checks and the release manifest."""
import hashlib
import plistlib
from pathlib import Path
import subprocess


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_state(root):
    # A source archive may be unpacked inside an unrelated Git checkout.
    if not (root / ".git").exists():
        return None, False
    head = subprocess.run(["git", "rev-parse", "--verify", "HEAD"], cwd=root,
                          capture_output=True, text=True, check=True)
    status = subprocess.run(["git", "status", "--porcelain", "--untracked-files=normal"], cwd=root,
                            capture_output=True, text=True, check=True)
    return head.stdout.strip(), not status.stdout.strip()


def source_hashes(root):
    # Never walk derived data or user configuration. The hidden version pointer
    # is part of the Core Data model, just as much as each model's contents.
    paths = [root / "LICENSE", root / "LICENSE-MIT", root / "CHANGELOG.md"]
    for folder in ("App", "Config", "MacUpdater", "Shared", "Tests", "Todo.xcodeproj",
                   "Widgets", "scripts", ".github/workflows"):
        for path in (root / folder).rglob("*"):
            relative = path.relative_to(root / folder)
            if any(part in ("xcuserdata", "__pycache__") or
                   (part.startswith(".") and part != ".xccurrentversion") for part in relative.parts):
                continue
            if (path.suffix in (".swift", ".m", ".pbxproj", ".xcconfig", ".plist", ".entitlements",
                                ".xcscheme", ".py", ".yml", ".yaml", ".ttf", ".woff2") or
                    path.name.endswith("-OFL.txt") or path.name in ("contents", ".xccurrentversion", "release-history-rewrite.json") or
                    any(part.endswith(".xcassets") for part in relative.parts)):
                paths.append(path)
    return {str(path.relative_to(root)): sha256(path) for path in sorted(paths) if path.is_file()}


def current_model(root):
    pointer = root / "Shared/Model.xcdatamodeld/.xccurrentversion"
    version = plistlib.loads(pointer.read_bytes())["_XCCurrentVersionName"]
    if not (pointer.parent / version / "contents").is_file():
        raise ValueError("The selected Core Data model does not exist.")
    return Path(version).stem
