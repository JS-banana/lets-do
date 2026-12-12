#!/usr/bin/env python3
"""Validate a release tag, build certificate-free Mac assets, or publish verified assets."""
import argparse
import base64
import datetime
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from typing import NamedTuple

import mac_update_feed as feed


ROOT = Path(__file__).resolve().parents[1]
REWRITTEN_RELEASES = ROOT / "scripts" / "release-history-rewrite.json"
VERSION_TAG = re.compile(r"v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)")
BUILD_NUMBER = re.compile(r"[1-9][0-9]*")
BUILD_ANNOTATION = "Let's Do release build: "
ACTIONS_BOT_ID = 41898282  # github-actions[bot] on github.com


class ReleaseVersion(NamedTuple):
    tag: str
    build_number: str
    override: bool = False


parser = argparse.ArgumentParser(description=__doc__)
commands = parser.add_subparsers(dest="command", required=True)
plan_command = commands.add_parser("plan", help="Resolve a candidate from a successful main CI commit.")
plan_command.add_argument("--commit", required=True)
feed_command = commands.add_parser("plan-feed", help="Check whether the public Latest release needs a signed feed.")
feed_command.add_argument("--release-id", type=int, help="Only consider this published release event.")
for name in ("validate", "package", "prepare", "publish"):
    command = commands.add_parser(name)
    command.add_argument("--tag", required=True)
    command.add_argument("--commit", help="Require this immutable commit, as resolved by the validation job.")
    if name in ("package", "prepare"):
        command.add_argument("--asset-dir", type=Path, default=Path("dist"))
        command.add_argument("--build-number", help="Build number resolved by the workflow.")
    elif name == "publish":
        command.add_argument("--manifest-sha256", required=True, help="SHA256 of the candidate manifest used for runtime acceptance.")
        command.add_argument("--make-latest", action="store_true", help="Publish as a regular release and set it as Latest.")
        command.add_argument("--published-id", type=int, help="Only synchronize an already public Latest release with this ID.")
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
logs = ROOT / ".build" / "release" / stamp
log_index = 0


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(name, command, *, allowed_failure=False):
    global log_index
    log_index += 1
    log = logs / f"{log_index:02d}-{name}.log"
    # Keep raw tool output in local logs, outside the release asset allowlist.
    try:
        result = subprocess.run(command, cwd=ROOT, capture_output=True, text=True)
    except OSError:
        raise RuntimeError(f"{name} could not start; required runner tools are missing.") from None
    diagnostic = result.stdout + "\n--- stderr ---\n" + result.stderr
    token = os.environ.get("GH_TOKEN")
    if token:
        diagnostic = diagnostic.replace(token, "[redacted]")
    log.write_text(diagnostic)
    if result.returncode and not allowed_failure:
        print(f"{name}: {diagnostic[-4000:]}", file=sys.stderr)
    require(result.returncode == 0 or allowed_failure, f"{name} failed; raw logs remain local and are not published.")
    return result


def remote_refs(*patterns):
    output = run("remote-refs", ["git", "ls-remote", "origin", *patterns]).stdout
    return {ref: sha for sha, ref in (line.split() for line in output.splitlines())}


def tag_commit(refs, tag):
    ref = f"refs/tags/{tag}"
    return refs.get(ref + "^{}", refs.get(ref))


def source_version(commit):
    require(re.fullmatch(r"[0-9a-f]{40}", commit or ""), "Use the full SHA of a main commit.")
    ancestry = run("main-ancestor", ["git", "merge-base", "--is-ancestor", commit, "refs/remotes/origin/main"],
                   allowed_failure=True)
    require(ancestry.returncode == 0, "The candidate commit must belong to origin/main.")
    config = run("source-version", ["git", "show", f"{commit}:Config/Base.xcconfig"]).stdout
    versions = re.findall(r"^MARKETING_VERSION[ \t]*=[ \t]*(\S+)[ \t]*$", config, re.MULTILINE)
    builds = re.findall(r"^CURRENT_PROJECT_VERSION[ \t]*=[ \t]*(\S+)[ \t]*$", config, re.MULTILINE)
    require(len(versions) == 1 and VERSION_TAG.fullmatch("v" + versions[0]),
            "Config/Base.xcconfig must define one numeric MARKETING_VERSION.")
    require(len(builds) == 1 and BUILD_NUMBER.fullmatch(builds[0]),
            "Config/Base.xcconfig must define one positive integer CURRENT_PROJECT_VERSION.")
    return ReleaseVersion("v" + versions[0], builds[0])


