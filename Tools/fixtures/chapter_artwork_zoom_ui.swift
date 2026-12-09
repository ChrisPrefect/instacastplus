import XCTest

final class ChapterArtworkZoomTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.iteconomy.instacastplus")
    let stateFile = URL(fileURLWithPath: "__PROBE_DIRECTORY__/state.json")

    struct State: Decodable {
        let ready: Bool
        let title: String
        let x: Double
        let y: Double
        let originalWidth: Int
        let originalHeight: Int
        let detailWidth: Int
        let detailHeight: Int
        let detailTitle: String
        let scale: Double
        let offsetX: Double
        let time: Double
        let paused: Bool
    }

    func waitForState(_ description: String, matching condition: (State) -> Bool) throws -> State {
        let deadline = Date().addingTimeInterval(12)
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

    func testChapterArtworkZoom() throws {
        app.activate()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.buttons.matching(
            NSPredicate(format: "label IN %@", ["Nicht erlauben", "Don’t Allow", "Don't Allow"])
        ).firstMatch
        if deny.waitForExistence(timeout: 3) { deny.tap() }
        try Data().write(to: stateFile.deletingLastPathComponent().appendingPathComponent("start"))
        let current = try waitForState("The playback chapter from the TestFlight screenshot must be visible") {
            $0.ready && $0.title.hasPrefix("Frage von Jan zu den Vorflügel") && $0.time >= 4077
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
        viewer.pinch(withScale: 2.5, velocity: 2)
        let zoomed = try waitForState("Native pinch must enlarge the artwork") { $0.scale > 1.5 }
        viewer.swipeLeft(velocity: .slow)
        let panned = try waitForState("Native pan must move the enlarged picture") { $0.offsetX > zoomed.offsetX + 20 }
        print("Zoomed detail after panning: \(panned)")
        XCTAssertFalse(panned.paused)
        XCTAssertGreaterThan(panned.time, original.time)
        capture("03-zoomed-and-panned")

        let close = app.buttons["CloseChapterArtworkZoom"]
        XCTAssertTrue(close.isHittable)
        close.tap()
        let returned = try waitForState("Closing the viewer must return to the player with playback running") {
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
        close.tap()
        capture("04-returned-to-player")
    }
}
