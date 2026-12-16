#!/usr/bin/env python3
"""Render the podcast count and its preview, then restore the exported preference."""
import argparse
import hashlib
import json
from pathlib import Path
import plistlib
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tools/fixtures"
BUNDLE = "com.iteconomy.instacastplus"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--udid", required=True, help="Booted disposable iPhone named Instacast Badge Check")
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--evidence", required=True, type=Path)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=False)
    app = args.app.resolve()

    def run(*cmd, check=True):
        result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        with (out / "commands.log").open("a") as log:
            log.write(shlex.join(cmd) + "\n" + result.stdout + "\n")
        if check and result.returncode:
            raise RuntimeError(result.stdout[-5000:])
        return result

    devices = json.loads(run("xcrun", "simctl", "list", "devices", "booted", "-j").stdout)["devices"]
    runtime, device = next((r, d) for r, group in devices.items() for d in group if d["udid"] == args.udid)
    assert device["name"] == "Instacast Badge Check", "Use a disposable simulator"
    (out / "environment.json").write_text(json.dumps(dict(
        command=shlex.join([sys.executable, *sys.argv]), device=device, runtime=runtime,
        xcode=run("xcodebuild", "-version").stdout.strip(), app=str(app),
        binaries={f.name: hashlib.sha256(f.read_bytes()).hexdigest() for f in app.glob("InstacastPlus*") if f.is_file()},
        fixture="Three podcasts with 1, 123 and 0 unplayed episodes and one played episode each.",
        expected="Badge below widget, preview last and only when enabled. Seek setting below it, off by default. Follow orange then blue interface tint. Pick an independent red badge, "
                 "check preview, list and relaunch, return to interface color, disable and restore the custom badge."
    ), indent=2))
    run("xcrun", "simctl", "uninstall", args.udid, BUNDLE, check=False)
    run("xcrun", "simctl", "install", args.udid, str(app))
    container = Path(run("xcrun", "simctl", "get_app_container", args.udid, BUNDLE, "data").stdout.strip())
    with tempfile.TemporaryDirectory() as directory:
        work = Path(directory)
        lib = work / "BadgeFixture.dylib"
        sdk = run("xcrun", "--sdk", "iphonesimulator", "--show-sdk-path").stdout.strip()
        run("xcrun", "clang", "-dynamiclib", "-fobjc-arc", "-target", "arm64-apple-ios17.0-simulator",
            "-isysroot", sdk, "-framework", "UIKit", "-framework", "CoreData", "-I", str(ROOT / "Classes"),
            str(FIXTURES / "unplayed_badge_fixture.m"), "-o", str(lib))
        run("codesign", "-s", "-", str(lib))
        project = work / "Badge.xcodeproj"
        project.mkdir()
        shutil.copyfile(FIXTURES / "chapter_scroll_ui_project.pbxproj", project / "project.pbxproj")
        source = (FIXTURES / "unplayed_badge_ui.swift").read_text().replace("BADGE_LIBRARY", str(lib))
        (work / "NativeScrollTests.swift").write_text(source)
        ui = run("xcodebuild", "-project", str(project), "-scheme", "NativeScrollTests",
                 "-destination", "platform=iOS Simulator,id=" + args.udid, "-derivedDataPath", str(work / "Derived"),
                 "-parallel-testing-enabled", "NO", "-resultBundlePath", str(out / "ui.xcresult"), "test", check=False)
        print(ui.stdout[-2800:])
        assert ui.returncode == 0, "See commands.log and ui.xcresult"
        documents = container / "Documents"
        shutil.copyfile(documents / "badge.xml", out / "badge.xml")
        settings = ET.parse(out / "badge.xml").find("./settings")
        exported = settings.findtext("unplayedCountBadge")
        color = settings.findtext("unplayedBadgeColorHex")
        defaults = plistlib.loads((container / "Library/Preferences" / (BUNDLE + ".plist")).read_bytes())
        assert settings.findtext("darkenPlayedPortion") == "true" and defaults.get("DarkenPlayedPortion") is False
        assert exported == "true" and defaults.get("UnplayedCountBadge") is False
        assert settings.findtext("unplayedBadgeUsesInterfaceColor") == "false"
        assert color and color == defaults.get("UnplayedBadgeColorHex") and color != "#0066FF"
        assert defaults.get("UnplayedBadgeUsesInterfaceColor") is True
        run("/usr/bin/env", "SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=" + str(lib), "SIMCTL_CHILD_BADGE_FIXTURE=restore",
            "xcrun", "simctl", "launch", args.udid, BUNDLE, "-onboard_will_show", "YES")
        restored = documents / "restored.json"
        deadline = time.monotonic() + 30
        while not restored.exists() and time.monotonic() < deadline:
            time.sleep(0.2)
        run("xcrun", "simctl", "terminate", args.udid, BUNDLE, check=False)
        result = dict(uiPassed=True, exported=exported, exportedColor=color, beforeRestore=defaults["UnplayedCountBadge"],
                      afterRestore=json.loads(restored.read_text()) if restored.exists() else None)
        (out / "result.json").write_text(json.dumps(result, indent=2))
        print(result)
        assert result["afterRestore"] == dict(UnplayedCountBadge=True, UnplayedBadgeUsesInterfaceColor=False,
                                              UnplayedBadgeColorHex=color, DarkenPlayedPortion=True)


if __name__ == "__main__":
    main()
