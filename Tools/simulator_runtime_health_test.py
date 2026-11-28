#!/usr/bin/env python3
"""Check actual Simulator system-service crashes, retaining a repeatable runtime gate.

The 27.3 (24C5037i) identityservicesd crashed repeatedly before app launch on
2026-11-28. Audit retained reports or observe a booted disposable simulator. A
passing app assertion cannot make a crashing simulator a passing environment.
No services, crash-reporting preferences, accounts or user data are modified.
"""
import argparse
from datetime import datetime, timezone
import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import time

REPORTS = Path.home() / 'Library/Logs/DiagnosticReports'
UNSTABLE_RUNTIME_BUILDS = {
    '24C5037i': 'identityservicesd repeatedly traps in XPCPeerRequirement.hasEntitlement (verified 2026-11-28)',
}


def require_healthy_runtime(identifier):
    runtimes = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'runtimes', '-j']))['runtimes']
    runtime = next(row for row in runtimes if row['identifier'] == identifier)
    if runtime['buildversion'] in UNSTABLE_RUNTIME_BUILDS:
        raise RuntimeError(f"Do not start app tests on {runtime['name']} ({runtime['buildversion']}): "
                           f"{UNSTABLE_RUNTIME_BUILDS[runtime['buildversion']]}. "
                           'Use the healthy runtime matching the installed Xcode SDK (currently iOS 27.2).')
    return runtime


def simulator_crashes(udid, since=None):
    result = []
    for path in REPORTS.glob('*.ips'):
        if since is not None and path.stat().st_mtime < since.timestamp():
            continue
        try:
            report = json.loads(path.read_text().split('\n', 1)[1])
        except (OSError, ValueError, IndexError):
            continue
        if report.get('coalitionName') != f'com.apple.CoreSimulator.SimDevice.{udid}':
            continue
        thread = report.get('faultingThread', 0)
        frames = report.get('threads', [{}])[thread].get('frames', [])
        result.append(dict(path=str(path), process=report.get('procName'),
            time=report.get('captureTime'), parent=report.get('parentProc'),
            exception=report.get('exception'), termination=report.get('termination'),
            stack=[frame.get('symbol', frame.get('imageOffset')) for frame in frames[:10]]))
    return sorted(result, key=lambda row: row['path'])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--udid', required=True)
    parser.add_argument('--evidence', type=Path, required=True)
    parser.add_argument('--observe-seconds', type=float, default=0)
    parser.add_argument('--since', help='ISO timestamp; omit to audit all retained reports for this simulator')
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)
    since = datetime.fromisoformat(args.since) if args.since else None

    def run(command, check=True):
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        with (out / 'commands.log').open('a') as log:
            log.write(shlex.join(command) + '\n' + result.stdout)
        if check and result.returncode:
            raise RuntimeError(result.stdout)
        return result

    devices = json.loads(run(['xcrun', 'simctl', 'list', 'devices', '-j']).stdout)['devices']
    selected = next(((runtime, device) for runtime, group in devices.items()
                     for device in group if device['udid'] == args.udid), None)
    start = datetime.now(timezone.utc)
    environment = dict(command=shlex.join([sys.executable, *sys.argv]),
        started=start.isoformat(), udid=args.udid, device=selected,
        host=run(['sw_vers']).stdout, xcode=run(['xcodebuild', '-version']).stdout,
        expected='No Simulator crashes and a stable running identityservicesd during observation.',
        inputReports=str(REPORTS), since=since.isoformat() if since else None)
    (out / 'environment.json').write_text(json.dumps(environment, indent=2))
    samples = []
    if args.observe_seconds:
        assert selected and selected[1]['state'] == 'Booted', 'Observation requires a booted simulator'
        deadline = time.monotonic() + args.observe_seconds
        while True:
            state = run(['xcrun', 'simctl', 'spawn', args.udid, 'launchctl', 'print',
                         'user/foreground/com.apple.identityservicesd'], check=False)
            pid = re.search(r'^\s*pid = (\d+)', state.stdout, re.M)
            running = re.search(r'^\s*state = running', state.stdout, re.M) is not None
            samples.append(dict(time=datetime.now(timezone.utc).isoformat(),
                running=running, pid=int(pid[1]) if pid else None, returncode=state.returncode))
            (out / 'service-samples.json').write_text(json.dumps(samples, indent=2))
            if simulator_crashes(args.udid, since) or (len(samples) > 1 and not running):
                break
            if time.monotonic() >= deadline:
                break
            time.sleep(min(2, max(0, deadline - time.monotonic())))
    crashes = simulator_crashes(args.udid, since)
    pids = {sample['pid'] for sample in samples if sample['pid']}
    healthy = not crashes and (not samples or (all(sample['running'] for sample in samples) and len(pids) == 1))
    result = dict(passed=healthy, crashes=crashes, samples=len(samples), observedPIDs=sorted(pids),
                  elapsedSeconds=(datetime.now(timezone.utc) - start).total_seconds())
    (out / 'checks.json').write_text(json.dumps(result, indent=2))
    print(json.dumps(dict(passed=healthy, crashes=len(crashes), samples=len(samples), observedPIDs=sorted(pids))), flush=True)
    if not healthy:
        sys.exit(1)


if __name__ == '__main__':
    main()
