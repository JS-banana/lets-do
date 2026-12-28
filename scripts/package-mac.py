#!/usr/bin/env python3
"""Build the certificate-free Mac app with native Widgets and create DMG/ZIP assets."""
import argparse
import base64
import datetime
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import sys
import zipfile

from build_inputs import current_model, sha256, source_hashes
from sparkle import distribution
from license_files import LICENSE_NAMES, write_notices, verify_archive_notices


ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser(description=__doc__)
destination = parser.add_mutually_exclusive_group()
destination.add_argument("--output", type=Path, help="DMG path; ZIP, manifest and checksums go beside it.")
destination.add_argument("--output-dir", type=Path, help="Release asset directory (default: an isolated .build directory).")
parser.add_argument("--version", help="Marketing version assigned by the release workflow.")
parser.add_argument("--build-number", help="Build number assigned by the release workflow.")
args = parser.parse_args()
if (args.version is None) != (args.build_number is None):
    parser.error("--version and --build-number must be supplied together.")
stamp = datetime.datetime.now(datetime.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
workspace = ROOT / ".build" / "packages" / stamp
workspace.mkdir(parents=True, exist_ok=False)
built_app = workspace / "DerivedData" / "Build" / "Products" / "MacDistribution" / "Let's Do.app"
config = (ROOT / "Config/Base.xcconfig").read_text()
version_match = re.search(r"^MARKETING_VERSION[ \t]*=[ \t]*(\S+)[ \t]*$", config, re.MULTILINE)
build_match = re.search(r"^CURRENT_PROJECT_VERSION[ \t]*=[ \t]*(\S+)[ \t]*$", config, re.MULTILINE)
version = args.version if args.version is not None else version_match.group(1) if version_match else "unknown"
build_number = args.build_number if args.build_number is not None else build_match.group(1) if build_match else "unknown"
asset_dir = args.output_dir.expanduser().resolve() if args.output_dir else workspace / "dist"
output = args.output.expanduser().resolve() if args.output else asset_dir / f"lets-do-{version}-macos-universal.dmg"
asset_dir = output.parent
archive = output.with_suffix(".zip")
manifest_path, sums_path = asset_dir / "release-manifest.json", asset_dir / "SHA256SUMS"
evidence = workspace / "report.json"


source_before = source_hashes(ROOT)
model_name = current_model(ROOT)
report = {
    "timestamp": stamp,
    "kind": "package-mac",
    "model": model_name,
    "configuration": "MacDistribution",
    "status": "failed",
    "sourceSHA256": source_before,
    "results": [],
    "signatureChecks": [],
    "acceptanceBoundary": {
        "scope": "Certificate-free local Mac app and sandboxed native Widget; no cloud library.",
        "notVerified": ["GUI", "system Widget interactions", "another Mac", "Gatekeeper approval"],
        "distribution": "Ad hoc integrity signature, not notarized. macOS may require explicit approval to open the app.",
        "sideEffects": "No app installation or launch. Xcode's temporary build registration is removed by exact path.",
    },
}


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def run(name, command, capture=False, allowed_failure=False):
    log = workspace / f"{len(report['results']) + 1:02d}-{name}.log"
    print("Running", name, flush=True)
    started = datetime.datetime.now(datetime.timezone.utc).isoformat()
    try:
        with log.open("w") as stream:
            process = subprocess.run(command, cwd=ROOT, stdout=stream, stderr=subprocess.STDOUT)
        exit_code = process.returncode
    except OSError as error:
        log.write_text(str(error) + "\n")
        exit_code = None
    report["results"].append({
        "check": name, "command": [str(item) for item in command],
        "startedAt": started, "finishedAt": datetime.datetime.now(datetime.timezone.utc).isoformat(),
        "exitCode": exit_code, "log": str(log.relative_to(ROOT)), "logSHA256": sha256(log),
    })
    require(exit_code == 0 or allowed_failure, f"{name} failed (exit {exit_code}); see {log.relative_to(ROOT)}.")
    return log.read_text(errors="replace") if capture else ""


def inspect_signature(path, name, expected_entitlements=None):
    run(f"verify-{name}", ["codesign", "--verify", "--all-architectures", "--strict", "--verbose=2", str(path)])
    description = run(f"signature-{name}", ["codesign", "-d", "--verbose=4", str(path)], capture=True)
    match = re.search(r"^TeamIdentifier=(.+)$", description, re.MULTILINE)
    team = match.group(1).strip() if match else None
    require(team in (None, "not set") and "Signature=adhoc" in description and
            not re.search(r"^Authority=", description, re.MULTILINE),
            f"{name} must have an ad hoc integrity signature without a certificate or team.")
    raw = run(f"entitlements-{name}", ["codesign", "-d", "--entitlements", ":-", str(path)], capture=True)
    start, end = raw.find("<?xml"), raw.rfind("</plist>")
    require((start < 0 and end < 0) or (start >= 0 and end >= start),
            f"Cannot inspect {name} entitlements.")
    entitlements = plistlib.loads(raw[start:end + len("</plist>")].encode()) if start >= 0 else {}
    expected_entitlements = expected_entitlements or {}
    require(entitlements == expected_entitlements,
            f"{name} has unexpected entitlements: {entitlements!r}.")
    report["signatureChecks"].append({
        "path": str(path.relative_to(workspace)), "strictSignaturePassed": True,
        "hasSigningTeam": False, "signatureType": "ad-hoc", "certificateAbsent": True,
        "getTaskAllowAbsent": True, "cloudEntitlementsAbsent": True, "sharedGroupEntitlementsAbsent": True,
        "sandboxEnabled": entitlements.get("com.apple.security.app-sandbox") is True,
    })


def embed_updater(app, public_key):
    sdk = distribution()
    helper = app / "Contents/Helpers/Update.app"
    contents = helper / "Contents"
    executable = contents / "MacOS/Update"
    executable.parent.mkdir(parents=True)
    framework = contents / "Frameworks/Sparkle.framework"
    framework.parent.mkdir()
    run("copy-sparkle", ["ditto", str(sdk / "Sparkle.framework"), str(framework)])
    (contents / "Resources").mkdir()
    sparkle_notice = contents / "Resources/Sparkle-LICENSE"
    shutil.copy2(sdk / "LICENSE", sparkle_notice)
    require(sha256(sparkle_notice) == sha256(sdk / "LICENSE"), "Sparkle license notice changed.")
    shutil.copy2(ROOT / "MacUpdater/Info.plist", contents / "Info.plist")
    run("build-updater", ["xcrun", "clang", "-arch", "arm64", "-arch", "x86_64", "-mmacosx-version-min=14.0",
                          "-fobjc-arc", "-O2", "-F", str(sdk), "-framework", "Sparkle", "-framework", "AppKit",
                          "-Wl,-rpath,@executable_path/../Frameworks", str(ROOT / "MacUpdater/main.m"), "-o", str(executable)])

    # Keep upstream nested signatures intact. The helper may load only the system libraries
    # and the two slices of Sparkle extracted from the SHA256-pinned official distribution.
    hashes = []
    for arch in ("arm64", "x86_64"):
        signature = run(f"sparkle-hash-{arch}", ["codesign", "-dvvv", "--arch", arch, str(framework)], capture=True)
        hashes.append(bytes.fromhex(re.search(r"^CDHash=([0-9a-f]{40})$", signature, re.MULTILINE)[1]))
    constraint = workspace / "Sparkle.coderequirement"
    constraint.write_bytes(plistlib.dumps({"cdhash": {"$in": hashes}}))
    entitlements = ROOT / "MacUpdater/Update.entitlements"
    run("sign-updater", ["codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime",
                         "--entitlements", str(entitlements), "--library-constraint", str(constraint),
                         "--enforce-constraint-validity", str(helper)])
    for arch in ("arm64", "x86_64"):
        signed = run(f"updater-constraint-{arch}", ["codesign", "-dvvvvvv", "--arch", arch, str(helper)], capture=True)
        require("Has Library Load Constraints" in signed and
                set(re.findall(r"\[Data\] ([0-9a-f]{40})\b", signed)) == {value.hex() for value in hashes},
                "The signed helper must restrict library loading to the pinned Sparkle slices.")
    info_path = app / "Contents/Info.plist"
    info = plistlib.loads(info_path.read_bytes())
    info.update(SUFeedURL="https://raw.githubusercontent.com/JS-banana/lets-do/mac-updates/appcast.xml",
                SUPublicEDKey=public_key, SUEnableAutomaticChecks=True, SURequireSignedFeed=True,
                SUVerifyUpdateBeforeExtraction=True)
    info_path.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY))
    return executable


