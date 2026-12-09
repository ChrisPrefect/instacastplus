import XCTest

final class ChapterArtworkZoomTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.iteconomy.instacastplus")
    let stateFile = URL(fileURLWithPath: "__PROBE_DIRECTORY__/state.json")

    struct State: Decodable {
        let ready: Bool
        let episode: String
        let title: String
        let playingArtwork: String
        let playerOffsetX: Double
        let playerPaging: Bool
        let x: Double
        let y: Double
        let originalWidth: Int
        let originalHeight: Int
        let detailWidth: Int
        let detailHeight: Int
        let detailTitle: String
        let scale: Double
        let offsetX: Double
        let overlays: Int
        let detailNavigationBar: Bool
        let coverOffset: Double
        let peakCoverOffset: Double
        let chapterRows: Int
        let bookmarkRows: Int
        let bookmarkHittable: Bool
        let time: Double
        let paused: Bool
    }

    func waitForState(_ description: String, timeout: TimeInterval = 12, matching condition: (State) -> Bool) throws -> State {
        let deadline = Date().addingTimeInterval(timeout)
        var lastState: State?
        repeat {
            if let data = try? Data(contentsOf: stateFile), let state = try? JSONDecoder().decode(State.self, from: data) {
                lastState = state
                if condition(state) { return state }
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        throw StateTimeout(description: "\(description): \(String(describing: lastState))")
    }

    private struct StateTimeout: LocalizedError {
        let description: String
        var errorDescription: String? { description }
    }

    func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func startScenario(_ name: String) throws {
        app.activate()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Nicht erlauben", "Don’t Allow", "Don't Allow"])
        ).firstMatch
        if deny.waitForExistence(timeout: 3) { deny.tap() }
        try Data(name.utf8).write(to: stateFile.deletingLastPathComponent().appendingPathComponent("start"), options: .atomic)
    }

    func seek(to seconds: Int) throws {
        try Data(String(seconds).utf8).write(to: stateFile.deletingLastPathComponent().appendingPathComponent("seek"), options: .atomic)
    }

    func testArtworkStaysFixedWithNothingBelowCover() throws {
        try startScenario("cover")
        let cover = try waitForState("The chapterless cover must be visible") {
            $0.ready && $0.episode == "Cover ohne Kapitel" && $0.chapterRows == 0 && $0.bookmarkRows == 0
        }
        let measure = stateFile.deletingLastPathComponent().appendingPathComponent("measure")
        try Data().write(to: measure)
        defer { try? FileManager.default.removeItem(at: measure) }
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: cover.x, dy: cover.y))
        let above = app.coordinate(withNormalizedOffset: CGVector(dx: cover.x, dy: cover.y - 0.18))
        capture("01-cover-before-drag")
        center.press(forDuration: 0.05, thenDragTo: above)
        let dragged = try waitForState("The chapterless cover must still be visible") { $0.ready && $0.episode == cover.episode }
        print("Cover without rows after upward drag: \(dragged)")
        XCTAssertLessThan(abs(dragged.coverOffset), 1, "An upward drag must leave a cover with no rows at the top")
        XCTAssertLessThan(dragged.peakCoverOffset, 1, "An empty player must keep the cover fixed during the drag")
        capture("02-cover-after-drag")

        app.buttons["Lesezeichen hinzufügen"].tap()
        let alert = app.alerts.firstMatch
        let title = alert.textFields.firstMatch
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Testlesezeichen")
        alert.buttons["OK"].tap()
        _ = try waitForState("One bookmark must appear below the chapterless cover") { $0.chapterRows == 0 && $0.bookmarkRows == 1 }
        let reveal = app.buttons["player.chapterList"]
        XCTAssertTrue(reveal.isHittable)
        reveal.tap()
        _ = try waitForState("The bookmark list must still scroll into view") { $0.coverOffset > 50 && $0.bookmarkHittable }
        capture("03-bookmark-visible-without-chapters")
    }

    func testChapterArtworkZoom() throws {
        try startScenario("chapters")
        let current = try waitForState("The playback chapter from the TestFlight screenshot must be visible") {
            $0.ready && $0.title.hasPrefix("Frage von Jan zu den Vorflügel") && $0.time >= 4077 && $0.y > 0.15 && $0.y < 0.6
        }
        if current.paused {
            app.buttons["Wiedergabe"].tap()
            _ = try waitForState("Playback must start before zooming") { !$0.paused && $0.time > current.time }
        }
        let artwork = app.coordinate(withNormalizedOffset: CGVector(dx: current.x, dy: current.y))
        let leftEdge = app.coordinate(withNormalizedOffset: CGVector(dx: current.x - 0.33, dy: current.y))
        let rightEdge = app.coordinate(withNormalizedOffset: CGVector(dx: current.x + 0.33, dy: current.y))
        leftEdge.press(forDuration: 0.05, thenDragTo: rightEdge)
        _ = try waitForState("The previous artwork must be visible") { $0.ready && $0.title.hasPrefix("Trecker im Wintereinsatz") }
        leftEdge.press(forDuration: 0.05, thenDragTo: rightEdge)
        let original = try waitForState("The pickup truck and seaplane artwork from TestFlight must be visible") {
            $0.ready && $0.title.hasPrefix("Umgebauter PickUp Truck")
        }
        XCTAssertGreaterThan(original.originalWidth, 0)
        XCTAssertEqual(original.overlays, 0, "Chapter artwork must have no overlay icon")
        print("Initial artwork and playback: \(original)")
        capture("01-player-with-chapter-artwork")
        artwork.tap()
        let viewer = app.scrollViews["ChapterArtworkZoom"]
        let opened = viewer.waitForExistence(timeout: 5)
        capture("02-after-tapping-artwork")
        XCTAssertTrue(opened, "Tapping the chapter artwork must open a zoomable viewer")
        guard opened else { return }

        let fitted = try waitForState("Viewer must show the source artwork fitted to the screen") { $0.detailWidth > 0 && $0.scale == 1 }
        print("Fitted detail: \(fitted)")
        XCTAssertEqual(fitted.detailWidth, original.originalWidth)
        XCTAssertEqual(fitted.detailHeight, original.originalHeight)
        XCTAssertEqual(fitted.detailTitle, original.title)
        XCTAssertFalse(fitted.detailNavigationBar, "The full-screen image must have no navigation bar")
        viewer.pinch(withScale: 2.5, velocity: 2)
        let zoomed = try waitForState("Native pinch must enlarge the artwork") { $0.scale > 1.5 }
        viewer.swipeLeft(velocity: .slow)
        let panned = try waitForState("Native pan must move the enlarged picture") { $0.offsetX > zoomed.offsetX + 20 }
        print("Zoomed detail after panning: \(panned)")
        XCTAssertFalse(panned.paused)
        XCTAssertGreaterThan(panned.time, original.time)
        capture("03-zoomed-and-panned")

        viewer.tap()
        let returned = try waitForState("Tapping the image must close it and return to the player with playback running") {
            $0.scale == 0 && $0.ready && !$0.paused
        }
        XCTAssertEqual(returned.title, original.title)
        XCTAssertGreaterThan(returned.time, panned.time)

        rightEdge.press(forDuration: 0.05, thenDragTo: leftEdge)
        let next = try waitForState("Horizontal paging must still show the adjacent chapter image") {
            $0.ready && $0.title.hasPrefix("Trecker im Wintereinsatz")
        }
        artwork.tap()
        XCTAssertTrue(viewer.waitForExistence(timeout: 5))
        let reopened = try waitForState("The next image must open at fit without inheriting zoom") {
            $0.detailTitle == next.title && $0.scale == 1
        }
        print("Adjacent artwork reopened: \(reopened)")
        XCTAssertEqual(reopened.detailWidth, next.originalWidth)
        XCTAssertEqual(reopened.detailHeight, next.originalHeight)

        viewer.swipeRight()
        let previousPage = try? waitForState("A right swipe in fullscreen must open the preceding chapter image", timeout: 4) {
            $0.detailTitle == original.title && $0.scale == 1
        }
        XCTAssertNotNil(previousPage, "A right swipe in fullscreen must open the preceding chapter image")
        if previousPage != nil {
            viewer.swipeLeft()
            _ = try waitForState("A left swipe in fullscreen must open the next chapter image") {
                $0.detailTitle == next.title && $0.scale == 1
            }
        }
        try seek(to: 4600)
        let fullscreenBoundary = try waitForState("Playback must cross the artwork marker at 4602 s") {
            $0.playingArtwork.hasPrefix("Foto vom Testflugzeug") && $0.time >= 4602
        }
        XCTAssertEqual(fullscreenBoundary.detailTitle, next.title)
        let fullscreenAfterTimeout = try waitForState("Playback must pass the player timeout while fullscreen stays open", timeout: 40) {
            $0.time >= 4633
        }
        XCTAssertEqual(fullscreenAfterTimeout.detailTitle, next.title)
        XCTAssertFalse(fullscreenAfterTimeout.paused)
        capture("04-fullscreen-after-artwork-marker-and-timeout")

        if previousPage != nil {
            viewer.swipeLeft()
            _ = try waitForState("The next fullscreen image must still be reachable after the timeout") {
                $0.detailTitle == current.title && $0.scale == 1
            }
        }
        viewer.tap()
        let closed = try waitForState("Tapping the fitted image must also close it") { $0.scale == 0 && $0.ready }
        XCTAssertEqual(closed.title, previousPage != nil ? current.title : next.title)
        leftEdge.press(forDuration: 0.05, thenDragTo: rightEdge)
        let manual = try waitForState("A swipe in the player must select a different image") {
            $0.ready && !$0.playerPaging && !$0.title.isEmpty && $0.title != closed.title && $0.title != $0.playingArtwork
        }
        let swipedAt = Date()
        try seek(to: 4671)
        let playerBoundary = try waitForState("Playback must cross the next artwork marker in the player") {
            $0.playingArtwork.hasPrefix("Frage von Florian") && $0.time >= 4673
        }
        print("Manual artwork at playback marker: \(playerBoundary)")
        XCTAssertEqual(playerBoundary.title, manual.title, "A new artwork timestamp must preserve the manually selected image")
        XCTAssertEqual(playerBoundary.playerOffsetX, manual.playerOffsetX, accuracy: 1)
        capture("05-player-at-new-artwork-marker")
        let resumed = try waitForState("The player must return to the latest playback image after timeout", timeout: 33) {
            $0.title == $0.playingArtwork && $0.title.hasPrefix("Frage von Florian")
        }
        XCTAssertGreaterThanOrEqual(Date().timeIntervalSince(swipedAt), 28.5)
        print("Player returned after timeout: \(resumed)")
        capture("06-player-after-timeout")
    }
}
