#!/usr/bin/env python3
"""Real-app E2E for a failed stream cache alongside a successful manual download.

Use a fresh, booted iOS simulator and the repository's WAV fixture:
  python3 Tools/stream_download_failure_simulator_test.py --udid <udid> --app <InstacastPlus.app> \
    --fixture Tools/fixtures/server-sponsor-e2e/fixture.wav --prepare-ui --evidence <directory>

The stream's HTTP response is cut short only after the other download has started.
Check the live Downloads row, reopen it with an older saved error, and tap Retry.
"""
from pathlib import Path
import plistlib

# Share the injected app driver, XCTest runner and evidence helpers.
_base = Path(__file__).resolve().with_name('silence_trim_simulator_test.py')
exec(compile(_base.read_text().split('\nDURATION = 6511', 1)[0], str(_base), 'exec'))

stream_started, other_started = threading.Event(), threading.Event()
break_stream, finish_other, recover_stream = (threading.Event() for _ in range(3))
expected = 'Die Verbindung zur Audioquelle dieser Folge ist fehlgeschlagen.'
old_description = ('Das Streaming wurde beendet, bevor die Folge gespeichert werden konnte. '
                   'Prüfe die Verbindung und versuche es erneut.')


def serve_audio(peer):
    is_stream = peer.path == '/episode.wav'
    (stream_started if is_stream else other_started).set()
    assert (break_stream if is_stream else finish_other).wait(25), peer.path
    ranged = peer.headers.get('Range')
    start, end = 0, len(fixture) - 1
    if ranged:
        first, last = ranged.removeprefix('bytes=').split('-', 1)
        start, end = int(first), min(int(last) if last else end, end)
    failed = is_stream and not recover_stream.is_set()
    peer.send_response(206 if ranged else 200)
    peer.send_header('Content-Type', 'audio/wav')
    peer.send_header('Content-Length', str(end - start + 1))
    peer.send_header('Accept-Ranges', 'bytes')
    if ranged:
        peer.send_header('Content-Range', f'bytes {start}-{end}/{len(fixture)}')
    peer.end_headers()
    stop = min(end + 1, start + 32768) if failed else end + 1
    peer.close_connection = failed
    requests.append(dict(path=peer.path, range=ranged, sent=stop - start, truncated=failed))
    try:
        peer.wfile.write(fixture[start:stop])
    except (BrokenPipeError, ConnectionResetError):
        pass


Peer.do_GET = serve_audio


def until(probe, seconds=30):
    deadline = time.monotonic() + seconds
    while time.monotonic() < deadline:
        result = probe()
        if result:
            return result
        time.sleep(.1)
    raise AssertionError(f'Timed out waiting for {probe.__name__}')


def open_downloads(name, retry=False):
    # Record the actual label even on a failing build, then exercise its retry button.
    body = r'''
 func testDownloads() {
  let app = XCUIApplication(bundleIdentifier: "com.iteconomy.instacastplus")
  app.activate()
  let screen = app.navigationBars["Downloads"]
  if !screen.exists {
   app.navigationBars.firstMatch.buttons.firstMatch.tap()
   let menuItem = app.staticTexts["Downloads"].firstMatch
   XCTAssertTrue(menuItem.waitForExistence(timeout: 5), app.debugDescription)
   menuItem.tap()
  }
  XCTAssertTrue(screen.waitForExistence(timeout: 5), app.debugDescription)
  let row = app.cells.containing(.staticText, identifier: "Stream-Testfolge").firstMatch
  XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
  print("DOWNLOAD_ROW:", row.staticTexts.allElementsBoundByIndex.map(\.label).joined(separator: " / "))
  let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
  shot.name = "downloads"; shot.lifetime = .keepAlways; add(shot)
'''
    if retry:
        body += '''
  let retry = row.buttons["Erneut versuchen"].firstMatch
  XCTAssertTrue(retry.exists, row.debugDescription)
  retry.tap()
  XCTAssertTrue(app.buttons["Pause"].waitForNonExistence(timeout: 20), app.debugDescription)
  XCTAssertFalse(app.buttons["Alle abbrechen"].exists, app.debugDescription)
  let completed = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
  completed.name = "after-retry"; completed.lifetime = .keepAlways; add(completed)
'''
    succeeded = ui_test(name, body + '\n }')
    log = out / f'{name}.log'
    label = next((line for line in log.read_text().splitlines() if line.startswith('DOWNLOAD_ROW:')), '')
    check(name, expected in label and 'Prüfe die Verbindung' not in label, label)
    if retry:
        check('Retry hides the download controls', succeeded, str(log))
        check_completed_screen(name)
    else:
        assert succeeded, log
        screenshot(name)