exit_code = 1
try:
    require(sys.platform == "darwin", "Mac packaging requires macOS and Xcode.")
    public_key = os.environ.get("SPARKLE_PUBLIC_ED_KEY", "")
    require(len(base64.b64decode(public_key, validate=True)) == 32,
            "Set SPARKLE_PUBLIC_ED_KEY to the Sparkle Ed25519 public key for this package.")
    require(re.fullmatch(r"(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)\.(?:0|[1-9][0-9]*)", version), "Use a numeric semantic MARKETING_VERSION.")
    require(re.fullmatch(r"[1-9][0-9]*", build_number), "Use a positive integer CURRENT_PROJECT_VERSION.")
    require(output.suffix.lower() == ".dmg", "--output must name a .dmg file.")
    require(not any(path.exists() or path.is_symlink() for path in (output, archive, manifest_path, sums_path)),
            "An output asset already exists; choose a new directory.")
    require(re.search(r"(?m)^\s*#if MAC_DISTRIBUTION\s*$",
                      (ROOT / "Shared" / "StoreSession.swift").read_text()),
            "The distribution storage macro changed; review packaging compilation conditions first.")
    commit_result = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=True)
    commit = commit_result.stdout.strip()
    dirty = subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True)
    clean = dirty.returncode == 0 and not dirty.stdout.strip()
    run("xcode", ["xcodebuild", "-version"])
    run("mac-distribution-build", [
        "xcodebuild", "-project", "Todo.xcodeproj", "-jobs", "4",
        "-scheme", "LetsDoDistribution", "-configuration", "MacDistribution",
        "-destination", "generic/platform=macOS", "-derivedDataPath", str(workspace / "DerivedData"),
        "build", "CODE_SIGNING_ALLOWED=NO",
        f"MARKETING_VERSION={version}", f"CURRENT_PROJECT_VERSION={build_number}",
    ])
    app = built_app
    require(app.is_dir(), "The Mac app is missing.")
    widget = app / "Contents" / "PlugIns" / "LetsDoWidget.appex"
    require(widget.is_dir() and not widget.is_symlink() and list(app.rglob("*.appex")) == [widget],
            "The download must embed exactly the native Mac Widget bundle.")
    info = plistlib.loads((app / "Contents" / "Info.plist").read_bytes())
    widget_info = plistlib.loads((widget / "Contents" / "Info.plist").read_bytes())
    for name in ("Xiaolai-Regular.ttf", "Excalifont-Regular.woff2", "Xiaolai-OFL.txt", "Excalifont-OFL.txt"):
        resource = app / "Contents/Resources" / name
        require(resource.is_file() and sha256(resource) == source_before[f"App/Fonts/{name}"],
                f"Missing or changed handwriting resource: {name}.")
        require(not (widget / "Contents/Resources" / name).exists(), "Do not duplicate handwriting files in the Widget.")
    report["handwritingResourcesVerified"] = True
    usage_key = "NSRemindersFullAccessUsageDescription"
    require(isinstance(info.get(usage_key), str) and info[usage_key].strip() and usage_key not in widget_info,
            "Only the Mac app must declare its Reminders usage.")
    require(info.get("CFBundleIdentifier") == "com.panion.letsdo", "Unexpected distribution app identity.")
    require(widget_info.get("CFBundleIdentifier") == info["CFBundleIdentifier"] + ".widget", "Unexpected Widget identity.")
    for bundle_info in (info, widget_info):
        require(bundle_info.get("CFBundleShortVersionString") == version and bundle_info.get("CFBundleVersion") == build_number,
                "The app and Widget must both use the expected marketing version and build number.")
    require(widget_info.get("NSExtension", {}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension",
            "The embedded extension is not a WidgetKit extension.")
    require(any("letsdo" in item.get("CFBundleURLSchemes", []) for item in info.get("CFBundleURLTypes", [])),
            "The app is missing its public URL registration.")
    for bundle, data in ((app, info), (widget, widget_info)):
        require(data.get("LetsDoAppIdentifier") == info["CFBundleIdentifier"] and
                data.get("LetsDoWidgetIdentifier") == widget_info["CFBundleIdentifier"] and
                data.get("LetsDoURLScheme") == "letsdo", "Distribution storage and URL identities must match in both bundles.")
        resources = bundle / "Contents" / "Resources"
        models = resources / "Model.momd"
        metadata_name = plistlib.loads((models / "VersionInfo.plist").read_bytes()).get("NSManagedObjectModel_CurrentVersionName")
        require(metadata_name == model_name and (models / f"{model_name}.mom").is_file(),
                "The app and Widget must both ship the selected Core Data model.")
        metadata = json.loads((resources / "Metadata.appintents" / "extract.actionsdata").read_bytes())
        require("SetTaskCompletedIntent" in metadata.get("actions", {}), "A bundle is missing its completion Intent metadata.")
    require(not list(app.rglob("*.provisionprofile")) and not list(app.rglob("*.mobileprovision")), "Unexpected provisioning profile in the distribution package.")
    debug_dylibs = [path for path in app.rglob("*.dylib")
                   if path.name == "__preview.dylib" or path.name.endswith(".debug.dylib")]
    require(not debug_dylibs, "The package still contains a debug or preview dylib.")
    report["debugDylibsAbsent"] = True
    # Apply ad hoc signatures to nested Mach-O code before sealing the main bundle.
    magic = {bytes.fromhex(value) for value in ("feedface", "cefaedfe", "feedfacf", "cffaedfe", "cafebabe", "bebafeca", "cafebabf", "bfbafeca")}
    code = []
    for path in app.rglob("*"):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                if stream.read(4) in magic:
                    code.append(path)
    binary = app / "Contents" / "MacOS" / info["CFBundleExecutable"]
    widget_binary = widget / "Contents" / "MacOS" / widget_info["CFBundleExecutable"]
    require(binary in code and widget_binary in code, "The app or Widget Mach-O executable is missing.")
    for index, path in enumerate(sorted(code, key=lambda item: len(item.parts), reverse=True), 1):
        run(f"ad-hoc-code-{index}", ["codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime", str(path)])
    for index, framework in enumerate(sorted(app.rglob("*.framework"), key=lambda item: len(item.parts), reverse=True), 1):
        run(f"ad-hoc-framework-{index}", ["codesign", "--force", "--sign", "-", "--timestamp=none", str(framework)])
    # Bundle signing replaces the Widget executable's earlier signature. Keep
    # its sandbox entitlement separate from the non-sandboxed containing app.
    run("ad-hoc-widget", ["codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime",
                          "--entitlements", str(ROOT / "Config" / "Widget-Distribution.entitlements"), str(widget)])
    updater = embed_updater(app, public_key)
    resources = app / "Contents/Resources"
    write_notices(ROOT, resources, commit, clean)
    run("ad-hoc-app", ["codesign", "--force", "--sign", "-", "--timestamp=none", "--options", "runtime",
                       "--entitlements", str(ROOT / "Config" / "Mac-Reminders.entitlements"), str(app)])
    run("verify-app-deep", ["codesign", "--verify", "--all-architectures", "--deep", "--strict", "--verbose=2", str(app)])
    calendar_access = {"com.apple.security.personal-information.calendars": True}
    inspect_signature(app, "app", calendar_access)
    sandbox = {"com.apple.security.app-sandbox": True}
    inspect_signature(widget, "widget", sandbox)
    helper_dir = updater.parents[2]
    for path in helper_dir.rglob("*"):
        if path.is_file() and not path.is_symlink():
            with path.open("rb") as stream:
                if stream.read(4) in magic:
                    code.append(path)
    expected = {binary: calendar_access, widget_binary: sandbox,
                updater: {"com.apple.security.cs.disable-library-validation": True},
                helper_dir / "Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate":
                    {"com.apple.application-identifier": "org.sparkle-project.Sparkle.Autoupdate"}}
    report["architectureSlices"] = {}
    for index, path in enumerate(code, 1):
        slices = run(f"architectures-code-{index}", ["lipo", "-archs", str(path)], capture=True).strip().split()
        require(set(slices) == {"arm64", "x86_64"}, "Every embedded code object must be universal.")
        inspect_signature(path, f"code-{index}", expected.get(path, {}))
        if path == binary:
            report["architectureSlices"]["app"] = sorted(slices)
        elif path == widget_binary:
            report["architectureSlices"]["widget"] = sorted(slices)

    staging = workspace / "staging"
    staging.mkdir()
    staged_app = staging / app.name
    run("stage-app", ["ditto", str(app), str(staged_app)])
    (staging / "Applications").symlink_to("/Applications", target_is_directory=True)
    for name in LICENSE_NAMES:
        shutil.copy2(resources / name, staging / name)
    run("verify-staged-app", ["codesign", "--verify", "--all-architectures", "--deep", "--strict", "--verbose=2", str(staged_app)])
    output.parent.mkdir(parents=True, exist_ok=True)
    run("create-dmg", ["hdiutil", "create", "-fs", "HFS+", "-format", "UDZO", "-volname", "Let's Do",
                       "-srcfolder", str(staging), str(output)])
    run("verify-dmg", ["hdiutil", "verify", str(output)])
    run("create-zip", ["ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(staged_app), str(archive)])
    with zipfile.ZipFile(archive, "a") as zipped:
        for name in LICENSE_NAMES:
            zipped.write(staging / name, name)
    verify_archive_notices(archive, resources, app.name)
    report["artifact"] = {
        "path": str(output), "sha256": sha256(output), "bytes": output.stat().st_size,
        "format": "UDZO", "filesystem": "HFS+", "readOnlyVolume": True,
        "contents": ["Let's Do.app", "Applications -> /Applications", *LICENSE_NAMES],
        "appBundleIdentifier": info["CFBundleIdentifier"],
        "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"],
    }
    manifest = {
        "schemaVersion": 1, "model": model_name, "version": version, "build": info["CFBundleVersion"], "sourceCommit": commit,
        "sourceIsClean": clean, "sourceSHA256": source_before,
        "configuration": "MacDistribution", "architectures": report["architectureSlices"],
        "signatureType": "ad-hoc", "notarized": False, "cloudEnabled": False, "widgetIncluded": True,
        "sparklePublicEDKey": public_key,
        "verification": {"strictDeepSignature": True, "certificateAbsent": True, "sharedGroupEntitlementsAbsent": True,
                         "getTaskAllowAbsent": True, "debugDylibsAbsent": True, "widgetPresent": True,
                         "widgetSandboxEnabled": True, "modelResourcesPresent": True, "intentMetadataPresent": True,
                         "distributionIdentitiesMatched": True, "dmgVerified": True},
        "runtimeAcceptance": "Build and package checks only; GUI and opening on another Mac require separate testing.",
        "artifacts": [{"name": path.name, "sha256": sha256(path), "bytes": path.stat().st_size} for path in (output, archive)],
    }
    require(source_before == source_hashes(ROOT), "Sources changed during packaging.")
    final_commit = subprocess.run(["git", "rev-parse", "HEAD"], cwd=ROOT, capture_output=True, text=True, check=True)
    require(commit == final_commit.stdout.strip(), "Source commit changed during packaging.")
    final_dirty = subprocess.run(["git", "status", "--porcelain"], cwd=ROOT, capture_output=True, text=True)
    require(not clean or (final_dirty.returncode == 0 and not final_dirty.stdout.strip()),
            "A clean source tree became dirty during packaging.")
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2) + "\n")
    sums_path.write_text("".join(f"{sha256(path)}  {path.name}\n" for path in (output, archive, manifest_path)))
    report["status"] = "passed"
    exit_code = 0
