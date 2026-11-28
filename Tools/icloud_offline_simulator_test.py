#!/usr/bin/env python3
"""Run the real iCloud settings toggle flow at the OS reachability boundary.

Uses a disposable simulator without an Apple account. The probe supplies the
Application.networkAccessTechnology input; all manager and UIKit code is real.
Does not claim a real radio transition or a signed-in CloudKit upload.
Retains commands, environment, requests, responses, screenshot and assertions.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import plistlib
import shlex
import shutil
import subprocess
import sys
import time
import uuid

from simulator_runtime_health_test import require_healthy_runtime, simulator_crashes

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = 'com.iteconomy.instacastplus'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--udid', required=True)
    parser.add_argument('--app', type=Path, required=True)
    parser.add_argument('--evidence', type=Path, required=True)
    parser.add_argument('--language', choices=['de', 'en'], default='de')
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)

    def run(command, check=True, env=None):
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
        with (out / 'commands.log').open('a') as log:
            log.write(shlex.join(command) + '\n' + result.stdout)
        if check and result.returncode:
            raise RuntimeError(result.stdout)
        return result.stdout.strip()

    devices = json.loads(run(['xcrun', 'simctl', 'list', 'devices', '-j']))['devices']
    runtime, device = next((r, d) for r, group in devices.items() for d in group if d['udid'] == args.udid)
    runtime_info = require_healthy_runtime(runtime)
    assert device['state'] == 'Booted'
    assert not simulator_crashes(args.udid), 'Simulator has crashed; inspect its reports before app testing'
    app = args.app.resolve()
    info = plistlib.loads((app / 'Info.plist').read_bytes())
    sources = [Path(__file__).resolve(), ROOT / 'Tools/fixtures/icloud_offline_probe.m',
               ROOT / 'Classes/ICiCloudSyncManager.swift', ROOT / 'Classes/ICiCloudSyncSettingsViewController.m',
               ROOT / 'Tools/simulator_runtime_health_test.py']
    environment = dict(command=shlex.join([sys.executable, *sys.argv]), device=device, runtime=runtime,
        runtimeBuild=runtime_info['buildversion'],
        app=str(app), version=info['CFBundleShortVersionString'], build=info['CFBundleVersion'], language=args.language,
        sourceSHA256={str(p.relative_to(ROOT)): hashlib.sha256(p.read_bytes()).hexdigest() for p in sources},
        expected='Offline sync shows a clear no-Internet message with no spinner; reconnect updates status without toggling sync.',
        scope='Real settings and manager; simulated OS reachability; simulator has no signed-in iCloud account.')
    (out / 'environment.json').write_text(json.dumps(environment, indent=2))
    sdk = run(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'])
    library = out / 'CloudOfflineProbe.dylib'
    run(['xcrun', 'clang', '-dynamiclib', '-fobjc-arc', '-target', 'arm64-apple-ios17.0-simulator',
         '-isysroot', sdk, '-framework', 'UIKit', str(sources[1]), '-o', str(library)])
    run(['codesign', '-s', '-', str(library)])
    run(['xcrun', 'simctl', 'terminate', args.udid, BUNDLE], check=False)
    run(['xcrun', 'simctl', 'install', args.udid, str(app)])
    container = Path(run(['xcrun', 'simctl', 'get_app_container', args.udid, BUNDLE, 'data']))
    directory = container / 'Documents/CloudOfflineProbe'
    directory.mkdir(parents=True, exist_ok=True)
    for name in ['command.json', 'reply.json']:
        (directory / name).unlink(missing_ok=True)
    run(['xcrun', 'simctl', 'launch', f'--stdout={out / "stdout.log"}', f'--stderr={out / "stderr.log"}',
         args.udid, BUNDLE, '-AppleLanguages', f'({args.language})'],
        env=dict(os.environ, SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=str(library)))

    def command(action='status', **parameters):
        request = dict(id=str(uuid.uuid4()), action=action, **parameters)
        temporary = directory / 'command.tmp'
        temporary.write_text(json.dumps(request))
        temporary.replace(directory / 'command.json')
        deadline = time.monotonic() + 30
        while time.monotonic() < deadline:
            try:
                reply = json.loads((directory / 'reply.json').read_text())
                if reply['id'] == request['id']:
                    with (out / 'observations.jsonl').open('a') as log:
                        log.write(json.dumps(dict(request=request, reply=reply)) + '\n')
                    assert 'error' not in reply, reply
                    return reply
            except FileNotFoundError:
                pass
            time.sleep(.05)
        raise AssertionError(f'No app response: {request}')

    command('open')
    time.sleep(1)
    for row in range(3):
        command('toggle', enabled=False, row=row)
    command('network', value=1)
    for row in range(3):
        command('toggle', enabled=True, row=row)
    time.sleep(1)
    state = command('capture')
    shutil.copy(directory / 'screen.png', out / 'offline.png')
    offline_message = 'Keine Internetverbindung' if args.language == 'de' else 'No Internet connection'
    checks = [dict(name='Offline message visible, sync enabled, no spinner or manual action',
        passed=bool(state['screenVisible'] and state['enabled'] and state['subscriptionsEnabled']
                    and state['settingsEnabled'] and not state['syncInProgress']
                    and not state['spinner'] and not state['syncNowEnabled']
                    and offline_message in state['status'] and state['visibleStatus'] == state['status']), state=state)]
    (out / 'checks.json').write_text(json.dumps(checks, indent=2, ensure_ascii=False))
    print(json.dumps(checks[-1], ensure_ascii=False), flush=True)
    assert checks[-1]['passed'], checks[-1]

    command('network', value=6)
    deadline = time.monotonic() + 15
    while time.monotonic() < deadline:
        state = command()
        if offline_message not in state['status'] and state['visibleStatus'] == state['status']:
            break
        time.sleep(.1)
    command('capture')
    shutil.copy(directory / 'screen.png', out / 'reconnected.png')
    checks.append(dict(name='Reconnect updates settings automatically, preference retained',
        passed=bool(state['enabled'] and state['subscriptionsEnabled'] and state['settingsEnabled']
                    and offline_message not in state['status']
                    and state['visibleStatus'] == state['status']), state=state))
    (out / 'checks.json').write_text(json.dumps(checks, indent=2, ensure_ascii=False))
    print(json.dumps(checks[-1], ensure_ascii=False), flush=True)
    assert checks[-1]['passed'], checks[-1]

    crashes = simulator_crashes(args.udid)
    (out / 'simulator-crashes.json').write_text(json.dumps(crashes, indent=2))
    assert not crashes, 'Simulator processes crashed during the app test; environment is unhealthy'


if __name__ == '__main__':
    main()
