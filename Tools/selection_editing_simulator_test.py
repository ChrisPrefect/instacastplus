#!/usr/bin/env python3
"""E2E for Olaf's mixed normal/selection rows (TestFlight 20 November 2026).

Runs the real app, Core Data smart list and UIKit edit action, then selects rows,
recycles cells by scrolling, reloads rows and returns from background. Evidence
retains exact commands, fixtures, source/binary hashes, snapshots and screenshots.
The probe observes live cell geometry; it does not replace production behavior.
"""
import argparse
from functools import partial
import hashlib
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import shlex
import shutil
import subprocess
import threading
import time
import uuid
import wave

ROOT = Path(__file__).resolve().parents[1]
BUNDLE = 'com.iteconomy.instacastplus'
p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--udid', required=True)
p.add_argument('--app', required=True, type=Path)
p.add_argument('--evidence', required=True, type=Path)
p.add_argument('--require-diagnostics', action='store_true', help='Require production selection-state records in the exported diagnostic log')
p.add_argument('--short-list', action='store_true', help='Exercise the reported selection flow on a nine-episode list')
p.add_argument('--tap-opens-menu', action='store_true', help='Exercise selection when tapping an episode normally opens its menu')
args = p.parse_args()
out = args.evidence.resolve(); out.mkdir(parents=True, exist_ok=True)


def run(command, check=True, env=None):
    result = subprocess.run(command, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, env=env)
    with (out / 'commands.log').open('a') as log:
        log.write(shlex.join(command) + '\n' + result.stdout)
    if check and result.returncode:
        raise RuntimeError(result.stdout)
    return result.stdout.strip()


devices = json.loads(run(['xcrun', 'simctl', 'list', 'devices', '-j']))['devices']
runtime, device = next((r,d) for r,ds in devices.items() for d in ds if d['udid'] == args.udid)
assert device['name'] == 'Instacast Selection Regression' and device['state'] == 'Booted'
sdk = run(['xcrun', '--sdk', 'iphonesimulator', '--show-sdk-path'])
probe = ROOT / 'Tools/fixtures/selection_editing_probe.m'; library = out / 'SelectionEditingProbe.dylib'
run(['xcrun', 'clang', '-dynamiclib', '-fobjc-arc', '-target', 'arm64-apple-ios17.0-simulator',
     '-isysroot', sdk, '-framework', 'UIKit', '-framework', 'CoreData', str(probe), '-o', str(library)])
run(['codesign', '-s', '-', str(library)])
run(['xcrun', 'simctl', 'terminate', args.udid, BUNDLE], check=False)
run(['xcrun', 'simctl', 'uninstall', args.udid, BUNDLE], check=False)
run(['xcrun', 'simctl', 'install', args.udid, str(args.app.resolve())])
container = Path(run(['xcrun', 'simctl', 'get_app_container', args.udid, BUNDLE, 'data']))
directory = container / 'Documents/SelectionEditingProbe'; directory.mkdir(parents=True, exist_ok=True)
with wave.open(str(out/'fixture.wav'),'wb') as audio:
    audio.setparams((1,2,8000,0,'NONE','not compressed'))
    audio.writeframes(b'\0\0'*8000*60)
shutil.copy2(out/'fixture.wav',directory/'fixture.wav')
run(['xcrun','simctl','ui',args.udid,'appearance','light' if args.short_list else 'dark'])
for name in ['command.json', 'reply.json']:
    (directory / name).unlink(missing_ok=True)
files = [probe, Path(__file__).resolve(), ROOT / 'Classes/EpisodesTableViewCell.m', ROOT / 'Classes/EpisodesTableViewController.m']
shutil.copy2(probe,out/probe.name)
shutil.copy2(Path(__file__).resolve(),out/Path(__file__).name)
(out / 'environment.json').write_text(json.dumps(dict(
    command=shlex.join(['python3', *os.sys.argv]), device=device, runtime=runtime,
    fixture=('16 unplayed episodes of different heights in the neue Episoden smart list; seven marked by swipe before selecting from the remaining nine; paused 60-second WAV player'
             if args.short_list else 'Nine unplayed episodes with TapOnEpisodeAction set to Open Context Menu.'
             if args.tap_opens_menu else '80 unplayed episodes of different heights in the neue Episoden smart list; add three more during selection; paused 60-second WAV player'),
    expected=('Enter selection while scrolled down. The two rows revealed at the top can be selected and downloaded with a previously selected episode.'
              if args.short_list else 'A tap in selection mode selects the episode. Normal taps open the episode menu after leaving selection.'
              if args.tap_opens_menu else 'Every visible row shows the editing layout and keeps its cover; no Play button in selection mode; normal layout returns on exit'),
    sourceSHA256={str(f.relative_to(ROOT)):hashlib.sha256(f.read_bytes()).hexdigest() for f in files},
    binarySHA256={f.name:hashlib.sha256(f.read_bytes()).hexdigest() for f in args.app.glob('InstacastPlus*') if f.is_file()}), indent=2))