except (Exception, KeyboardInterrupt) as error:
    report["error"] = str(error) if not isinstance(error, KeyboardInterrupt) else "Packaging interrupted."
    exit_code = 130 if isinstance(error, KeyboardInterrupt) else 1
finally:
    # Xcode performs RegisterWithLaunchServices even when signing is disabled.
    # Retire only this run's build path, including its embedded extension.
    if sys.platform == "darwin" and built_app.is_dir():
        try:
            register = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
            cleanup = run("unregister-build-app", [register, "-u", str(built_app)], capture=True, allowed_failure=True)
            cleanup_code = report["results"][-1]["exitCode"]
            require(cleanup_code == 0 or cleanup_code == 1 and "-10814" in cleanup,
                    "Could not retire Xcode's temporary build app registration.")
            built_widget = built_app / "Contents" / "PlugIns" / "LetsDoWidget.appex"
            if built_widget.is_dir():
                run("unregister-build-widget", ["pluginkit", "-r", str(built_widget)], allowed_failure=True)
                listing = run("check-build-widget-registration",
                              ["pluginkit", "-m", "-A", "-D", "-v", "-i", "com.panion.letsdo.widget"],
                              capture=True)
                require(str(built_widget) not in listing, "Xcode's build Widget is still registered.")
            report["buildRegistrationRemoved"] = True
        except Exception as error:
            report["status"] = "failed"
            report["error"] = str(error)
            exit_code = 1
    source_after = source_hashes(ROOT)
    changed = sorted(path for path in set(source_before) | set(source_after)
                     if source_before.get(path) != source_after.get(path))
    report["sourceChangedDuringCheck"] = changed
    report["sourceStableForAcceptance"] = not changed
    if changed:
        report["status"] = "failed"
        report["error"] = "Sources changed during packaging; this package is not accepted."
        exit_code = 1
    evidence.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n")
    print("Evidence:", evidence.relative_to(ROOT), flush=True)
    if exit_code == 0:
        print("DMG:", output, flush=True)
        print("ZIP:", archive, flush=True)
        print("Manifest and SHA256SUMS:", asset_dir, flush=True)
    else:
        print("FAILED:", report.get("error", "Packaging failed."), file=sys.stderr, flush=True)
sys.exit(exit_code)
