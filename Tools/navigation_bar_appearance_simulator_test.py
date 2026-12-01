#!/usr/bin/env python3
"""Check rendered Podcast navigation through iOS Settings and a staggered scene trait.

Use a dedicated iPhone simulator named 'Instacast Header Appearance E2E'.
The XCTest results retain screenshots and brightness measurements for each check.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shlex
import subprocess
import sys


BUNDLE = 'com.iteconomy.instacastplus'
FIXTURES = Path(__file__).resolve().parent / 'fixtures'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--udid', required=True)
    parser.add_argument('--app', required=True, type=Path)
    parser.add_argument('--evidence', required=True, type=Path)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)
    assert not (out / 'appearance.xcresult').exists(), 'Use a fresh evidence directory'

    def run(*command, check=True):
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        with (out / 'commands.log').open('a') as log:
            log.write(f'{shlex.join(command)}\n{result.stdout}\n')
        if check and result.returncode:
            raise RuntimeError(result.stdout)
        return result

    def simctl(command, *parameters):
        return run('xcrun', 'simctl', command, args.udid, *parameters).stdout.strip()

    devices = json.loads(run('xcrun', 'simctl', 'list', 'devices', 'booted', '-j').stdout)['devices']
    runtime, device = next((runtime, device) for runtime, group in devices.items()
                           for device in group if device['udid'] == args.udid)
    assert device['name'] == 'Instacast Header Appearance E2E', 'Use a dedicated test simulator'
    installed = json.loads(run('xcrun', 'simctl', 'list', 'runtimes', '-j').stdout)['runtimes']
    runtime_build = next(row['buildversion'] for row in installed if row['identifier'] == runtime)
    app = args.app.resolve()
    (out / 'environment.json').write_text(json.dumps(dict(
        command=shlex.join([sys.executable, *sys.argv]), device=device, runtime=runtime, runtimeBuild=runtime_build,
        xcode=run('xcodebuild', '-version').stdout.strip(), app=str(app),
        input='The Podcasts screen with automatic appearance and Pure Black enabled. Toggle the system appearance '
              'through Settings, resume and cold launch; check both manual modes. For the staggered resume, '
              'change only the UIKit scene to Dark while the screen still reports Light.',
        expected='The rendered header and list follow the effective appearance and the four glass controls remain reachable.',
        binarySHA256={f.name: hashlib.sha256(f.read_bytes()).hexdigest()
                      for f in app.glob('InstacastPlus*') if f.is_file()}), indent=2))

    source = FIXTURES / 'navigation_bar_appearance_stagger.m'
    library = out / 'NavigationBarAppearanceStagger.dylib'
    sdk = run('xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path').stdout.strip()
    run('xcrun', 'clang', '-dynamiclib', '-fobjc-arc', '-target', 'arm64-apple-ios17.0-simulator',
        '-isysroot', sdk, '-framework', 'UIKit', str(source), '-o', str(library))
    run('codesign', '-s', '-', str(library))

    project = out / 'Appearance.xcodeproj'
    project.mkdir(exist_ok=True)
    template = (FIXTURES / 'chapter_scroll_ui_project.pbxproj').read_text()
    (project / 'project.pbxproj').write_text(template.replace('ChapterScrollTests', 'NavigationBarAppearanceTests'))
    ui_source = (FIXTURES / 'navigation_bar_appearance_ui.swift').read_text()
    (out / 'NativeScrollTests.swift').write_text(ui_source.replace(
        '"NAVIGATION_BAR_APPEARANCE_STAGGER_LIBRARY"', json.dumps(str(library), ensure_ascii=False)))

    simctl('install', str(app))
    container = Path(simctl('get_app_container', BUNDLE, 'data'))
    traits_file = container / 'Documents' / 'NavigationBarAppearanceTraits.json'
    traits_file.unlink(missing_ok=True)
    result = run('xcodebuild', '-project', str(project), '-scheme', 'NativeScrollTests',
                 '-destination', f'platform=iOS Simulator,id={args.udid}', '-derivedDataPath', str(out / 'NativeDerived'),
                 '-parallel-testing-enabled', 'NO', '-resultBundlePath', str(out / 'appearance.xcresult'), 'test', check=False)
    traits = json.loads(traits_file.read_text()) if traits_file.exists() else None
    passed = result.returncode == 0 and traits == {'scene': 2, 'screen': 1}
    (out / 'result.json').write_text(json.dumps(dict(passed=passed, testExit=result.returncode, staggeredTraits=traits), indent=2))
    print('\n'.join(line for line in result.stdout.splitlines()
                    if 'observed header' in line or 'test case' in line.lower() or 'error:' in line or '** TEST' in line))
    print(f'Staggered trait input: {traits}')
    sys.exit(0 if passed else 1)


if __name__ == '__main__':
    main()
