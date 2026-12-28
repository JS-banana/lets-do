"""One list of source inputs for the local checks and the release manifest."""
import hashlib
import plistlib
from pathlib import Path


def sha256(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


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
