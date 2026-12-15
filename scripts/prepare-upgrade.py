#!/usr/bin/env python3
"""Stage an exact macOS Actions build. Never stop an app or change the network."""
import argparse
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import platform
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urlencode
from zipfile import BadZipFile, ZipFile

ROOT = Path(__file__).resolve().parents[1]
REPO = "RaspberrySun/clash-workbench"
APP = "Clash Workbench.app"


def require(ok, reason):
    if not ok:
        raise ValueError(reason)


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, timeout=60).strip()


def architecture():
    arm = subprocess.run(["/usr/sbin/sysctl", "-n", "hw.optional.arm64"],
                         capture_output=True, text=True)
    arch = "arm64" if arm.stdout.strip() == "1" else platform.machine()
    require(arch in ("arm64", "x86_64"), "Unsupported Mac architecture")
    return arch


def github(path, dest=None):
    cmd = ["gh", "api", "--hostname", "github.com", f"repos/{REPO}/{path}"]
    if dest is None:
        return json.loads(output(*cmd))
    with dest.open("xb") as f:
        subprocess.run(cmd, cwd=ROOT, stdout=f, check=True, timeout=900)


def run_for(workflow, branch, sha):
    query = urlencode(dict(branch=branch, event="push", head_sha=sha, per_page=10))
    runs = github(f"actions/workflows/{workflow}/runs?{query}")["workflow_runs"]
    matches = [r for r in runs if r["head_sha"] == sha and r["head_branch"] == branch
               and r["event"] == "push" and r["head_repository"]["full_name"] == REPO]
    require(matches, f"No {workflow} push build for this exact checkout on {branch}. Check git HEAD.")
    return max(matches, key=lambda r: r["id"])


def fetch(branch, sha, arch, name, target):
    run = run_for("verify-macos.yml", branch, sha)
    print(run["html_url"], flush=True)
    tests = run_for("verify-runtime.yml", branch, sha)
    require(tests["conclusion"] == "success", "Runtime tests not green. Check " + tests["html_url"])
    jobs = github(f"actions/runs/{run['id']}/jobs")["jobs"]
    require(any(j["name"] == f"Build macOS ({arch})" and j["conclusion"] == "success"
                and j["head_sha"] == sha for j in jobs),
            f"The {arch} job has not succeeded. Check the run above and retry after it succeeds.")
    artifacts = github(f"actions/runs/{run['id']}/artifacts")["artifacts"]
    candidates = [a for a in artifacts if a["name"] == name and not a["expired"]
                  and a["workflow_run"]["id"] == run["id"] and a["workflow_run"]["head_sha"] == sha]
    require(len(candidates) == 1, "Missing, expired or ambiguous artifact. Build this checkout locally.")
    item = candidates[0]
    digest = item.get("digest") or ""
    require(re.fullmatch("sha256:[a-f0-9]{64}", digest), "No GitHub SHA-256 digest")
    print(f"Downloading {name} (artifact {item['id']})", flush=True)
    github(f"actions/artifacts/{item['id']}/zip", target)
    return digest


def digest(path):
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(1024 * 1024), b""):
            h.update(chunk)
    return "sha256:" + h.hexdigest()


def unpack(outer, expected, inner):
    require(digest(outer) == expected, "Actions artifact checksum mismatch")
    with ZipFile(outer) as z:
        require(z.namelist() == [inner.name], "Unexpected outer archive contents")
        with z.open(inner.name) as src, inner.open("xb") as dst:
            shutil.copyfileobj(src, dst)
    with ZipFile(inner) as z:
        for entry in z.namelist():
            path = PurePosixPath(entry)
            require(path.parts and path.parts[0] in (APP, "__MACOSX") and ".." not in path.parts,
                    "Unexpected application archive path")
    subprocess.run(["/usr/bin/ditto", "-x", "-k", inner, inner.parent], check=True)


def verify(app, arch):
    project = ROOT / "Platforms/macOS/ClashFX.xcodeproj/project.pbxproj"
    data = json.loads(output("/usr/bin/plutil", "-convert", "json", "-o", "-", project))
    settings = [obj["buildSettings"] for obj in data["objects"].values()
                if obj.get("buildSettings", {}).get("PRODUCT_BUNDLE_IDENTIFIER")
                == "io.github.raspberrysun.clashworkbench"]
    builds = {item["CURRENT_PROJECT_VERSION"] for item in settings}
    versions = {item["MARKETING_VERSION"] for item in settings}
    with (app / "Contents/Info.plist").open("rb") as f:
        info = plistlib.load(f)
    version, build = info["CFBundleShortVersionString"], str(info["CFBundleVersion"])
    require(builds == {build} and versions == {version} and info["ClashWorkbenchVersion"] == "v" + version,
            "Version or build number differs from the checkout")
    for rel in ("MacOS/ClashWorkbench", "Resources/mihomo_core",
                "Library/LaunchServices/io.github.raspberrysun.clashworkbench.Helper"):
        binary = app / "Contents" / rel
        require(output("lipo", "-archs", binary) == arch, f"Wrong architecture for {rel}")
    subprocess.run(["/usr/bin/codesign", "--verify", "--strict", "--deep", app], check=True)
    subprocess.run([sys.executable, ROOT / "scripts/verify-workbench.py", app], check=True, cwd=ROOT)
    return f"v{version} Build {build} ({arch})"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--branch", default="main", choices=["main", "feature/workbench-native-runtime"])
    parser.add_argument("--archive", type=Path, help="Local outer Actions ZIP for offline verification")
    parser.add_argument("--digest", help="Trusted GitHub sha256:... for --archive, not the inner ZIP")
    args = parser.parse_args()
    require(sys.platform == "darwin" and os.geteuid() != 0, "Run on a Mac as the logged-in user")
    require((args.archive is None) == (args.digest is None), "Use --archive and --digest together")
    os.umask(0o077)
    arch = architecture()
    sha = output("git", "rev-parse", "HEAD")
    name = f"Clash-Workbench-macOS-{arch}"
    print(f"{REPO}  {sha}  {arch}", flush=True)
    stage = Path(tempfile.mkdtemp(prefix="Workbench-", suffix=".noindex"))
    try:
        outer = stage / "artifact.zip"
        if args.archive is None:
            expected = fetch(args.branch, sha, arch, name, outer)
        else:
            expected = args.digest
            shutil.copyfile(args.archive, outer)
        inner = stage / (name + ".zip")
        unpack(outer, expected, inner)
        app = stage / APP
        label = verify(app, arch)
        print(f"{label}\nActions ZIP {expected}\nApplication ZIP {digest(inner)}\nStaged app: {app}")
    except BaseException:
        shutil.rmtree(stage)
        raise


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, BadZipFile, subprocess.SubprocessError) as exc:
        sys.exit(f"Preparation failed. Keep your existing client running. {exc}")
