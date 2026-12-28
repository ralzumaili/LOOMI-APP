import XCTest

/// Walks through the brushing steps, ACT-01 to ACT-11. Pictures are attached for comparison with the design.
@MainActor final class ActivityUITests: XCTestCase {
    private let app = XCUIApplication()
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private let largest = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    override func setUp() async throws { continueAfterFailure = false }

    private func openStep(_ step: Int, _ language: String, _ more: [String] = []) {
        app.launchArguments = ["-loomiTest", "-loomiName", language == "ar" ? "نور" : "Noor", "-loomiStep", "\(step)",
                               "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US"] + more
        app.launch()
        tap("home.activities")
        XCTAssertTrue(app.buttons["step.done"].waitForExistence(timeout: 8))
    }
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.6)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(isPad ? "iPad" : "iPhone") \(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
    private func tap(_ id: String) {
        let button = app.buttons[id]
        XCTAssertTrue(button.waitForExistence(timeout: 8), id)
        button.tap()
    }
    private func done() {
        let button = app.buttons["step.done"]
        XCTAssertTrue(button.wait(for: \.isEnabled, toEqual: true, timeout: 4))
        button.tap()
    }
    private func assertStep(_ number: Int) {
        let count = app.staticTexts["step.count"]
        XCTAssertTrue(count.wait(for: \.label, toEqual: "Step \(number) of 10", timeout: 4), "\(count.label), expected \(number)")
    }

    func testAllTenStepsInArabic() {
        openStep(1, "ar")
        for number in 1...10 {
            XCTAssertFalse(app.staticTexts["step.sentence"].label.contains("adl01"))
            XCTAssertFalse(app.images["step.picture"].label.isEmpty)
            shot("ar ACT-\(String(format: "%02d", number))")
            done()
        }
        XCTAssertTrue(app.staticTexts["completion.message"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.2)
        shot("ar ACT-11")
        tap("completion.home")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["home.activities"].value as? String ?? "", "", "nothing to continue")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertTrue(app.buttons["home.activities"].isHittable, "nothing starts by itself")
    }
    /// The picture area without the round buttons, as pixels.
    private func picture() -> Data {
        let screen = XCUIScreen.main.screenshot().image, area = app.images["step.picture"].frame
        let part = CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height * 0.7)
        let scale = screen.scale
        return UIImage(cgImage: screen.cgImage!.cropping(to: part.applying(CGAffineTransform(scaleX: scale, y: scale)))!).pngData()!
    }
    /// True if the picture changes within the length of one round.
    private func moves() -> Bool {
        let first = picture()
        for _ in 0..<12 { Thread.sleep(forTimeInterval: 0.45); if picture() != first { return true } }
        return false
    }
    func testClipMovesPausesAndGivesWayInCalmMode() {
        openStep(2, "ar")
        XCTAssertTrue(moves(), "the clip plays")
        XCTAssertEqual(app.images["step.picture"].label, "لومي يفتح المعجون", "VoiceOver describes the clip")
        tap("step.pause")
        Thread.sleep(forTimeInterval: 0.6)
        shot("ar ACT-02 clip paused")
        XCTAssertFalse(moves(), "Pause holds the clip")
        tap("step.replay")
        XCTAssertFalse(moves(), "Replay speaks, the paused clip stays still")
        tap("step.pause")
        XCTAssertTrue(moves(), "Resume goes on")
        tap("step.loomi"); tap("Back" == app.buttons.firstMatch.label ? "Back" : "رجوع")
        XCTAssertTrue(app.buttons["step.done"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 0.8)
        XCTAssertFalse(moves(), "back from the board, the step waits")
        openStep(2, "ar", ["-loomiCalm", "YES"])
        Thread.sleep(forTimeInterval: 0.8)
        shot("ar ACT-02 calm picture")
        XCTAssertFalse(moves(), "Calm Mode shows the still picture")
        XCTAssertEqual(app.images["step.picture"].label, "يدين تفتح غطا المعجون", "and the picture in its place")
    }
    /// From Home to the end with the real player, the real audio session and the real lengths, at volume zero. Both voices and both forms.
    func testGoldenJourneyWithTheRealPlayer() {
        for (form, voice) in [("masculine", "voice1"), ("feminine", "voice2")] {
            app.launchArguments = ["-loomiTest", "-loomiMuted", "YES", "-loomiName", "نور", "-loomiForm", form, "-loomiVoice", voice,
                                   "-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA"]
            app.launch()
            XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 8))
            Thread.sleep(forTimeInterval: 5)      // the greeting
            tap("home.activities")
            for number in 1...10 {
                XCTAssertTrue(app.buttons["step.done"].waitForExistence(timeout: 8))
                if number == 4 {
                    let time = app.buttons["step.timer"]
                    XCTAssertTrue(time.waitForExistence(timeout: 3))
                    let start = time.value as? String
                    let runs = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", start ?? ""), object: time)
                    XCTAssertEqual(XCTWaiter().wait(for: [runs], timeout: 10), .completed, "the time runs after the voice has ended")
                }
                if number == 7 { tap("step.pause"); tap("step.replay"); Thread.sleep(forTimeInterval: 2.5); tap("step.pause") }
                Thread.sleep(forTimeInterval: 4.6)      // praise and instruction
                shot("journey \(voice) \(number)")
                done()
            }
            XCTAssertTrue(app.staticTexts["completion.message"].waitForExistence(timeout: 5))
            Thread.sleep(forTimeInterval: 4)
            tap("completion.home")
            XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
        }
    }
    func testPauseTimerBoardAndHome() {
        openStep(4, "en", ["-loomiSeconds", "84"])
        XCTAssertLessThan(app.buttons["step.pause"].frame.midX, app.buttons["step.replay"].frame.midX)
        shot("en ACT-04")
        tap("step.pause")
        shot("en ACT-04 paused")
        let time = app.buttons["step.timer"].value as? String
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(app.buttons["step.timer"].value as? String, time, "a paused timer stands still")
        tap("step.timer")
        XCTAssertEqual(app.buttons["step.timer"].label, "Show timer")
        tap("step.pause")
        shot("en ACT-04 hidden")
        tap("step.timer")
        XCTAssertNotEqual(app.buttons["step.timer"].value as? String, time, "it goes on, also while hidden")
        tap("step.loomi")
        tap("Back")
        assertStep(4)
        XCTAssertEqual(app.buttons["step.pause"].label, "Resume", "back from the board, the step waits")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0.45)).press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.45)))
        assertStep(4)
        tap("step.home")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["home.activities"].value as? String, "Continues at step 4")
        tap("home.activities")
        assertStep(4)
        XCTAssertEqual(app.buttons["step.pause"].label, "Pause")
        tap("step.back")
        assertStep(3)
    }
    func testTimerEndsAndTheStepStays() {
        openStep(6, "en", ["-loomiSeconds", "2"])
        let finished = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'Brushing time is finished'"), object: app.buttons["step.timer"])
        XCTAssertEqual(XCTWaiter().wait(for: [finished], timeout: 12), .completed)
        assertStep(6)
        shot("en ACT-06 finished")
    }
    func testQuickTapsAreOneStep() {
        openStep(1, "en")
        app.buttons["step.done"].doubleTap()
        assertStep(2)
        Thread.sleep(forTimeInterval: 1)
        assertStep(2)
    }
    func testBackgroundPauses() {
        openStep(5, "en")
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1)
        app.activate()
        XCTAssertTrue(app.buttons["step.pause"].wait(for: \.label, toEqual: "Resume", timeout: 6))
        assertStep(5)
    }
    /// Real store on disk: the step and the marks are still there after the app was closed.
    func testClosingTheAppKeepsTheStep() {
        let arguments = ["-loomiStore", UUID().uuidString, "-loomiName", "Noor", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchArguments = arguments
        app.launch()
        tap("home.activities")
        assertStep(1)
        done(); assertStep(2)
        done(); assertStep(3)
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 8))
        XCTAssertEqual(app.buttons["home.activities"].value as? String, "Continues at step 3")
        tap("home.activities")
        assertStep(3)
    }
    func testLightCalmAndFeminine() {
        openStep(10, "ar", ["-loomiAppearance", "light", "-loomiCalm", "YES", "-loomiForm", "feminine"])
        XCTAssertTrue(app.staticTexts["step.sentence"].label.hasPrefix("رجّعي"))
        tap("step.pause")
        shot("ar ACT-10 light paused")
        done()
        XCTAssertTrue(app.staticTexts["completion.message"].waitForExistence(timeout: 5))
        shot("ar ACT-11 light calm")
    }
    func testLargestText() {
        for (step, language) in [(6, "ar"), (10, "en")] {
            openStep(step, language, largest)
            XCTAssertTrue(app.buttons["step.done"].isHittable && app.buttons["step.loomi"].isHittable && app.buttons["step.home"].isHittable)
            shot("\(language) ACT-\(step) largest text")
        }
        done()
        XCTAssertTrue(app.buttons["completion.home"].waitForExistence(timeout: 5))
        shot("en ACT-11 largest text")
    }
    func testWideIPad() throws {
        try XCTSkipUnless(isPad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for language in ["ar", "en"] {
            openStep(4, language, ["-loomiSeconds", "84"])
            let done = app.buttons["step.done"].frame, loomi = app.buttons["step.loomi"].frame, picture = app.images["step.picture"].frame
            if language == "ar" {
                XCTAssertTrue(picture.midX < loomi.midX && loomi.midX < done.midX)
            } else {
                XCTAssertTrue(done.midX < loomi.midX && loomi.midX < picture.midX)
            }
            XCTAssertLessThan(app.buttons["step.pause"].frame.midX, app.buttons["step.replay"].frame.midX)
            shot("\(language) ACT-04 wide")
        }
        openStep(10, "ar")
        shot("ar ACT-10 wide")
        done()
        XCTAssertTrue(app.buttons["completion.home"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.2)
        shot("ar ACT-11 wide")
    }
    func testAccessibilityAudit() throws {
        openStep(5, "en")
        XCTAssertLessThanOrEqual(app.images["step.picture"].frame.maxY, app.staticTexts["step.sentence"].frame.minY + 1)
        openStep(10, "en")
        let types: XCUIAccessibilityAuditType = [.contrast, .hitRegion, .sufficientElementDescription, .trait]
        try app.performAccessibilityAudit(for: types)
        done()
        XCTAssertTrue(app.buttons["completion.home"].waitForExistence(timeout: 5))
        Thread.sleep(forTimeInterval: 1.2)
        try app.performAccessibilityAudit(for: types)
    }
}
