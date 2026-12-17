import UIKit
import XCTest

@MainActor final class ScreenshotTests: XCTestCase {
    private func launch(scenario: String = "empty", largeText: Bool = false) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SCREENSHOT_SCENARIO"] = scenario
        if largeText {
            app.launchArguments = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        }
        app.launch()
        return app
    }

    // iPad exposes the tabs as buttons outside a tab bar, with nested copies of each label.
    private func selectTab(_ name: String, in app: XCUIApplication) {
        app.buttons.matching(identifier: name).firstMatch.tap()
    }

    private func capture(_ name: String, showing element: XCUIElement) {
        let ready = element.waitForExistence(timeout: 10)
        let attachment = XCTAttachment(
            data: XCUIScreen.main.screenshot().pngRepresentation, uniformTypeIdentifier: "public.png")
        attachment.name = ready ? "screen-\(name)" : "screen-failed-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertTrue(ready, "Missing screen: \(name)")
    }

    private func selectInterval(_ button: XCUIElement) {
        button.tap()
        // On a busy simulator a synthesized tap can leave the previous segment selected.
        // A second tap is safe only for this explicit, idempotent choice.
        if !button.wait(for: \.isSelected, toEqual: true, timeout: 2) {
            button.tap()
            XCTAssertTrue(button.wait(for: \.isSelected, toEqual: true, timeout: 5))
        }
    }

    /// Checks the selected tab for the warm accent in either appearance. Glass changes its exact pixel values.
    func testSelectedTabTint() throws {
        let app = launch()
        XCTAssertTrue(app.staticTexts["Speaking is off"].waitForExistence(timeout: 10))
        let tab = app.buttons.matching(identifier: "Clock").firstMatch
        let image = try XCTUnwrap(tab.screenshot().image.cgImage)
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let count = try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(
                CGContext(
                    data: bytes.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8,
                    bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return stride(from: 0, to: bytes.count, by: 4).filter { i in
                Int(bytes[i]) > Int(bytes[i + 1]) + 30 && Int(bytes[i + 1]) > Int(bytes[i + 2]) + 30
            }.count
        }
        XCTAssertGreaterThan(count, image.width * image.height / 200, "The selected tab lost its orange tint")
    }

    /// Ensures the largest Dynamic Type size wraps intervals and presets into separate, nonoverlapping rows.
    func testLargeTextChoices() {
        let app = launch(largeText: true)
        XCTAssertTrue(app.buttons["About"].waitForExistence(timeout: 10))
        if !app.buttons["Off"].isHittable { app.swipeUp() }
        capture("clock-large-text", showing: app.buttons["30 min"])
        let first = app.buttons["1 min"].frame
        let last = app.buttons["30 min"].frame
        XCTAssertGreaterThanOrEqual(last.minY, first.maxY)
        selectInterval(app.buttons["30 min"])
        selectTab("Timer", in: app)
        XCTAssertTrue(app.buttons["Custom"].waitForExistence(timeout: 5))
        if !app.buttons["Custom"].isHittable { app.swipeUp() }
        capture("timer-large-text", showing: app.buttons["25 min"])
        let presets = ["1 min", "5 min", "10 min", "25 min", "Custom"].map {
            app.buttons.matching(identifier: $0).firstMatch.frame
        }
        for frame in presets {
            XCTAssertGreaterThan(frame.width, 0)
            XCTAssertGreaterThanOrEqual(frame.minX, app.frame.minX)
            XCTAssertLessThanOrEqual(frame.maxX, app.frame.maxX)
        }
        for (left, right) in zip(presets, presets.dropFirst()) {
            XCTAssertFalse(left.intersects(right), "Timer presets overlap at the largest text size")
        }
    }

    /// Exercises the real speech writer, which previously waited for an empty buffer until the preview timed out.
    func testAlarmVoicePreview() {
        let app = launch()
        selectTab("Alarm", in: app)
        app.buttons["Add alarm"].tap()
        XCTAssertTrue(app.navigationBars["New alarm"].waitForExistence(timeout: 5))
        app.swipeUp()
        let preview = app.buttons["Preview chime & voice"]
        preview.tap()
        XCTAssertTrue(preview.waitForExistence(timeout: 15), "The alarm preview is still preparing")
        XCTAssertFalse(app.alerts.firstMatch.exists)
        app.buttons["Stop preview"].tap()
    }

    /// Checks the Clock picker and follows the About sheet to the in-app privacy policy.
    func testClockScreens() {
        let app = launch()
        capture("clock", showing: app.staticTexts["Speaking is off"])
        XCTAssertFalse(app.buttons["1 hour"].exists)
        selectInterval(app.buttons["1 min"])
        capture("clock-minute", showing: app.staticTexts["in 1 min"])
        XCTAssertTrue(app.staticTexts["Background speech is on. Choose Off or stop from the Live Activity."].exists)
        selectInterval(app.buttons["Off"])
        XCTAssertTrue(app.staticTexts["Speaking is off"].waitForExistence(timeout: 5))
        app.buttons["About"].tap()
        capture("about", showing: app.navigationBars["About"])
        app.buttons["Privacy Policy"].tap()
        capture("privacy", showing: app.navigationBars["Privacy Policy"])
    }

    /// Ensures Clock explains the foreground limitation when a Live Activity can't start.
    func testClockWithoutLiveActivity() {
        let app = launch(scenario: "foreground")
        XCTAssertTrue(app.staticTexts["Speaking is off"].waitForExistence(timeout: 10))
        selectInterval(app.buttons["1 min"])
        capture("clock-foreground", showing: app.staticTexts["in 1 min"])
        XCTAssertTrue(app.staticTexts["Live Activity unavailable. Keep the app open for announcements."].exists)
    }

    /// Covers the empty list, both ends of the alarm editor, and the editor's delete confirmation for a saved alarm.
    func testAlarmScreens() {
        let app = launch()
        selectTab("Alarm", in: app)
        capture("alarms-empty", showing: app.buttons["Create an alarm"])
        app.buttons["Add alarm"].tap()
        capture("alarm-new", showing: app.navigationBars["New alarm"])
        app.buttons["Save"].tap()
        let edit = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit '")).firstMatch
        capture("alarms", showing: edit)
        edit.tap()
        capture("alarm-edit", showing: app.navigationBars["Edit alarm"])
        app.swipeUp()
        capture("alarm-sound", showing: app.buttons["Stop preview"])
        app.buttons["Delete alarm"].tap()
        let title = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Delete '")).firstMatch
        capture("alarm-delete", showing: title)
    }

    /// Checks the full-screen ringing controls and the separate confirmation for a pending snooze.
    func testSnoozeScreens() {
        let app = launch(scenario: "ringing")
        let snooze = app.buttons["Snooze 9 min"]
        capture("ringing", showing: snooze)
        snooze.tap()
        selectTab("Alarm", in: app)
        capture("snoozed", showing: app.buttons["Cancel"])
        app.buttons["Cancel"].tap()
        // A popover can omit the cancel-role button because tapping outside dismisses it.
        capture("snooze-cancel", showing: app.buttons["Cancel snooze"])
    }

    /// Checks the custom picker and the controls available in each active countdown state.
    func testTimerScreens() {
        let app = launch()
        selectTab("Timer", in: app)
        capture("timer", showing: app.buttons["Custom"])
        app.buttons["Custom"].tap()
        capture("timer-custom", showing: app.navigationBars["Set timer"])
        app.buttons["Set timer"].tap()
        app.buttons["Start"].tap()
        capture("timer-running", showing: app.staticTexts["Running"])
        app.buttons["Pause"].tap()
        capture("timer-paused", showing: app.staticTexts["Paused"])
        XCTAssertTrue(app.buttons["Resume"].exists)
    }
}
