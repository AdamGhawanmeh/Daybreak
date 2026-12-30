import XCTest

/// Uses the real store and AlarmKit in the simulator. Audio output and Lock Screen behavior still need a phone.
final class LockTests: XCTestCase {
    let app = XCUIApplication()
    let springboard = XCUIApplication(bundleIdentifier:"com.apple.springboard")
    override func setUp() { continueAfterFailure = false }

    private func capture(_ name: String) {
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name = name; shot.lifetime = .keepAlways
        add(shot)
    }
    /// AlarmKit first, then notifications.
    private func allowPrompts(_ seconds: TimeInterval) {
        var allowed = 0
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            let allow = springboard.alerts.buttons["Allow"]
            if allow.waitForExistence(timeout:1) { capture("permission"); allow.tap(); allowed += 1; if allowed == 2 { return } }
        }
    }
    private func registeredSignals() -> Int {
        app.tabBars.buttons["Settings"].tap()
        let row = app.descendants(matching:.any)["registered"]
        for _ in 0..<4 where !row.exists { app.swipeUp() }
        XCTAssertTrue(row.waitForExistence(timeout:5))
        return Int((row.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? row.label.filter(\.isNumber)) ?? -1
    }
    /// The AlarmKit alert outside the app. The reminder banner says "not finished" and does not count.
    private func waitForSystemAlert(_ timeout: TimeInterval) -> Bool {
        let match = NSPredicate(format:"label CONTAINS 'Seeded alarm' AND NOT label CONTAINS 'not finished'")
        let found = springboard.descendants(matching:.any).matching(match).firstMatch.waitForExistence(timeout:timeout)
        if !found { let tree = XCTAttachment(string:springboard.debugDescription); tree.name = "springboard"; tree.lifetime = .keepAlways; add(tree) }
        return found
    }
    private func solve() {
        let question = app.staticTexts["question"]
        XCTAssertTrue(question.waitForExistence(timeout:5))
        let sum = question.label.split(separator:"+").compactMap { Int($0.trimmingCharacters(in:.whitespaces)) }.reduce(0,+)
        for digit in String(sum) { app.buttons[String(digit)].tap() }
        app.buttons["Check"].tap()
    }

    func testMissionSurvivesLeavingAndForceClose() {
        app.launchEnvironment["DAYBREAK_SEED"] = "45"
        app.launchEnvironment["DAYBREAK_RETRY"] = "300" // An alert soon after leaving can only be the one pulled in close.
        app.launch()
        allowPrompts(12)
        XCTAssertEqual(registeredSignals(),4,"the alarm and three backups are registered with AlarmKit")
        let begin = app.buttons["Start mission"]
        XCTAssertTrue(begin.waitForExistence(timeout:60),"the alarm takes over at its due time")
        capture("ringing")
        begin.tap()
        solve()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5))

        XCUIDevice.shared.press(.home)
        XCTAssertTrue(waitForSystemAlert(25),"leaving brings a system alert within seconds")
        capture("after-leaving")
        app.activate()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:5),"progress and lock survive the background")
        XCTAssertFalse(app.tabBars.buttons["Alarm"].exists && app.tabBars.buttons["Alarm"].isHittable)
        capture("resumed")

        app.terminate()
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["2 / 2"].waitForExistence(timeout:8),"a force close returns to the same round")
        capture("relaunched")
        solve()

        XCTAssertTrue(app.staticTexts["How do you feel?"].waitForExistence(timeout:8))
        capture("finished")
        XCTAssertEqual(registeredSignals(),0,"finishing cancels every backup")
        capture("backups-cancelled")
        app.terminate()
        app.launch()
        XCTAssertFalse(app.staticTexts["question"].waitForExistence(timeout:4),"a finished alarm does not return")
    }

    func testBackupRingsAfterForceClose() {
        app.launchEnvironment["DAYBREAK_SEED"] = "35"
        app.launchEnvironment["DAYBREAK_RETRY"] = "30"
        app.launch()
        allowPrompts(12)
        XCTAssertTrue(app.buttons["Start mission"].waitForExistence(timeout:60))
        app.buttons["Start mission"].tap()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout:5))
        Thread.sleep(forTimeInterval:32) // Past the first retry time, so the original schedule has been moved.
        capture("held-back")
        XCTAssertFalse(springboard.alerts.firstMatch.exists,"no permission prompt covers a mission")
        app.terminate()
        XCTAssertTrue(waitForSystemAlert(50),"a registered backup rings without the app")
        capture("after-force-close")
        app.launchEnvironment = [:]
        app.launch()
        XCTAssertTrue(app.staticTexts["question"].waitForExistence(timeout:8))
    }

    func testNightDetail() {
        app.launchEnvironment["DAYBREAK_DEMO"] = "report"
        app.launch()
        let night = app.buttons.matching(NSPredicate(format:"label CONTAINS 'quiet'")).firstMatch
        XCTAssertTrue(night.waitForExistence(timeout:8))
        app.buttons["Month"].tap()
        capture("month")
        night.tap()
        XCTAssertTrue(app.buttons["Delete session"].waitForExistence(timeout:5))
        capture("night")
    }
}
