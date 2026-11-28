#!/usr/bin/env python3
"""Verify the installed CoreSimulator state prevents routine use of a faulty runtime.

Read actual runtime discovery and registration, rather than trusting an individual
test runner's guard. The known iOS 27.3 identityservicesd failure must be unavailable
even to scripts that invoke simctl directly. Retain commands and full inventories.
"""
import argparse
import json
from pathlib import Path
import shlex
import subprocess
import sys

from simulator_runtime_health_test import UNSTABLE_RUNTIME_BUILDS


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--evidence', type=Path, required=True)
    args = parser.parse_args()
    out = args.evidence.resolve()
    out.mkdir(parents=True, exist_ok=True)

    def run(command):
        result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, check=True)
        with (out / 'commands.log').open('a') as log:
            log.write(shlex.join(command) + '\n' + result.stdout)
        return json.loads(result.stdout)

    discovery = run(['xcrun', 'simctl', 'list', 'runtimes', '-j'])
    registration = run(['xcrun', 'simctl', 'runtime', 'list', '-j'])
    available_bad = [r for r in discovery['runtimes']
                     if r.get('isAvailable') and r.get('buildversion') in UNSTABLE_RUNTIME_BUILDS]
    registered_bad = [r for r in registration.values()
                      if r.get('build') in UNSTABLE_RUNTIME_BUILDS]
    available_good = [r for r in discovery['runtimes']
                      if r.get('isAvailable') and r.get('platform') == 'iOS'
                      and r.get('buildversion') not in UNSTABLE_RUNTIME_BUILDS]
    checks = [
        dict(name='Faulty runtime is unavailable to every simctl caller', passed=not available_bad,
             observed=[r['buildversion'] for r in available_bad]),
        dict(name='Faulty runtime is not registered for automatic mounting', passed=not registered_bad,
             observed=[r['build'] for r in registered_bad]),
        dict(name='Healthy iOS runtimes remain available', passed=bool(available_good),
             observed=[r['buildversion'] for r in available_good]),
    ]
    (out / 'environment.json').write_text(json.dumps(dict(
        command=shlex.join([sys.executable, *sys.argv]), expected=__doc__,
        knownBadBuilds=list(UNSTABLE_RUNTIME_BUILDS), discovery=discovery,
        registration=registration), indent=2))
    (out / 'checks.json').write_text(json.dumps(checks, indent=2))
    print(json.dumps(checks), flush=True)
    if not all(check['passed'] for check in checks):
        sys.exit(1)


if __name__ == '__main__':
    main()