launch_arguments = ['-AppleLanguages', '(de)', '-EnableCachingOver3G', 'YES']
if args.tap_opens_menu:
    launch_arguments.extend(['-TapOnEpisodeAction', '2'])
run(['xcrun', 'simctl', 'launch', f'--stdout={out / "stdout.log"}', f'--stderr={out / "stderr.log"}',
     args.udid, BUNDLE, *launch_arguments],
    env=dict(os.environ, SIMCTL_CHILD_DYLD_INSERT_LIBRARIES=str(library)))
project=out/'Startup.xcodeproj';project.mkdir(exist_ok=True)
shutil.copy2(ROOT/'Tools/fixtures/chapter_scroll_ui_project.pbxproj',project/'project.pbxproj')
(out/'NativeScrollTests.swift').write_text('''import XCTest
final class NativeScrollTests:XCTestCase {
 func testStartup() {
  XCUIApplication(bundleIdentifier:"com.iteconomy.instacastplus").activate()
  let system=XCUIApplication(bundleIdentifier:"com.apple.springboard")
  for title in ["Nicht erlauben","Don't Allow","Don’t Allow"] {
   let button=system.alerts.buttons[title]
   if button.waitForExistence(timeout:1) {button.tap();break}
  }
  XCTAssertEqual(system.alerts.count,0,system.debugDescription)
 }
}
''')
native=run(['xcodebuild','-project',str(project),'-scheme','NativeScrollTests','-destination','platform=iOS Simulator,id='+args.udid,
            '-derivedDataPath',str(out/'NativeDerived'),'-parallel-testing-enabled','NO','-resultBundlePath',str(out/'startup.xcresult'),'test'],check=False)
assert '** TEST SUCCEEDED **' in native,native[-3500:]


def command(action='status', **params):
    request = dict(id=str(uuid.uuid4()), action=action, **params)
    (directory / 'command.tmp').write_text(json.dumps(request)); (directory / 'command.tmp').replace(directory / 'command.json')
    deadline = time.monotonic()+30
    while time.monotonic()<deadline:
        try:
            reply=json.loads((directory / 'reply.json').read_text())
            if reply.get('id')==request['id']:
                with (out / 'observations.jsonl').open('a') as log: log.write(json.dumps(dict(request=request,reply=reply))+'\n')
                assert 'error' not in reply, reply
                return reply
        except (FileNotFoundError,json.JSONDecodeError): pass
        time.sleep(.05)
    raise AssertionError(request)


def wait(predicate):
    deadline=time.monotonic()+20
    while time.monotonic()<deadline:
        state=command()
        if predicate(state): return state
        time.sleep(.05)
    raise AssertionError(state)


checks=[]


def native_phase(name, body):
    (out/'NativeScrollTests.swift').write_text('''import XCTest
final class NativeScrollTests:XCTestCase {
 func testTransition() {
  continueAfterFailure = false
  let app=XCUIApplication(bundleIdentifier:"com.iteconomy.instacastplus")
  app.activate()
''' + body + '''
  let evidence=XCTAttachment(screenshot:app.screenshot());evidence.lifetime = .keepAlways;add(evidence)
 }
}
''')
    native=run(['xcodebuild','-project',str(project),'-scheme','NativeScrollTests','-destination','platform=iOS Simulator,id='+args.udid,
                '-derivedDataPath',str(out/'NativeDerived'),'-parallel-testing-enabled','NO','-resultBundlePath',str(out/(name+'.xcresult')),'test'],check=False)
    assert '** TEST SUCCEEDED **' in native,native[-3500:]


