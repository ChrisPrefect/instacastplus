import UIKit
import XCTest

final class NativeScrollTests: XCTestCase {
    private let app = XCUIApplication(bundleIdentifier: "com.iteconomy.instacastplus")

    private func capture(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func sidebar(_ title: String) {
        app.navigationBars.buttons.firstMatch.tap()
        let item = app.descendants(matching: .any)[title].firstMatch
        XCTAssertTrue(item.waitForExistence(timeout: 5), app.debugDescription)
        item.tap()
    }

    private func checkBadge(_ title: String, enabled: Bool, blue: Bool = false) throws {
        let row = app.cells.containing(.staticText, identifier: title).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), app.debugDescription)
        // Sample the rendered trailing area only, excluding the artwork and switch.
        let image = try XCTUnwrap(row.screenshot().image.cgImage)
        let width = Int(row.frame.width), height = Int(row.frame.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        try pixels.withUnsafeMutableBytes { bytes in
            let ctx = try XCTUnwrap(CGContext(data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        }
        var colored = 0
        for y in 0..<height {
            for x in (width - 85)..<width {
                let offset = 4 * (y * width + x)
                let r = Int(pixels[offset]), b = Int(pixels[offset + 2])
                if enabled ? (blue ? b - r > 100 : r - b > 100) : abs(r - b) > 100 { colored += 1 }
            }
        }
        print("\(title) expected badge=\(enabled) blue=\(blue), observed \(colored) colored points")
        if enabled { XCTAssertGreaterThan(colored, 180) }
        else { XCTAssertEqual(colored, 0) }
    }

    private func podcasts(enabled: Bool, blue: Bool = false, name: String) throws {
        XCTAssertTrue(app.staticTexts["123"].waitForExistence(timeout: 10), app.debugDescription)
        XCTAssertTrue(app.staticTexts["1"].exists)
        capture(name)
        try checkBadge("Podcast 1", enabled: enabled, blue: blue)
        try checkBadge("Podcast 123", enabled: enabled, blue: blue)
        try checkBadge("Podcast 0", enabled: false, blue: blue)
    }

    private func openAppearance(german: Bool) -> XCUIElement {
        sidebar(german ? "Einstellungen" : "Settings")
        app.staticTexts[german ? "Darstellung" : "Appearance"].firstMatch.tap()
        let title = german ? "ungespielte Folgen prominent anzeigen" : "Highlight Unplayed Episodes"
        let row = app.cells.containing(.staticText, identifier: title).firstMatch
        let table = app.tables.firstMatch
        for _ in 0..<3 {
            if row.exists && row.isHittable && row.frame.midY < app.frame.height * 0.55 { break }
            table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.82))
                .press(forDuration: 0.1, thenDragTo: table.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        capture("Appearance settings")
        XCTAssertTrue(row.isHittable, app.debugDescription)
        let widget = app.switches[german ? "Farbe der Bedienelemente verwenden" : "Use Interface Color"].firstMatch
        XCTAssertLessThan(widget.frame.midY, row.frame.minY)
        return row.switches.firstMatch
    }

    private func toggle(german: Bool) throws {
        let appearance = german ? "Darstellung" : "Appearance"
        let preview = german ? "Vorschau" : "Preview"
        let control = openAppearance(german: german)
        let seek = app.switches[german ? "Gespielten Teil hervorheben" : "Highlight Played Portion"].firstMatch
        XCTAssertGreaterThan(seek.frame.minY, control.frame.maxY)
        XCTAssertEqual(seek.value as? String, german ? "0" : "1")
        seek.tap()
        XCTAssertEqual(seek.value as? String, german ? "1" : "0")
        XCTAssertEqual(control.value as? String, german ? "0" : "1")
        XCTAssertEqual(app.staticTexts[preview].exists, !german)
        if !german {
            try checkBadge(preview, enabled: true)
            let follow = app.switches.matching(identifier: "Use Interface Color").element(boundBy: 1)
            XCTAssertEqual(follow.value as? String, "0")
            follow.tap()
            XCTAssertFalse(app.staticTexts["Badge Color"].exists)
            try checkBadge(preview, enabled: true, blue: true)
            capture("Back to interface color")
        }
        control.tap()
        XCTAssertEqual(control.value as? String, german ? "1" : "0")
        capture("Preview after " + appearance)
        XCTAssertEqual(app.staticTexts[preview].exists, german)
        if german {
            let follow = app.switches.matching(identifier: "Farbe der Bedienelemente verwenden").element(boundBy: 1)
            XCTAssertTrue(follow.isHittable, app.debugDescription)
            XCTAssertEqual(follow.value as? String, "1")
            XCTAssertGreaterThan(app.staticTexts[preview].frame.minY, follow.frame.maxY)
            XCTAssertLessThan(app.staticTexts[preview].frame.maxY, seek.frame.minY)
            try checkBadge(preview, enabled: true)
        }
        app.navigationBars[appearance].buttons.firstMatch.tap()
        sidebar("Podcasts")
    }

    private func chooseBadgeColor() throws {
        _ = openAppearance(german: false)
        let follow = app.switches.matching(identifier: "Use Interface Color").element(boundBy: 1)
        XCTAssertTrue(follow.isHittable, app.debugDescription)
        XCTAssertEqual(follow.value as? String, "1")
        try checkBadge("Preview", enabled: true, blue: true)
        follow.tap()
        let choice = app.staticTexts["Badge Color"].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), app.debugDescription)
        XCTAssertLessThan(choice.frame.maxY, app.staticTexts["Preview"].frame.minY)
        XCTAssertLessThan(app.staticTexts["Preview"].frame.maxY, app.switches["Highlight Played Portion"].firstMatch.frame.minY)
        choice.tap()
        let red = app.cells.matching(NSPredicate(format: "label BEGINSWITH[c] 'rot ' OR label BEGINSWITH[c] 'red '")).firstMatch
        XCTAssertTrue(red.waitForExistence(timeout: 10), app.debugDescription)
        red.tap()
        capture("Red preset")
        app.buttons.matching(NSPredicate(format: "label IN %@", ["Schließen", "Close", "Done", "Fertig"])).firstMatch.tap()
        try checkBadge("Preview", enabled: true)
        capture("Independent badge color")
        follow.tap()
        try checkBadge("Preview", enabled: true, blue: true)
        follow.tap()
        try checkBadge("Preview", enabled: true)
        app.navigationBars["Appearance"].buttons.firstMatch.tap()
        sidebar("Podcasts")
    }

