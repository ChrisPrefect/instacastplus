#!/usr/bin/env python3
"""Exercise chapter artwork zoom through native iOS gestures on a disposable simulator."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import sys
import wave


ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "Tools/fixtures"
BUNDLE = "com.iteconomy.instacastplus"
DEVICE = "Instacast Chapter Artwork Zoom Regression"
EPISODE_URL = "https://www.comeflywithus.de/podlove/file/2634/s/webplayer/Episode-243.mp3"


def sha256(path):
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--udid", required=True)
    parser.add_argument("--app", required=True, type=Path)
    parser.add_argument("--audio", required=True, type=Path, help=f"Local MP3 from {EPISODE_URL}")
    parser.add_argument("--evidence", required=True, type=Path)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True)

    def run(cmd, check=True, env=None, log="commands.log"):
        with (out / "commands.log").open("a") as commands:
            commands.write(shlex.join(cmd) + "\n")
        result = subprocess.run(cmd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
        with (out / log).open("a") as output:
            output.write(result.stdout)
        if check and result.returncode:
            raise RuntimeError(result.stdout[-6000:])
        return result

    devices = json.loads(run(["xcrun", "simctl", "list", "devices", "booted", "-j"]).stdout)["devices"]
    runtime, device = next((runtime, device) for runtime, devices in devices.items() for device in devices
                           if device["udid"] == args.udid)
    if device["name"] != DEVICE or device["state"] != "Booted":
        raise RuntimeError(f"Test requires a disposable, booted simulator named {DEVICE}")
    app = args.app.resolve(strict=True)
    audio = args.audio.resolve(strict=True)
    (out / "environment.json").write_text(json.dumps({
        "command": shlex.join([sys.executable, *sys.argv]),
        "runtime": runtime, "device": device, "app": str(app),
        "appBinarySHA256": {p.name: sha256(p) for p in app.glob("InstacastPlus*") if p.is_file()},
        "audio": {"url": EPISODE_URL, "path": str(audio), "sha256": sha256(audio), "position": 4078},
        "coverFixture": "90-second WAV with no chapters and a cached test cover.",
        "expected": "An upward drag leaves a cover fixed when there is no content below it. Adding a bookmark "
                    "allows scrolling to the bookmark. In the TestFlight episode swipe back twice to the reported "
                    "artwork, open it with no overlays or navigation bar, pinch and pan, and tap to close "
                    "with playback continuing. Swipe in fullscreen and retain the chosen image across an "
                    "artwork marker and 30 seconds of inactivity. Swipe in the player and keep that position "
                    "across an artwork marker, then return to the newest playback image after 30 seconds.",
    }, indent=2))
    sdk = run(["xcrun", "--sdk", "iphonesimulator", "--show-sdk-path"]).stdout.strip()
    library = out / "ChapterArtworkZoomProbe.dylib"
    run(["xcrun", "clang", "-dynamiclib", "-fobjc-arc", "-target", "arm64-apple-ios17.0-simulator",
         "-isysroot", sdk, "-framework", "UIKit", "-framework", "CoreData", "-framework", "CoreGraphics",
         str(FIXTURES / "chapter_artwork_zoom_probe.m"), "-o", str(library)])
    run(["codesign", "-s", "-", str(library)])
    run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], check=False)
    run(["xcrun", "simctl", "uninstall", args.udid, BUNDLE], check=False)
    run(["xcrun", "simctl", "install", args.udid, str(app)])
    container = Path(run(["xcrun", "simctl", "get_app_container", args.udid, BUNDLE, "data"]).stdout.strip())
    directory = container / "Documents/ChapterArtworkZoom"
    directory.mkdir(parents=True)
    shutil.copy2(audio, directory / "Episode-243.mp3")
    with wave.open(str(directory / "Cover.wav"), "wb") as cover_audio:
        cover_audio.setparams((1, 2, 8000, 0, "NONE", "not compressed"))
        cover_audio.writeframes(b"\0\0" * 8000 * 90)
    run(["xcrun", "simctl", "launch", f"--stdout={out / 'app.log'}", f"--stderr={out / 'app-errors.log'}",
         args.udid, BUNDLE, "-AppleLanguages", "(de)", "-AppleLocale", "de_CH", "-onboard_will_show", "YES",
         "-AutoDownloadWhileStreaming", "NO"],
        env=dict(os.environ, SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=str(library)))
    project = out / "NativeScroll.xcodeproj"
    project.mkdir()
    shutil.copy2(FIXTURES / "chapter_scroll_ui_project.pbxproj", project / "project.pbxproj")
    tests = (FIXTURES / "chapter_artwork_zoom_ui.swift").read_text()
    (out / "NativeScrollTests.swift").write_text(tests.replace("__PROBE_DIRECTORY__", str(directory)))
    try:
        result = run(["xcodebuild", "-project", str(project), "-scheme", "NativeScrollTests", "-destination",
                      "platform=iOS Simulator,id=" + args.udid, "-derivedDataPath", str(out.parent / "TestBuild"),
                      "-parallel-testing-enabled", "NO", "-resultBundlePath", str(out / "native.xcresult"), "test"],
                     check=False, log="native.log")
        print(result.stdout[-4500:])
        return result.returncode
    finally:
        state = directory / "state.json"
        if state.exists():
            shutil.copy2(state, out / state.name)
        run(["xcrun", "simctl", "terminate", args.udid, BUNDLE], check=False)


if __name__ == "__main__":
    raise SystemExit(main())