def check(name, editing=True, required_rows=()):
    state=command()
    cells=state['visible']
    passed=bool(cells) and all(c['editing']==editing and c['playHidden']==editing and c['imageWidth']>0
                              and (c['contentX']>=40 if editing else abs(c['contentX'])<1) for c in cells)
    passed = passed and set(required_rows).issubset(c['row'] for c in cells)
    checks.append(dict(name=name,passed=passed,observed=state))
    (out / 'checks.json').write_text(json.dumps(checks,indent=2))
    run(['xcrun','simctl','io',args.udid,'screenshot',str(out/(name+'.png'))])
    print(name, 'PASS' if passed else 'FAIL',json.dumps(cells),flush=True)


def short_list_flow(download_base_url):
    command('seed', episodeCount=16, downloadBaseURL=download_base_url)
    wait(lambda s: s['rows']==16 and s['visible'] and s['playerReady'])
    native_phase('mark-episodes-by-swiping', r'''
  let table = app.tables.firstMatch
  for number in [4, 6, 7, 10, 11, 13, 14] {
   let title = table.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", String(format: " %02d", number))).firstMatch
   let lowerEdge = table.frame.maxY - 110
   for _ in 0..<4 where !title.isHittable || title.frame.midY > lowerEdge {
    let lower = table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.68))
    let upper = table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.38))
    lower.press(forDuration: 0.04, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0)
   }
   XCTAssertTrue(title.isHittable && title.frame.midY <= lowerEdge, "Episode \(number) is outside the swipe area")
   let origin = app.coordinate(withNormalizedOffset: .zero)
   let y = title.frame.midY
   let start = origin.withOffset(CGVector(dx: 40, dy: y))
   let end = origin.withOffset(CGVector(dx: table.frame.maxX - 12, dy: y))
   start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
   XCTAssertTrue(title.waitForNonExistence(timeout: 5), "Swipe did not mark episode \(number) as played")
  }
''')
    native_phase('prepare-top-rows-before-editing', '''
  let appOrigin = app.coordinate(withNormalizedOffset: .zero)
  let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.20))
  let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.50, dy: 0.67))
  lower.press(forDuration: 0.04, thenDragTo: upper, withVelocity: .slow, thenHoldForDuration: 0)
  upper.press(forDuration: 0.04, thenDragTo: lower, withVelocity: .fast, thenHoldForDuration: 0)
  let table = app.tables.firstMatch
  let first = table.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " 00")).firstMatch
  XCTAssertTrue(first.isHittable, app.debugDescription)
  let third = table.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " 02")).firstMatch
  let distance = third.frame.minY - table.frame.minY + 6
  let start = appOrigin.withOffset(CGVector(dx: table.frame.midX, dy: table.frame.maxY - 155))
  let end = start.withOffset(CGVector(dx: 0, dy: -distance))
  start.press(forDuration: 0.04, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0)
''')
    wait(lambda s: s['rows'] == 9 and s['visible'] and s['visible'][0]['row'] == 2)
    command('prepared-first-rows')
    native_phase('enter-selection-with-top-rows-offscreen', '''
  let table = app.tables.firstMatch
  let selected = table.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " 09")).firstMatch
  XCTAssertTrue(selected.isHittable)
  let point = app.coordinate(withNormalizedOffset: .zero)
   .withOffset(CGVector(dx: selected.frame.midX, dy: selected.frame.midY))
  app.buttons["Bearbeiten"].firstMatch.tap()
  point.tap()
''')
    state = command()
    assert state['rows'] == 9 and {0, 1}.isdisjoint(cell['row'] for cell in state['visible']) and state['selectedRows'] == [6], state
    command('prepared-first-rows')
    check('selection-before-scrolling')
    native_phase('scroll-to-newest-in-selection', '''
  let upper = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.33))
  let lower = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.64))
  upper.press(forDuration: 0.04, thenDragTo: lower, withVelocity: .slow, thenHoldForDuration: 0)
''')
    check('newly-visible-rows', required_rows=(0, 1))
    command('prepared-first-rows')
    native_phase('select-both-newly-visible-episodes', '''
  let table = app.tables.firstMatch
  table.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", " 00")).firstMatch.tap()
  table.staticTexts["Auswahlfolge 01"].tap()
''')
    selection = command()
    assert sorted(selection['selectedRows']) == [0, 1, 6], selection
    native_phase('download-selected-episodes', '''
  let download = app.buttons["Download"].firstMatch
  XCTAssertTrue(download.isEnabled, app.debugDescription)
  download.tap()
  XCTAssertTrue(app.buttons["Fertig"].firstMatch.waitForNonExistence(timeout: 10))
''')
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        state = command('downloads')
        if len(state['downloadSizes']) >= 3:
            break
        time.sleep(.2)
    size = (out/'fixture.wav').stat().st_size
    expected = {0: size, 1: size, 9: size}
    observed = {int(title[-2:]): length for title, length in state['downloadSizes'].items()}
    checks.append(dict(name='downloaded-selected-episodes', passed=observed == expected,
                       expected=expected, observed=observed))
    (out / 'checks.json').write_text(json.dumps(checks, indent=2))