def tagged_version(refs, tag, commit):
    require(tag_commit(refs, tag) == commit, "The remote tag is missing or points at a different commit.")
    source = source_version(commit)
    ref = f"refs/tags/{tag}"
    if ref + "^{}" in refs:
        annotation = run("read-tag", ["git", "cat-file", "tag", refs[ref]]).stdout
        header, _, message = annotation.partition("\n\n")
        if message.startswith(BUILD_ANNOTATION):
            build_number = message.removeprefix(BUILD_ANNOTATION).strip()
            require(header.splitlines()[:3] == [f"object {commit}", "type commit", f"tag {tag}"] and
                    BUILD_NUMBER.fullmatch(build_number), "The release tag has invalid build metadata.")
            return ReleaseVersion(tag, build_number, override=True)
    require(source.tag == tag, "A tag without release build metadata must match MARKETING_VERSION at its commit.")
    return source


def version_parts(tag):
    return tuple(map(int, VERSION_TAG.fullmatch(tag).groups()))


def report_skip(message):
    print(message, file=sys.stderr)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(summary).open("a") as stream:
            stream.write(f"## No new Mac candidate\n\n{message}\n")


def plan_candidate(commit):
    source = source_version(commit)
    refs = remote_refs("refs/heads/main", "refs/tags/v*")
    tags = sorted((ref.removeprefix("refs/tags/") for ref in refs
                   if VERSION_TAG.fullmatch(ref.removeprefix("refs/tags/"))), key=version_parts, reverse=True)
    for tag in tags:
        if tag_commit(refs, tag) == commit:
            return tagged_version(refs, tag, commit)
    if refs.get("refs/heads/main") != commit:
        report_skip("Main has advanced. Its new tip needs its own successful CI before a candidate can be built.")
        return None
    if not tags:
        return ReleaseVersion(source.tag, source.build_number, override=True)
    latest = tagged_version(refs, tags[0], tag_commit(refs, tags[0]))
    major, minor, patch = version_parts(latest.tag)
    next_tag = source.tag if version_parts(source.tag) > (major, minor, patch) else f"v{major}.{minor}.{patch + 1}"
    build_number = str(max(int(source.build_number), int(latest.build_number) + 1))
    return ReleaseVersion(next_tag, build_number, override=True)


def validate_tag(tag, expected=None):
    require(VERSION_TAG.fullmatch(tag),
            "Use an existing tag such as v0.1.1, with no leading zeros or suffixes.")
    if os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch":
        require(os.environ.get("GITHUB_REF") == "refs/heads/main", "Run manual releases from main.")
    commit = run("resolve-tag", ["git", "rev-parse", "--verify", f"refs/tags/{tag}^{{commit}}"]).stdout.strip()
    require(not expected or commit == expected, "The tag changed after validation.")
    ref = f"refs/tags/{tag}"
    return commit, tagged_version(remote_refs(ref, ref + "^{}"), tag, commit)


def package(commit, version, asset_dir):
    require(sys.platform == "darwin", "Mac packaging requires a macOS runner.")
    require(run("head", ["git", "rev-parse", "HEAD"]).stdout.strip() == commit, "Check out the validated tag commit before packaging.")
    require(not run("clean-source", ["git", "status", "--porcelain"]).stdout.strip(), "Release source must be clean.")
    command = [sys.executable, "scripts/package-mac.py", "--output-dir", str(asset_dir.resolve())]
    if version.override:
        command.extend(["--version", version.tag[1:], "--build-number", version.build_number])
    run("package-mac", command)
    print("Certificate-free Mac DMG, ZIP, checksums and public manifest are ready.")


def repository():
    value = os.environ.get("GH_REPO", os.environ.get("GITHUB_REPOSITORY", ""))
    require(re.fullmatch(r"[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+", value), "Set GH_REPO to OWNER/REPO.")
    require(os.environ.get("GH_TOKEN"), "Release uploads and publication require GITHUB_TOKEN in GH_TOKEN.")
    return value


