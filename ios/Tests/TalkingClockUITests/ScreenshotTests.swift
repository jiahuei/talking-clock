import XCTest

@MainActor final class ScreenshotTests: XCTestCase {
    private func launch(scenario: String = "empty") -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchEnvironment["SCREENSHOT_SCENARIO"] = scenario
        app.launch()
        return app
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

    /// Checks the Clock picker and follows the About sheet to the in-app privacy policy.
    func testClockScreens() {
        let app = launch()
        capture("clock", showing: app.staticTexts["Speaking is off"])
        let intervals = app.segmentedControls.firstMatch.buttons
        XCTAssertFalse(intervals["1 hour"].exists)
        selectInterval(intervals["1 min"])
        capture("clock-minute", showing: app.staticTexts["in 1 min"])
        XCTAssertTrue(app.staticTexts["Background speech is on. Choose Off or stop from the Live Activity."].exists)
        selectInterval(intervals["Off"])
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
        selectInterval(app.segmentedControls.firstMatch.buttons["1 min"])
        capture("clock-foreground", showing: app.staticTexts["in 1 min"])
        XCTAssertTrue(app.staticTexts["Live Activity unavailable. Keep the app open for announcements."].exists)
    }

    /// Covers the empty list, both ends of the alarm editor, and the saved alarm's delete confirmation.
    func testAlarmScreens() {
        let app = launch()
        app.tabBars.buttons["Alarm"].tap()
        capture("alarms-empty", showing: app.buttons["Create an alarm"])
        app.buttons["Add alarm"].tap()
        capture("alarm-new", showing: app.navigationBars["New alarm"])
        app.buttons["Save"].tap()
        capture("alarms", showing: app.buttons["Delete alarm"])
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Edit '")).firstMatch.tap()
        capture("alarm-edit", showing: app.navigationBars["Edit alarm"])
        app.swipeUp()
        capture("alarm-sound", showing: app.buttons["Stop preview"])
        app.buttons["Cancel"].tap()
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
        app.tabBars.buttons["Alarm"].tap()
        capture("snoozed", showing: app.buttons["Cancel"])
        app.buttons["Cancel"].tap()
        // A popover can omit the cancel-role button because tapping outside dismisses it.
        capture("snooze-cancel", showing: app.buttons["Cancel snooze"])
    }

    /// Checks the custom picker and the controls available in each active countdown state.
    func testTimerScreens() {
        let app = launch()
        app.tabBars.buttons["Timer"].tap()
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
