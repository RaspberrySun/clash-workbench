#!/usr/bin/env python3
"""Check the source tree, plus the actual signed product when a path is supplied."""
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import tempfile
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[1]
BASE = ROOT / "Platforms/macOS"
APP = BASE / "ClashFX"
HELPER = BASE / "ProxyConfigHelper"
CLIENT = "io.github.raspberrysun.clashworkbench"
SERVICE = CLIENT + ".Helper"
BRAND = "Clash Workbench"


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def plist(path):
    return plistlib.loads(path.read_bytes())


def run(*command):
    return subprocess.check_output([str(arg) for arg in command])


def verify_policy(info, helper, daemon, team):
    check(info["CFBundleName"] == info["CFBundleDisplayName"] == BRAND, "Wrong display name")
    check(info["ClashWorkbenchEdition"] is True and info["ClashWorkbenchVersion"], "Missing release identity")
    check(not {"SUFeedURL", "SUPublicEDKey", "NSUbiquitousContainers", "Fabric"}.intersection(info), "Legacy metadata")
    check(helper["CFBundleIdentifier"] == SERVICE and helper["CFBundleName"] == BRAND + " Helper", "Helper identity")
    check(daemon["Label"] == SERVICE and daemon["MachServices"] == {SERVICE: True}, "XPC identity")
    check(daemon["AssociatedBundleIdentifiers"] == [CLIENT], "Background item ownership")
    check(list(info["SMPrivilegedExecutables"]) == [SERVICE], "Unexpected helper")
    check(len(helper["SMAuthorizedClients"]) == 1, "Unexpected clients")
    for identifier, requirement in [(SERVICE, info["SMPrivilegedExecutables"][SERVICE]),
                                     (CLIENT, helper["SMAuthorizedClients"][0])]:
        check('identifier "' + identifier + '"' in requirement and "anchor apple generic" in requirement
              and 'certificate leaf[subject.OU] = "' + team + '"' in requirement, "Inconsistent code requirement")
        if sys.platform == "darwin" and team != "$(WORKBENCH_TEAM_ID)":
            with tempfile.TemporaryDirectory() as temp:
                source = Path(temp) / "requirement.txt"
                source.write_text(requirement, encoding="utf-8")
                run("/usr/bin/csreq", "-r", source, "-b", Path(temp) / "compiled")


def check_sources():
    verify_policy(plist(APP / "Info.plist"), plist(HELPER / "Helper-Info.plist"),
                  plist(HELPER / "Helper-Launchd.plist"), "$(WORKBENCH_TEAM_ID)")
    delegate = (APP / "AppDelegate.swift").read_text()
    paths = (APP / "Macro/Paths.swift").read_text()
    preferences = (APP / "General/Managers/ConfigManager.swift").read_text()
    for token in ['"com.clashfx.app"', '/.config/clashfx/', '/Applications/ClashFX.app']:
        check(token not in delegate + paths + preferences, "Foreign runtime dependency: " + token)
    check("PrivilegedHelperManager.shared.checkInstall()" not in delegate, "Eager helper installation")
    check("WorkbenchRuntime.plan(" in delegate and "authorizeWorkbenchIfNeeded" in delegate, "Runtime gate")
    monitor = (ROOT / "Sources/WorkbenchUI/Monitor.swift").read_text()
    check("Controller.connect()" not in monitor and "func candidates()" not in monitor, "Unowned controller discovery")
    project = (BASE / "ClashFX.xcodeproj/project.pbxproj").read_text()
    for setting in ["PRODUCT_NAME = ClashWorkbench;", "PRODUCT_MODULE_NAME = ClashWorkbench;",
                    "PRODUCT_BUNDLE_IDENTIFIER = " + CLIENT + ";", "CREATE_INFOPLIST_SECTION_IN_BINARY = YES;"]:
        check(project.count(setting) == 2, "Check both configurations: " + setting)
    check(SERVICE in (APP / "General/Managers/PrivilegedHelperManager.swift").read_text(), "XPC client")
    helper = (HELPER / "ProxyConfigHelper.m").read_text()
    check(SERVICE in helper and 'executableURL.lastPathComponent isEqualToString:@"ClashWorkbench"' in helper, "XPC server")
    check(CLIENT in (HELPER / "ProxyConfigHelperTrustPolicy.h").read_text(), "Trust policy")
    for path in list((ROOT / "Sources/WorkbenchUI").glob("*.swift")) + list(APP.rglob("*.strings")) + list(APP.rglob("*.storyboard")) + list(APP.rglob("*.xib")):
        source = path.read_text(encoding="utf-8")
        check("clashfx" not in source.lower(), "Legacy branding in " + str(path))
        if path.suffix in (".storyboard", ".xib"):
            ElementTree.parse(path)
        elif path.suffix == ".strings" and sys.platform == "darwin":
            run("plutil", "-lint", path)
    locales = list((APP / "Support Files").glob("*.lproj/Localizable.strings"))
    check(len(locales) >= 5, "Missing translations")
    for path in locales:
        for key in ["Clash Workbench needs administrator permission", "Another proxy client is already running.",
                    "Could not prepare the Workbench configuration directory."]:
            check('"' + key in path.read_text(), "Missing " + key + " in " + path.name)
    print("Verified Workbench identity, authorization policy, XPC, interface files and translations.")


def embedded(path, section):
    output = run("otool", "-l", path).decode()
    match = re.search(r"sectname\s+" + section + r"\s+segname\s+__TEXT\s+addr\s+\S+\s+size\s+(\S+)\s+offset\s+(\d+)", output)
    check(match, "Missing " + section)
    size, offset = (int(value, 0) for value in match.groups())
    payload = path.read_bytes()[offset:offset + size]
    if not payload.startswith(b"bplist"):
        payload = payload.rstrip(b"\x00")
    return plistlib.loads(payload)


def check_bundle(bundle):
    info = plist(bundle / "Contents/Info.plist")
    check(info["CFBundleIdentifier"] == CLIENT and info["CFBundleExecutable"] == "ClashWorkbench", "Wrong bundle identity")
    binary = bundle / "Contents/Library/LaunchServices" / SERVICE
    for target in [binary, bundle]:
        run("codesign", "--verify", "--strict", target)
    archs = run("lipo", "-archs", binary).decode().split()
    check(archs, "No helper architecture")
    with tempfile.TemporaryDirectory() as folder:
        for arch in archs:
            thin = binary
            if len(archs) > 1:
                thin = Path(folder) / arch
                run("lipo", binary, "-thin", arch, "-output", thin)
            verify_policy(info, embedded(thin, "__info_plist"), embedded(thin, "__launchd_plist"),
                          os.environ.get("WORKBENCH_TEAM_ID", "UNSIGNED-WORKBENCH"))
    print("Verified signed app and embedded helper plists for", *archs)


if __name__ == "__main__":
    check_sources()
    if len(sys.argv) == 2:
        check_bundle(Path(sys.argv[1]))