def release_info(repo, tag):
    # GET /releases/tags/{tag} omits drafts; authenticated listing includes them.
    pages = json.loads(run("find-release", ["gh", "api", "--paginate", "--slurp",
        f"repos/{repo}/releases?per_page=100"]).stdout)
    matches = [release for page in pages for release in page if release.get("tag_name") == tag]
    require(len(matches) <= 1, "More than one release matches this tag.")
    return matches[0] if matches else None


def asset_names(tag):
    stem = f"lets-do-{tag[1:]}-macos-universal"
    return [stem + ".dmg", stem + ".zip", "release-manifest.json", "SHA256SUMS"]


def matches_rewritten_release_source(tag, commit, source_commit, manifest_sha256):
    if not REWRITTEN_RELEASES.is_file():
        return False
    records = json.loads(REWRITTEN_RELEASES.read_text())
    return records.get(tag) == {
        "rewrittenCommit": commit,
        "sourceCommit": source_commit,
        "manifestSHA256": manifest_sha256,
    }


def verify_assets(version, commit, asset_dir, *, existing_release=False):
    tag = version.tag
    names = asset_names(tag)
    require(asset_dir.is_dir() and {path.name for path in asset_dir.iterdir()} == set(names),
            "Release assets must be exactly DMG, ZIP, manifest and SHA256SUMS.")
    assets = [asset_dir / name for name in names]
    require(all(path.is_file() and not path.is_symlink() and path.stat().st_size > 0 for path in assets),
            "An asset is missing, empty or a symlink.")
    manifest_path = asset_dir / "release-manifest.json"
    manifest_bytes = manifest_path.read_bytes()
    manifest = json.loads(manifest_bytes)
    manifest_sha256 = hashlib.sha256(manifest_bytes).hexdigest()
    source_commit = manifest.get("sourceCommit")
    # A history rewrite changes the tag's commit ID. A downloaded original
    # manifest can retain its source ID for an exact, recorded release.
    source_matches = source_commit == commit or (existing_release and matches_rewritten_release_source(
        tag, commit, source_commit, manifest_sha256))
    require(source_matches and manifest.get("version") == tag[1:] and
            manifest.get("build") == version.build_number and
            manifest.get("sourceIsClean") is True and manifest.get("configuration") == "MacDistribution" and
            manifest.get("notarized") is False and manifest.get("widgetIncluded") is True and
            manifest.get("cloudEnabled") is False and manifest.get("signatureType") == "ad-hoc",
            "The manifest does not match the validated source and certificate-free Widget configuration.")
    require(manifest.get("architectures") == {"app": ["arm64", "x86_64"], "widget": ["arm64", "x86_64"]} and
            manifest.get("verification") == {"strictDeepSignature": True, "certificateAbsent": True,
                "sharedGroupEntitlementsAbsent": True, "getTaskAllowAbsent": True, "debugDylibsAbsent": True,
                "widgetPresent": True, "widgetSandboxEnabled": True, "modelResourcesPresent": True,
                "intentMetadataPresent": True, "distributionIdentitiesMatched": True, "dmgVerified": True},
            "The app and Widget package verification is incomplete.")
    hashes = {path.name: manifest_sha256 if path == manifest_path else hashlib.sha256(path.read_bytes()).hexdigest()
              for path in assets}
    expected_sums = "".join(f"{hashes[name]}  {name}\n" for name in names[:3])
    require((asset_dir / "SHA256SUMS").read_text() == expected_sums, "Release checksums do not match the assets.")
    require(manifest.get("artifacts") == [{"name": name, "sha256": hashes[name],
            "bytes": (asset_dir / name).stat().st_size} for name in names[:2]],
            "The manifest's archive hashes or sizes do not match.")
    # Check the tagged source as well as the manifest so an update-capable
    # candidate cannot accidentally be published as a legacy manual install.
    source = run("check-updater-source", ["git", "ls-tree", "--name-only", commit, "scripts/sparkle.py"]).stdout
    if source or "sparklePublicEDKey" in manifest:
        feed.candidate_key(assets[1], manifest, repository())
    return assets, hashes, source_commit


