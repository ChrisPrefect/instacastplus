import UIKit
import XCTest

final class NativeScrollTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.iteconomy.instacastplus")
    private let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
    }

    func testSystemAppearanceOnResumeAndColdStart() throws {
        try setSystemAppearance(dark: false)
        launch()
        try checkPodcasts(dark: false, name: "light-start")

        for attempt in 1...3 {
            try setSystemAppearance(dark: true)
            XCTAssertNotEqual(app.state, .notRunning)
            app.activate()
            try checkPodcasts(dark: true, name: "dark-resume-\(attempt)")

            try setSystemAppearance(dark: false)
            app.activate()
            try checkPodcasts(dark: false, name: "light-resume-\(attempt)")
        }

        app.terminate()
        try setSystemAppearance(dark: true)
        launch()
        try checkPodcasts(dark: true, name: "dark-cold-start")

        launch(mode: 1)
        try checkPodcasts(dark: false, name: "forced-light-on-dark-system")
        try setSystemAppearance(dark: false)
        launch(mode: 2)
        try checkPodcasts(dark: true, name: "forced-dark-on-light-system")
    }

    func testStaggeredSceneAppearanceOnResume() throws {
        try setSystemAppearance(dark: false)
        launch(library: "NAVIGATION_BAR_APPEARANCE_STAGGER_LIBRARY")
        try checkPodcasts(dark: false, name: "before-staggered-resume")
        settings.activate()
        let background = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            [.runningBackground, .runningBackgroundSuspended].contains(self.app.state)
        }, object: nil)
        XCTAssertEqual(XCTWaiter.wait(for: [background], timeout: 5), .completed)
        app.activate()
        try checkPodcasts(dark: true, name: "staggered-dark-resume")
    }

    private func launch(mode: Int = 0, library: String? = nil) {
        app.launchArguments = ["-onboard_will_show", "YES", "-AppearanceMode", String(mode), "-DarkModePureBlack", "YES"]
        app.launchEnvironment = library.map { ["DYLD_INSERT_LIBRARIES": $0] } ?? [:]
        app.launch()

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Nicht erlauben", "Don’t Allow", "Don't Allow"])).firstMatch
        if deny.waitForExistence(timeout: 2) { deny.tap() }
    }

    private func setSystemAppearance(dark: Bool) throws {
        settings.activate()
        let suffixes = dark ? [", Dark", ", Dunkel"] : [", Light", ", Hell"]
        let predicate = NSPredicate(format: "label ENDSWITH %@ OR label ENDSWITH %@", suffixes[0], suffixes[1])
        let choice = settings.buttons.matching(predicate).firstMatch
        if !choice.waitForExistence(timeout: 2) {
            let appearance = settings.buttons["com.apple.settings.appearance"]
            if appearance.exists { appearance.tap() }
        }
        XCTAssertTrue(choice.waitForExistence(timeout: 5), settings.debugDescription)
        if !choice.isSelected { choice.tap() }
        XCTAssertTrue(choice.isSelected, settings.debugDescription)
    }

    private func checkPodcasts(dark: Bool, name: String) throws {
        let bar = app.navigationBars["Podcasts"]
        XCTAssertTrue(bar.waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(bar.staticTexts["Podcasts"].exists)
        let buttons = [bar.buttons["Sidebar Item"], bar.buttons.element(boundBy: 1),
                       app.buttons["SubscriptionsAddPodcastButton"],
                       app.buttons.matching(NSPredicate(format: "label IN %@", ["Sort", "Sortieren"])).firstMatch]
        for button in buttons { XCTAssertTrue(button.isHittable, app.debugDescription) }

        let screenshot = XCUIScreen.main.screenshot()
        let evidence = XCTAttachment(screenshot: screenshot)
        evidence.name = name
        evidence.lifetime = .keepAlways
        add(evidence)

        let image = try XCTUnwrap(screenshot.image.cgImage)
        let frame = app.frame
        let header = try brightness(in: image, x: 0.27, y: bar.frame.midY / frame.height)
        let list = try brightness(in: image, x: 0.27, y: 0.4)
        print("\(name) expected \(dark ? "dark" : "light"), observed header \(header) and list \(list)")
        XCTAssertTrue(dark ? list < 64 : list > 180, "\(name): unexpected list brightness \(list)")
        XCTAssertTrue(dark ? header < 64 : header > 180, "\(name): unexpected header brightness \(header)")
    }

    private func brightness(in image: CGImage, x: CGFloat, y: CGFloat) throws -> UInt8 {
        let region = CGRect(x: x * CGFloat(image.width), y: y * CGFloat(image.height), width: 30, height: 15)
        let sample = try XCTUnwrap(image.cropping(to: region))
        var gray: UInt8 = 0
        try withUnsafeMutableBytes(of: &gray) { bytes in
            let context = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: 1, height: 1,
                bitsPerComponent: 8, bytesPerRow: 1, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0))
            context.draw(sample, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return gray
    }
}