def check_completed_screen(name):
    # The simulator accessibility snapshot can retain a removed cell. Verify the rendered list.
    images = out / 'retry-screenshots'
    run(['xcrun', 'xcresulttool', 'export', 'attachments', '--path', str(out / f'{name}.xcresult'),
         '--output-path', str(images), '--filter', '*.png'])
    attachments = json.loads((images / 'manifest.json').read_text())[0]['attachments']
    completed = next(images / item['exportedFileName'] for item in attachments
                     if item['suggestedHumanReadableName'].startswith('after-retry_'))
    text_recognition = r'''
import Foundation
import Vision
let texts = try CommandLine.arguments.dropFirst().map { path in
    let request = VNRecognizeTextRequest()
    request.recognitionLanguages = ["de-DE", "en-US"]
    try VNImageRequestHandler(url: URL(fileURLWithPath: path)).perform([request])
    return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
}
print(String(decoding: try JSONEncoder().encode(texts), as: UTF8.self))
'''
    before, after = json.loads(run(['xcrun', 'swift', '-e', text_recognition,
                                     str(out / 'live-error.png'), str(completed)]))
    check('The rendered Downloads screen no longer shows the finished row or controls',
          'Stream-Testfolge' in before and 'Downloads' in after
          and all(text not in after for text in ('Stream-Testfolge', 'Pause', 'Alle abbrechen')),
          dict(before=before, after=after))


try:
    command('defaults', values={'PlayerSilenceTrimEnabled': False, 'AutoDownloadWhileStreaming': True,
                                'EnableStreamingOver3G': True, 'EnableCachingOver3G': True})
    for name, title, url in [('stream', 'Stream-Testfolge', f'{base}/episode.wav'),
                             ('other', 'Paralleler Download', f'http://localhost:{server.server_port}/other.wav')]:
        seed = command('seed', name=name, title=title, feedTitle='Download-E2E',
                       url=url, duration=115, byteSize=len(fixture), mime='audio/wav', subscribed=True)
        if name == 'stream':
            failed_hash = seed['episodeHash']
    command('present', name='stream', at=0, autostart=True)
    assert stream_started.wait(12), 'No HTTP request from the stream cache'
    assert command('cache', name='other')['started']
    assert other_started.wait(12), 'The parallel download did not request the audio'
    break_stream.set()

    failed_file = (container / 'Documents/Data/FailedEpisodeDownloads'
                   / (hashlib.md5(failed_hash.encode()).hexdigest() + '.failed-download'))
    until(failed_file.exists)
    error = plistlib.loads(failed_file.read_bytes())
    assert (error['errorDomain'], error['errorCode']) == ('ICStreamingCacheErrorDomain', 3), error
    (out / 'fresh-failure.json').write_text(json.dumps(error, indent=2, ensure_ascii=False))
    finish_other.set()
    command('close')
    command('dismissPlayer')
    other = wait(lambda state: state.get('cached'), 30)
    check('Parallel download completes while stream failure is saved',
          other['cached'] and failed_file.exists(), other)
    open_downloads('live-error')

    run(['xcrun', 'simctl', 'terminate', args.udid, BUNDLE])
    failed_file.write_bytes(plistlib.dumps(dict(error, errorDescription=old_description), fmt=plistlib.FMT_BINARY))
    run(['xcrun', 'simctl', 'launch', f'--stderr={out / "restored-stderr.log"}',
         args.udid, BUNDLE, '-AppleLanguages', '(de)'])
    recover_stream.set()
    open_downloads('restored-error-and-retry', retry=True)
    until(lambda: not failed_file.exists())
    audio = list((container / 'Documents/Episodes').rglob('*.wav'))
    hashes = [hashlib.sha256(path.read_bytes()).hexdigest() for path in audio]
    expected_hash = hashlib.sha256(fixture).hexdigest()
    check('Retry clears the saved error and both complete audio files match the source',
          hashes.count(expected_hash) == 2, hashes, expected=expected_hash)
finally:
    (out / 'http.json').write_text(json.dumps(requests, indent=2))
    run(['xcrun', 'simctl', 'terminate', args.udid, BUNDLE], check=False)
    server.shutdown()

sys.exit(0 if all(result['passed'] for result in checks) else 1)