def verify_uploaded(release, assets, hashes):
    actual = {asset["name"]: asset for asset in release["assets"]}
    require(set(actual) == {path.name for path in assets}, "Draft asset names are incomplete.")
    for path in assets:
        asset = actual[path.name]
        require(asset.get("state") == "uploaded" and asset.get("size") == path.stat().st_size and
                (not asset.get("digest") or asset["digest"] == "sha256:" + hashes[path.name]),
                "A draft asset is incomplete or does not match its local hash.")


def download_candidate(repo, version, commit, candidate):
    tag = version.tag
    require({asset["name"] for asset in candidate["assets"]} == set(asset_names(tag)), "Candidate assets are incomplete.")
    asset_dir = logs / "candidate-assets"
    asset_dir.mkdir()
    command = ["gh", "release", "download", tag, "--repo", repo, "--dir", str(asset_dir)]
    for name in asset_names(tag):
        command.extend(["--pattern", name])
    run("download-candidate", command)
    assets, hashes, source_commit = verify_assets(version, commit, asset_dir, existing_release=True)
    verify_uploaded(candidate, assets, hashes)
    return hashes, source_commit


def report_candidate(release, version, commit, manifest_sha256, *, source_commit=None):
    tag = version.tag
    source_commit = source_commit if source_commit is not None else commit
    print(f"Candidate {tag} (build {version.build_number}): {release['html_url']}\n"
          f"Source commit: {source_commit}\nCandidate manifest SHA256: {manifest_sha256}")
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        guide = f"https://github.com/{repository()}/blob/{commit}/docs/MAC-DISTRIBUTION.md#候选资产验收"
        with Path(summary).open("a") as stream:
            stream.write(f"## Mac release candidate {tag}\n\n"
                         f"- [Download the four assets from the draft]({release['html_url']})\n"
                         f"- Build number `{version.build_number}`\n"
                         f"- Source commit `{source_commit}`\n"
                         f"- Manifest SHA256 `{manifest_sha256}`\n\n"
                         f"Use the [Mac acceptance checklist]({guide}) before publishing.\n")


def create_candidate_tag(repo, version, commit):
    tag = version.tag
    endpoint = f"repos/{repo}/git"
    tag_object = json.loads(run("create-tag-object", ["gh", "api", "--method", "POST", f"{endpoint}/tags",
        "-f", f"tag={tag}", "-f", f"message={BUILD_ANNOTATION}{version.build_number}",
        "-f", f"object={commit}", "-f", "type=commit",
        "-f", "tagger[name]=github-actions[bot]",
        "-f", "tagger[email]=41898282+github-actions[bot]@users.noreply.github.com"]).stdout)
    object_sha = tag_object.get("sha", "")
    require(re.fullmatch(r"[0-9a-f]{40}", object_sha), "GitHub did not return a valid tag object.")
    ref = f"refs/tags/{tag}"
    try:
        run("create-tag-ref", ["gh", "api", "--method", "POST", f"{endpoint}/refs",
                               "-f", f"ref={ref}", "-f", f"sha={object_sha}"])
    except RuntimeError:
        if remote_refs(ref).get(ref) != object_sha:
            raise
    refs = remote_refs(ref, ref + "^{}")
    require(refs.get(ref) == object_sha and tag_commit(refs, tag) == commit,
            "GitHub did not confirm the tag at the expected commit.")
    return object_sha


def bind_draft_tag(endpoint, draft, tag):
    require(draft.get("draft") is True, "The release must remain a draft until runtime acceptance.")
    if draft.get("tag_name") == tag:
        return draft
    require(re.fullmatch(r"untagged-[0-9a-f]+", draft.get("tag_name") or ""),
            "The draft is associated with a different tag.")
    bound = json.loads(run("bind-draft-tag", ["gh", "api", "--method", "PATCH", endpoint,
        "-f", f"tag_name={tag}", "-F", "draft=true"]).stdout)
    require(bound.get("id") == draft["id"] and bound.get("tag_name") == tag and bound.get("draft") is True,
            "GitHub did not bind the draft to the expected tag.")
    return bound


def changelog_entry(text, tag):
    """Only include the exact version, never the next draft or an adjacent patch."""
    sections = re.split(r"^##[ \t]+(.+?)\s*$", text, flags=re.MULTILINE)
    matches = [body.strip() for title, body in zip(sections[1::2], sections[2::2]) if title == tag[1:]]
    require(len(matches) <= 1, f"Duplicate entry in CHANGELOG.md for {tag}.")
    return matches[0] if matches else ""