def long_list_flow():
    command('seed');state=wait(lambda s:s['rows']>=25 and bool(s['visible']) and s['playerReady'])
    command('scroll',row=0)
    command('toggle');wait(lambda s:s['editing'])
    command('select',row=1);command('select',row=3)
    check('enter-selection')
    while state['rows']<80:
        count=state['rows'];command('scroll',row=count-1);state=wait(lambda s:s['rows']>count)
        check('page-in-selection-'+str(count))
    for row in [25,55,0]:
        command('scroll',row=row);check('scroll-'+str(row))
    command('reload');check('reload-in-selection')
    command('refresh');wait(lambda s:not s['loading'] and not s['replacing']);check('refresh-in-selection')
    native_phase('selection-lifecycle', '''
  app.tables.firstMatch.swipeUp()
  app.tables.firstMatch.swipeDown()
  XCUIDevice.shared.orientation = .landscapeLeft
  XCUIDevice.shared.orientation = .portrait
  XCUIDevice.shared.press(.home)
  app.activate()
  XCTAssertTrue(app.buttons["Fertig"].firstMatch.waitForExistence(timeout:10),app.debugDescription)
''')
    check('selection-after-lifecycle')
    command('toggle');wait(lambda s:not s['editing']);check('exit-selection',editing=False)
    command('scroll',row=0)
    native_phase('swipe-to-selection', '''
  app.tables.firstMatch.cells.element(boundBy:1).swipeLeft()
  app.buttons["Bearbeiten"].firstMatch.tap()
  // The first tap closes an open UIKit swipe; the next enters multi-selection.
  if !app.buttons["Fertig"].firstMatch.exists {app.buttons["Bearbeiten"].firstMatch.tap()}
  XCTAssertTrue(app.buttons["Fertig"].firstMatch.waitForExistence(timeout:10),app.debugDescription)
  app.buttons["alle"].firstMatch.tap()
  for row in [0,1,3] {app.tables.firstMatch.cells.element(boundBy:row).tap()}
''')
    check('selection-after-swipe')
    command('arrivals');wait(lambda s:not s['loading'] and not s['replacing']);check('selection-after-arrivals')
    for cycle in range(12):
        command('toggle');command('refresh');command('toggle')
        wait(lambda s:not s['loading'] and not s['replacing'])
        command('scroll',row=25 if cycle%2==0 else 0)
        check('reenter-during-refresh-'+str(cycle))


def menu_selection_flow():
    command('seed', episodeCount=9)
    wait(lambda s: s['rows'] == 9 and s['visible'] and s['playerReady'])
    native_phase('select-episode-with-tap-menu-enabled', '''
  let episode = app.tables.firstMatch.staticTexts["Auswahlfolge 01"]
  XCTAssertTrue(episode.isHittable, app.debugDescription)
  let point = app.coordinate(withNormalizedOffset: .zero)
   .withOffset(CGVector(dx: episode.frame.midX, dy: episode.frame.midY))
  app.buttons["Bearbeiten"].firstMatch.tap()
  point.tap()
''')
    state = command()
    selected = state['selectedRows']
    passed = state['editing'] and selected == [1]
    checks.append(dict(name='episode-tap-selects-in-editing', passed=passed, expected=[1], observed=selected))
    (out/'checks.json').write_text(json.dumps(checks, indent=2))
    print('episode-tap-selects-in-editing', 'PASS' if passed else 'FAIL', json.dumps(state), flush=True)
    if passed:
        native_phase('tap-menu-restored-after-selection', '''
  app.buttons["Fertig"].firstMatch.tap()
  app.tables.firstMatch.staticTexts["Auswahlfolge 01"].tap()
  XCTAssertTrue(app.buttons["Shownotes"].firstMatch.waitForExistence(timeout: 5), app.debugDescription)
''')
        checks.append(dict(name='normal-tap-menu-after-editing', passed=True))
        (out/'checks.json').write_text(json.dumps(checks, indent=2))