    func testPodcastBadge() throws {
        continueAfterFailure = false
        app.launchEnvironment = ["DYLD_INSERT_LIBRARIES": "BADGE_LIBRARY", "BADGE_FIXTURE": "seed"]
        app.launchArguments = ["-onboard_will_show", "YES", "-AppleLanguages", "(de)", "-AppearanceMode", "2"]
        app.launch()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let deny = springboard.alerts.buttons.matching(NSPredicate(format: "label IN %@",
            ["Nicht erlauben", "Don’t Allow", "Don't Allow"])).firstMatch
        if deny.waitForExistence(timeout: 3) { deny.tap() }
        try podcasts(enabled: false, name: "Default")
        try toggle(german: true)
        try podcasts(enabled: true, name: "Enabled")
        app.terminate()
        app.launchEnvironment = [:]
        app.launchArguments = ["-onboard_will_show", "YES", "-AppleLanguages", "(en)", "-AppearanceMode", "1",
            "-InterfaceThemeDefaultActive", "NO", "-InterfaceThemeColorHexCode", "#0066FF", "-FontSizeLarger", "3"]
        app.launch()
        try podcasts(enabled: true, blue: true, name: "Relaunch with custom accent")
        try chooseBadgeColor()
        try podcasts(enabled: true, name: "Custom badge")
        app.terminate()
        app.launchEnvironment = ["DYLD_INSERT_LIBRARIES": "BADGE_LIBRARY", "BADGE_FIXTURE": "export"]
        app.launch()
        try podcasts(enabled: true, name: "Custom badge after relaunch")
        try toggle(german: false)
        try podcasts(enabled: false, blue: true, name: "Disabled again")
        app.terminate()
    }
}