def tagged_entry(commit, tag):
    # The feed and the GitHub draft must use the same immutable source,
    # even when main has moved or the release body was edited on GitHub.
    changelog = run("read-changelog", ["git", "show", f"{commit}:CHANGELOG.md"], allowed_failure=True)
    if changelog.returncode:
        return ""  # Historical tags without a changelog.
    entry = changelog_entry(changelog.stdout, tag)
    if entry:
        return entry
    # Automatic patch tags can advance beyond MARKETING_VERSION. Fall back
    # to the exact squash commit, never to the previous release's changes.
    subject = run("read-release-subject", ["git", "show", "-s", "--format=%s", commit]).stdout.strip()
    subject = re.sub(r"^[a-z][a-z0-9-]*(?:\([^)]+\))?!?:\s+", "", subject)
    return "- " + subject if subject else ""


def release_notes(repo, version, commit):
    entry = tagged_entry(commit, version.tag)
    root = f"https://github.com/{repo}/blob/{commit}"
    notes = [entry] if entry else []
    notes += [
        "### 安装与更新 · Install or update",
        "macOS 14+ · Apple silicon & Intel",
        "在应用菜单点「检查更新…」，或下载 DMG，将 Let’s Do 拖到「应用程序」。ZIP 内为同一应用。"
        f"首次打开受阻时请参考[安装指南]({root}/docs/USAGE.md#安装与首次打开)。",
        "Use Check for Updates in the app menu or drag Let’s Do from the DMG into Applications. "
        "The ZIP contains the same app. This ad hoc signed preview is not notarized. "
        "macOS may require approval in System Settings → Privacy & Security.",
        f"Build `{version.build_number}` · [Source](https://github.com/{repo}/commit/{commit}) · "
        "Verify downloads with `SHA256SUMS`.",
    ]
    return "\n\n".join(notes) + "\n"


def prepare(version, commit, asset_dir):
    tag = version.tag
    repo = repository()
    assets, hashes, _ = verify_assets(version, commit, asset_dir)
    existing = release_info(repo, tag)
    ref = f"refs/tags/{tag}"
    refs = remote_refs(ref, ref + "^{}")
    object_sha = refs.get(ref)
    if object_sha is not None:
        require(tag_commit(refs, tag) == commit,
                "Another commit has this version. Rerun all jobs to resolve the candidate again.")
        require(tagged_version(refs, tag, commit) == version, "The tag changed after packaging.")
    if existing is not None:
        require(object_sha is not None, "The existing release has a missing tag.")
        if existing["draft"]:
            existing_hashes, source_commit = download_candidate(repo, version, commit, existing)
            report_candidate(existing, version, commit, existing_hashes["release-manifest.json"],
                             source_commit=source_commit)
        else:
            print(f"Release {tag} is already published: {existing['html_url']}")
        return
    if object_sha is None:
        require(os.environ.get("GITHUB_EVENT_NAME") == "workflow_run" and version.override,
                "The remote tag is missing.")
        current = plan_candidate(commit)
        if current is None:
            return
        require(current == version, "The candidate version changed. Rerun all jobs to resolve it again.")
        object_sha = create_candidate_tag(repo, version, commit)
    endpoint = f"repos/{repo}/releases"
    notes = release_notes(repo, version, commit)
    release_id = None
    complete = False
    try:
        payload = logs / "draft.json"
        payload.write_text(json.dumps({"tag_name": tag,
            "name": f"Let's Do {tag} (preview)", "body": notes,
            "draft": True, "prerelease": True, "make_latest": "false"}))
        created = json.loads(run("create-draft", ["gh", "api", "--method", "POST", endpoint,
                                                "--input", str(payload)]).stdout)
        release_id = created["id"]
        draft_endpoint = f"{endpoint}/{release_id}"
        bind_draft_tag(draft_endpoint, created, tag)
        run("upload-assets", ["gh", "release", "upload", tag, "--repo", repo] + [str(path) for path in assets])
        uploaded = json.loads(run("uploaded-assets", ["gh", "api", draft_endpoint]).stdout)
        uploaded = bind_draft_tag(draft_endpoint, uploaded, tag)
        verify_uploaded(uploaded, assets, hashes)
        require(remote_refs(ref).get(ref) == object_sha, "The remote tag is missing or moved.")
        complete = True
        report_candidate(uploaded, version, commit, hashes["release-manifest.json"])
    finally:
        if release_id is not None and not complete:
            current = run("failed-draft-details", ["gh", "api", f"{endpoint}/{release_id}"], allowed_failure=True)
            if current.returncode == 0 and json.loads(current.stdout).get("draft") is True:
                run("delete-failed-draft", ["gh", "api", "--method", "DELETE", f"{endpoint}/{release_id}"], allowed_failure=True)