def check_short_list_diagnostics(selection):
    snapshots = [event['metadata'] for event in selection if event['message'] == 'state']
    before = next((state for state in snapshots if state['reason'] == 'editing-before'), {})
    settled = [state for state in snapshots if state['reason'] == 'scroll-settled']
    screen = next((state for state in settled
                   if {0, 1}.issubset(row['row'] for row in json.loads(state['visibleRows']))), {})
    attempts = [int(state.get('affectedRow', '-1')) for state in snapshots if state['reason'] == 'selected']
    download = next((state for state in snapshots if state['reason'] == 'download-requested'), {})
    prepared = json.loads(before.get('preparedRows', '[]'))
    visible = {row['row']: row for row in json.loads(screen.get('visibleRows', '[]'))}
    details = {
        'settingsRecorded': bool(before.get('contentSizeCategory')) and
                            {'tapAction', 'swipeLeftAction', 'swipeRightAction', 'fontSizeLarger',
                             'tablePrefetching', 'contentOffsetY'}.issubset(before),
        'preparedRowRecorded': any(row['row'] == 1 and not row['editing'] and row['contentX'] == 0
                                   for row in prepared),
        'topRowsObservedAfterScroll': {0, 1}.issubset(visible) and
                                      all(visible[i]['editing'] and visible[i].get('editControl') and
                                          visible[i].get('menuHidden') and visible[i]['contentX'] > 0 for i in (0, 1)),
        'selectedRowsRecorded': attempts == [6, 0, 1],
        'downloadSelectionRecorded': download.get('selectedCount') == '3',
    }
    return dict(name='download-selection-diagnostic-trace', passed=all(details.values()),
                details=details, observed=snapshots)


try:
    if args.short_list:
        media = out/'media'
        media.mkdir(exist_ok=True)
        for episode in range(16):
            os.link(out/'fixture.wav', media/f'episode-{episode:02d}.wav')
        handler = partial(SimpleHTTPRequestHandler, directory=str(media))
        with ThreadingHTTPServer(('127.0.0.1', 0), handler) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                short_list_flow(f'http://127.0.0.1:{server.server_port}/')
                if args.require_diagnostics:
                    command('export-diagnostics')
                    attachment = 'InstacastPlus-CrashLogs.txt'
                    shutil.copy2(directory / attachment, out / attachment)
            finally:
                server.shutdown()
                thread.join()
    elif args.tap_opens_menu:
        menu_selection_flow()
    else:
        long_list_flow()
finally:
    shutil.copytree(container/'Documents/Logs',out/'Logs',dirs_exist_ok=True)
    run(['xcrun','simctl','terminate',args.udid,BUNDLE],check=False)
if args.require_diagnostics:
    if args.short_list:
        mail_attachment = (out / 'InstacastPlus-CrashLogs.txt').read_text()
        sections = mail_attachment.split('\n===== ', 1)
        header = '===== Diagnostics.jsonl =====\n'
        assert sections[0].startswith(header), sections[0][:100]
        log = sections[0][len(header):]
    else:
        log = (out/'Logs/Diagnostics.jsonl').read_text()
    events=[json.loads(line) for line in log.splitlines() if line.strip()]
    selection=[event for event in events if event.get('category')=='episode-selection']
    if args.short_list:
        trace = check_short_list_diagnostics(selection)
        checks.append(trace)
        print(trace['name'], 'PASS' if trace['passed'] else 'FAIL', trace['details'], flush=True)
    else:
        reasons={event.get('metadata',{}).get('reason') for event in selection}
        required={'editing-requested','editing-applied','selected','deselected','reload-completed','cell-transition'}
        passed=required.issubset(reasons)
        checks.append(dict(name='selection-diagnostics',passed=passed,observed=selection))
        print('selection-diagnostics','PASS' if passed else 'FAIL',sorted(str(r) for r in reasons),flush=True)
    (out/'checks.json').write_text(json.dumps(checks,indent=2))
raise SystemExit(0 if all(c['passed'] for c in checks) else 1)
