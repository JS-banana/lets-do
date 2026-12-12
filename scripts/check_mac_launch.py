"""Cold-launch and reopen the actual ZIP on a disposable GitHub-hosted Mac."""
import json
import os
from pathlib import Path
import platform
import subprocess
import tempfile
import time
import uuid

from build_inputs import sha256


def launch(executable, root, run, model):
    namespace = f"dist-{run}"
    library = root / namespace
    gate = root / "session.json"
    events = library / "events.jsonl"
    command = [executable, "-LetsDoRun", run, "-GlobalCaptureHotKeyEnabled", "NO",
               "-SUEnableAutomaticChecks", "NO", "-ApplePersistenceIgnoreState", "YES"]
    with subprocess.Popen(command, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL) as app:
        try:
            deadline = time.monotonic() + 45
            while time.monotonic() < deadline:
                if app.poll() is not None:
                    raise RuntimeError(f"App exited before startup completed ({app.returncode}).")
                if gate.is_file() and events.is_file():
                    session = json.loads(gate.read_bytes())
                    if session == {"ready": True, "modelVersion": model, "namespace": namespace}:
                        # Match this process, not a previous launch's ready flag.
                        records = [json.loads(line) for line in events.read_bytes().splitlines(keepends=True)
                                   if line.endswith(b"\n")]
                        if (library / "tasks.sqlite").is_file() and any(
                            record.get("action") == "store.open" and record.get("pid") == app.pid
                            and record.get("modelVersion") == model for record in records
                        ):
                            return
                time.sleep(0.25)
            raise RuntimeError("No ready session and matching app open event in 45 seconds.")
        finally:
            if app.poll() is None:
                app.terminate()
                try:
                    app.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    app.kill()
                    app.wait()
                    raise RuntimeError("App did not terminate after the launch check.")


def main():
    # An isolated run name alone would still replace a user's current Widget session.
    if (platform.system() != "Darwin" or os.environ.get("GITHUB_ACTIONS") != "true" or
            os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted"):
        raise SystemExit("Launch checks require a disposable GitHub-hosted Mac.")
    root = Path.home() / "Library/Containers/com.panion.letsdo.widget/Data/Library/Application Support/LetsDo/MacDistribution"
    if root.exists() or root.is_symlink():
        raise SystemExit("Refusing to switch an existing distribution library.")
    manifest_path = Path("dist/release-manifest.json")
    manifest = json.loads(manifest_path.read_bytes())
    archive = next(Path("dist").glob("*.zip"))
    digest = sha256(archive)
    if not any(item["name"] == archive.name and item["sha256"] == digest for item in manifest["artifacts"]):
        raise SystemExit("The ZIP does not match the packaged candidate.")
    run = "launch-" + str(uuid.uuid4())
    with tempfile.TemporaryDirectory() as temporary:
        subprocess.run(["ditto", "-x", "-k", archive, temporary], check=True)
        bundle = Path(temporary) / "Let's Do.app"
        subprocess.run(["codesign", "--verify", "--deep", "--strict", "--all-architectures", bundle], check=True)
        for _ in range(2):
            launch(bundle / "Contents/MacOS/Let's Do", root, run, int(manifest["model"].removeprefix("ModelV")))
    if sha256(archive) != digest:
        raise SystemExit("The candidate changed during launch checks.")
    result = (f"Cold launch and reopen passed on macOS {platform.mac_ver()[0]} ({platform.machine()}) "
              f"with {manifest['model']} in an isolated library.\n\n"
              f"ZIP SHA256 `{digest}` · Manifest SHA256 `{sha256(manifest_path)}`\n")
    print(result)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with Path(summary).open("a") as stream:
            stream.write(result)


if __name__ == "__main__":
    main()