def latest_release(repo):
    result = run("read-latest", ["gh", "api", f"repos/{repo}/releases/latest"], allowed_failure=True)
    if result.returncode:
        if result.stdout and json.loads(result.stdout).get("status") == "404":
            return None
        raise RuntimeError("Could not read the Latest release from GitHub.")
    return json.loads(result.stdout)


def feed_commit_message(tag, manifest_sha256):
    return f"chore(release): publish update for {tag}\n\nCandidate-manifest-sha256: {manifest_sha256}"


def matches_feed_receipt(message, tag, manifest_sha256):
    # Existing feed commits used this receipt before adopting Conventional Commits.
    legacy = f"Publish update for {tag}\n\nCandidate manifest SHA256: {manifest_sha256}"
    return message in (feed_commit_message(tag, manifest_sha256), legacy)


def uploaded_manifest_sha256(candidate):
    # The release publisher can edit notes. Only CI uploads authorize signing.
    assets = {asset["name"]: asset for asset in candidate["assets"]}
    require(candidate.get("author", {}).get("id") == ACTIONS_BOT_ID and
            set(assets) == set(asset_names(candidate["tag_name"])) and
            all(asset.get("uploader", {}).get("id") == ACTIONS_BOT_ID and asset.get("state") == "uploaded"
                for asset in assets.values()), "Latest must be the candidate created and uploaded by GitHub Actions.")
    digest = assets["release-manifest.json"].get("digest") or ""
    require(re.fullmatch(r"sha256:[0-9a-f]{64}", digest), "GitHub did not provide the candidate manifest SHA256.")
    return digest.removeprefix("sha256:")


def plan_feed(repo, release_id):
    latest = latest_release(repo)
    if latest is None or (release_id is not None and latest["id"] != release_id):
        print("No matching Latest release.", file=sys.stderr)
        return
    tag = latest["tag_name"]
    require(latest["draft"] is False and latest["prerelease"] is False, "Expected a public stable release.")
    commit, _ = validate_tag(tag)
    if not run("check-updater-source", ["git", "ls-tree", "--name-only", commit, "scripts/sparkle.py"]).stdout:
        print(f"{tag} predates in-app updates.", file=sys.stderr)
        return

    manifest_sha256 = uploaded_manifest_sha256(latest)
    # The read-only job uses a fresh full checkout. Only start a signing runner
    # when the feed tip does not already record this exact candidate.
    receipt = run("check-feed-tip", ["git", "for-each-ref", "--format=%(contents)",
                                     f"refs/remotes/origin/{feed.BRANCH}"]).stdout.strip()
    if matches_feed_receipt(receipt, tag, manifest_sha256):
        print(f"The signed feed already contains {tag}.", file=sys.stderr)
        return
    print(f"tag={tag}\ncommit={commit}\nrelease_id={latest['id']}\nmanifest_sha256={manifest_sha256}")


def stage_stable_feed(repo, version, commit, private_key, manifest_sha256):
    """Prepare the signed Git tree for the verified candidate."""
    ref = "refs/heads/" + feed.BRANCH
    base = remote_refs(ref).get(ref)
    assets = logs / "candidate-assets"
    manifest = json.loads((assets / "release-manifest.json").read_bytes())
    if "sparklePublicEDKey" not in manifest:
        require(base is None, "A legacy candidate cannot replace Latest after in-app updates have started.")
        return None

    archive = assets / asset_names(version.tag)[1]
    key = feed.candidate_key(archive, manifest, repo)
    previous = None
    if base:
        blob = json.loads(run("read-stable-feed", ["gh", "api",
                              f"repos/{repo}/contents/{feed.FILE}?ref={base}"]).stdout)
        require(blob.get("type") == "file" and blob.get("encoding") == "base64", "Invalid existing appcast.")
        previous = base64.b64decode(blob["content"])
    tool_dir = run("prepare-sparkle", [sys.executable, "scripts/sparkle.py"]).stdout.strip()
    entry = tagged_entry(commit, version.tag)
    content = feed.signed_feed(Path(tool_dir) / "bin/sign_update", private_key, archive, key, version, repo,
                               logs, previous, entry=entry)
    git = f"repos/{repo}/git"
    message = feed_commit_message(version.tag, manifest_sha256)
    if content == previous:
        old_message = run("read-feed-message", ["gh", "api", f"{git}/commits/{base}", "--jq", ".message"]).stdout.strip()
        if matches_feed_receipt(old_message, version.tag, manifest_sha256):
            return base, base

    # This branch contains only the generated feed. An orphan first commit
    # works without a pre-created branch, Pages configuration, or a deploy key.
    tree_file = logs / "feed-tree.json"
    tree_request = {"tree": [{"path": feed.FILE, "type": "blob", "mode": "100644", "content": content.decode()}]}
    if base:
        tree_request["base_tree"] = run("read-feed-tree", ["gh", "api", f"{git}/commits/{base}",
                                                          "--jq", ".tree.sha"]).stdout.strip()
    tree_file.write_text(json.dumps(tree_request))
    tree = json.loads(run("stage-feed-tree", ["gh", "api", f"{git}/trees", "--input", str(tree_file)]).stdout)
    commit_file = logs / "feed-commit.json"
    commit_file.write_text(json.dumps({"message": message, "tree": tree["sha"],
                                      "parents": [base] if base else []}))
    commit = json.loads(run("stage-feed-commit", ["gh", "api", f"{git}/commits", "--input", str(commit_file)]).stdout)
    require(re.fullmatch(r"[0-9a-f]{40}", commit.get("sha", "")), "Invalid staged update feed commit.")
    return base, commit["sha"]


def advance_stable_feed(repo, staged):
    base, commit = staged
    ref = "refs/heads/" + feed.BRANCH
    if commit == base:
        require(remote_refs(ref).get(ref) == base, "The signed feed changed during this retry.")
        return
    # PATCH without force rejects any competing commit based on the same tip.
    endpoint = f"repos/{repo}/git/refs"
    if base:
        run("advance-feed", ["gh", "api", "--method", "PATCH", f"{endpoint}/heads/{feed.BRANCH}",
                             "-f", f"sha={commit}", "-F", "force=false"])
    else:
        run("create-feed", ["gh", "api", "--method", "POST", endpoint, "-f", f"ref={ref}", "-f", f"sha={commit}"])
    require(remote_refs(ref).get(ref) == commit, "The published update feed could not be confirmed.")


def publish(version, commit, manifest_sha256, make_latest, private_key, published_id=None):
    require(re.fullmatch(r"[0-9a-f]{64}", manifest_sha256), "Provide the SHA256 of the runtime-verified candidate manifest.")
    tag = version.tag
    repo = repository()
    ref = f"refs/tags/{tag}"
    refs = remote_refs(ref, ref + "^{}")
    require(tagged_version(refs, tag, commit) == version, "The release version changed before publication.")
    if published_id is None:
        candidate = release_info(repo, tag)
    else:
        require(make_latest, "Feed synchronization requires a Latest release.")
        candidate = latest_release(repo)
        if candidate is None or candidate["id"] != published_id:
            print("Latest changed while this synchronization was queued.")
            return
        require(candidate["tag_name"] == tag and candidate["draft"] is False and candidate["prerelease"] is False,
                "The selected Latest release must already be public and stable.")
        require(uploaded_manifest_sha256(candidate) == manifest_sha256, "The candidate manifest changed before signing.")
    require(candidate is not None, "An existing release candidate is required.")
    hashes, _ = download_candidate(repo, version, commit, candidate)
    require(hashes["release-manifest.json"] == manifest_sha256, "Candidate assets differ from the runtime-verified manifest.")
    staged_feed = stage_stable_feed(repo, version, commit, private_key, manifest_sha256) if make_latest else None
    current = release_info(repo, tag)
    require(current is not None and current.get("id") == candidate["id"] and current.get("draft") == candidate["draft"],
            "The candidate changed during verification.")
    fields = ("id", "name", "size", "digest", "state", "updated_at")
    identity = lambda release: sorted(tuple(str(asset.get(key)) for key in fields) for asset in release["assets"])
    require(identity(current) == identity(candidate), "Candidate assets changed during verification.")
    require(remote_refs(ref).get(ref) == refs[ref], "The remote tag changed during verification.")
    published = current
    prerelease = not make_latest
    if current["draft"]:
        endpoint = f"repos/{repo}/releases/{candidate['id']}"
        command = ["gh", "api", "--method", "PATCH", endpoint,
                   "-F", "draft=false", "-F", f"prerelease={str(prerelease).lower()}",
                   "-f", f"make_latest={str(make_latest).lower()}"]
        if make_latest and current.get("name") == f"Let's Do {tag} (preview)":
            command.extend(["-f", f"name=Let's Do {tag}"])
        published = json.loads(run("publish-release", command).stdout)
    require(published.get("id") == candidate["id"] and published.get("tag_name") == tag and
            published.get("draft") is False and published.get("prerelease") is prerelease and
            identity(published) == identity(candidate),
            "GitHub did not confirm the requested publication state.")
    require(remote_refs(ref).get(ref) == refs[ref], "The remote tag changed during publication.")
    if make_latest:
        latest = latest_release(repo)
        require(latest and latest["id"] == published["id"] and identity(latest) == identity(candidate),
                "GitHub did not confirm these release assets as Latest.")
    if staged_feed:
        advance_stable_feed(repo, staged_feed)
    mode = "Latest" if make_latest else "a prerelease"
    message = f"{tag} is public as {mode} with the same four runtime-verified assets."
    print(message)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(summary).open("a") as stream:
            stream.write(f"## Mac release published\n\n{message}\n\n[Open release]({published['html_url']})\n")


def print_candidate_outputs(version, commit):
    print(f"tag={version.tag}\ncommit={commit}\nbuild_number={version.build_number}"
          f"\noverride={str(version.override).lower()}")


def main():
    args = parser.parse_args()
    logs.mkdir(parents=True, exist_ok=False)
    # Only the pinned Sparkle signer receives this value via standard input.
    private_key = os.environ.pop("SPARKLE_PRIVATE_ED_KEY", "").strip()
    if args.command == "plan-feed":
        plan_feed(repository(), args.release_id)
        return
    if args.command == "plan":
        version = plan_candidate(args.commit)
        if version is not None:
            if version.override:
                print_candidate_outputs(version, args.commit)
            else:
                report_skip(f"{version.tag} already tags this commit. Use the existing tag to prepare it again.")
        return

    automatic = os.environ.get("GITHUB_EVENT_NAME") == "workflow_run" and args.command in ("package", "prepare")
    if automatic:
        require(VERSION_TAG.fullmatch(args.tag) and BUILD_NUMBER.fullmatch(args.build_number or ""),
                "Use the version and build number resolved by the workflow.")
        resolved = args.commit
        source_version(resolved)
        version = ReleaseVersion(args.tag, args.build_number, override=True)
    else:
        resolved, version = validate_tag(args.tag, args.commit)
        if args.command in ("package", "prepare") and args.build_number is not None:
            require(args.build_number == version.build_number, "The build number changed after validation.")
    if args.command == "validate":
        print_candidate_outputs(version, resolved)
    elif args.command == "package":
        package(resolved, version, args.asset_dir)
    elif args.command == "prepare":
        prepare(version, resolved, args.asset_dir)
    else:
        publish(version, resolved, args.manifest_sha256, args.make_latest, private_key, args.published_id)


if __name__ == "__main__":
    try:
        main()
    except RuntimeError as error:
        # RuntimeError messages above are deliberately authored without raw command output.
        print("Release step failed: " + str(error), file=sys.stderr)
        sys.exit(1)
    except (Exception, KeyboardInterrupt):
        print("Release step failed. Check the tag/version/main ancestry and local .build/release logs. Raw logs are not release assets.", file=sys.stderr)
        sys.exit(1)
