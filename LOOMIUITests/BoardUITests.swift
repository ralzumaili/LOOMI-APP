import XCTest

/// The picture boards, AAC-01 to AAC-04. Pictures are attached for comparison with the design.
@MainActor final class BoardUITests: XCTestCase {
    private let app = XCUIApplication()
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private let feelings = ["happy", "sad", "upset", "scared", "tired", "sleepy"].map { "board.feel_" + $0 }
    private let needs = ["toothache", "dont_understand", "no_toothbrush", "no_toothpaste", "toothpaste_empty", "show_me"].map { "board.need_" + $0 }

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ language: String, _ more: [String] = [], store: String? = nil) {
        app.launchArguments = (store.map { ["-loomiStore", $0] } ?? ["-loomiTest"])
            + ["-loomiName", language == "ar" ? "نور" : "Noor", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US"] + more
        app.launch()
    }
    private func openHomeBoard(_ language: String, _ more: [String] = [], store: String? = nil) {
        launch(language, more, store: store)
        tap("home.loomi")
        XCTAssertTrue(app.buttons["board.feel_happy"].waitForExistence(timeout: 8))
    }
    private func openStepBoard(_ language: String, step: Int = 4, _ more: [String] = []) {
        launch(language, ["-loomiStep", "\(step)", "-loomiSeconds", "84"] + more)
        tap("home.activities")
        tap("step.loomi")
        XCTAssertTrue(app.buttons["board.need_toothache"].waitForExistence(timeout: 8))
    }
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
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

    func testHomeFeelings() {
        openHomeBoard("ar")
        XCTAssertFalse(app.buttons["board.group.needs"].exists || app.buttons["board.stop"].exists || app.buttons["board.need_toothache"].exists)
        for id in feelings { XCTAssertTrue(app.buttons[id].isHittable && !app.buttons[id].isSelected, id) }
        shot("ar AAC-02 home")
        tap("board.feel_happy")
        XCTAssertTrue(app.buttons["board.feel_happy"].isSelected)
        shot("ar AAC-02 home happy")
        tap("board.feel_sad")
        XCTAssertEqual(feelings.filter { app.buttons[$0].isSelected }, ["board.feel_sad"])
        tap("board.get_someone")
        XCTAssertTrue(app.staticTexts["response.phrase"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["response.continue"].exists || app.buttons["response.get_someone"].exists)
        shot("ar AAC-04 home")
        tap("board.back")
        XCTAssertTrue(app.buttons["board.feel_sad"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["board.feel_sad"].isSelected)
        tap("board.get_someone")
        tap("response.home")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
    }
    func testTheFeelingIsStillThereAfterClosingTheApp() {
        let store = UUID().uuidString
        openHomeBoard("en", store: store)
        tap("board.feel_tired")
        shot("en AAC-02 home tired")
        app.terminate()
        openHomeBoard("en", store: store)
        XCTAssertEqual(feelings.filter { app.buttons[$0].isSelected }, ["board.feel_tired"])
        tap("board.home")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
    }
    func testBoardFromAStep() {
        openStepBoard("ar")
        XCTAssertTrue(app.buttons["board.group.needs"].isSelected && !app.buttons["board.group.feelings"].isSelected)
        for id in needs + ["board.get_someone", "board.stop"] { XCTAssertTrue(app.buttons[id].isHittable, id) }
        shot("ar AAC-01")
        tap("board.need_toothache")
        XCTAssertTrue(app.staticTexts["response.phrase"].waitForExistence(timeout: 5))
        shot("ar AAC-03 toothache")
        tap("response.again")
        tap("response.get_someone")
        XCTAssertTrue(app.buttons["response.get_someone"].waitForNonExistence(timeout: 5))
        shot("ar AAC-04 step")
        tap("board.back")
        XCTAssertTrue(app.buttons["response.get_someone"].waitForExistence(timeout: 5))
        tap("board.back")
        tap("board.group.feelings")
        shot("ar AAC-02 step")
        tap("board.feel_happy")
        shot("ar AAC-03 happy")
        tap("response.continue")
        XCTAssertTrue(app.buttons["step.done"].waitForExistence(timeout: 5))
    }
    func testContinueRunsAndBackWaits() {
        openStepBoard("en", step: 6)
        XCTAssertEqual(app.staticTexts["board.waiting"].label, "Step 6 is waiting")
        shot("en AAC-01")
        tap("board.group.feelings")
        tap("board.feel_scared")
        shot("en AAC-03 scared")
        tap("response.continue")
        XCTAssertTrue(app.buttons["step.pause"].wait(for: \.label, toEqual: "Pause", timeout: 5))
        XCTAssertEqual(app.staticTexts["step.count"].label, "Step 6 of 10")
        let time = app.buttons["step.timer"].value as? String
        Thread.sleep(forTimeInterval: 3)
        XCTAssertNotEqual(app.buttons["step.timer"].value as? String, time, "it goes on")
        tap("step.loomi")
        XCTAssertTrue(app.buttons["board.need_toothache"].waitForExistence(timeout: 5), "needs again")
        tap("board.back")
        XCTAssertTrue(app.buttons["step.pause"].wait(for: \.label, toEqual: "Resume", timeout: 5))
        tap("step.loomi")
        tap("board.home")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["home.activities"].value as? String, "Continues at step 6")
    }
    /// Locked, in its place, on both boards. The pictures beside it still work.
    func testTalkIsLocked() {
        for language in ["ar", "en"] {
            let label = language == "ar" ? "التحدث مع لومي، غير متاح حاليًا" : "Talk to LOOMI, not available right now"
            for opensFromHome in [true, false] {
                if opensFromHome { openHomeBoard(language) } else { openStepBoard(language) }
                let talk = app.buttons["board.talk"]
                XCTAssertTrue(talk.exists && !talk.isEnabled)
                XCTAssertEqual(talk.label, label)
                XCTAssertTrue(app.frame.contains(talk.frame), "in view")
                talk.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                Thread.sleep(forTimeInterval: 0.5)
                XCTAssertTrue(talk.exists && app.alerts.count == 0, "nothing opens")
                XCTAssertEqual(XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.count, 0, "no question about the microphone")
                tap(opensFromHome ? "board.feel_happy" : "board.need_toothache")
                if opensFromHome { XCTAssertTrue(app.buttons["board.feel_happy"].isSelected) } else { XCTAssertTrue(app.staticTexts["response.phrase"].waitForExistence(timeout: 5)) }
            }
        }
    }
    func testStop() {
        openStepBoard("en")
        tap("board.stop")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.buttons["home.activities"].value as? String ?? "", "", "nothing to continue")
    }
    func testQuickTapsOpenOnePicture() {
        openStepBoard("en")
        app.buttons["board.need_show_me"].doubleTap()
        XCTAssertTrue(app.staticTexts["response.phrase"].waitForExistence(timeout: 5))
        tap("board.back")
        XCTAssertTrue(app.buttons["board.need_show_me"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["response.phrase"].exists)
    }
    func testLightAndFeminine() {
        openHomeBoard("ar", ["-loomiAppearance", "light", "-loomiForm", "feminine"])
        XCTAssertEqual(app.staticTexts["board.question"].label, "كيف تحسين اليوم؟")
        XCTAssertEqual(app.buttons["board.feel_sad"].label, "حزينة")
        tap("board.feel_sad")
        shot("ar AAC-02 home light sad")
        openStepBoard("ar", ["-loomiAppearance", "light"])
        shot("ar AAC-01 light")
        tap("board.need_show_me")
        shot("ar AAC-03 light")
    }
    func testLargestText() {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        openHomeBoard("en", large)
        shot("en AAC-02 home largest text")
        tap("board.feel_happy")
        XCTAssertTrue(app.buttons["board.feel_happy"].isSelected)
        openStepBoard("ar", large)
        XCTAssertTrue(app.buttons["board.get_someone"].isHittable && app.buttons["board.stop"].isHittable && app.buttons["board.back"].isHittable)
        shot("ar AAC-01 largest text")
        tap("board.need_toothache")
        XCTAssertTrue(app.buttons["response.continue"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["response.continue"].isHittable && app.buttons["response.get_someone"].isHittable)
        XCTAssertLessThanOrEqual(app.buttons["response.continue"].frame.maxY, app.frame.maxY)
        shot("ar AAC-03 largest text")
        openHomeBoard("ar", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryXXXL"])
        shot("ar AAC-02 home larger text")
    }
    func testWideIPad() throws {
        try XCTSkipUnless(isPad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for language in ["ar", "en"] {
            openHomeBoard(language)
            tap("board.feel_happy")
            shot("\(language) AAC-02 home wide")
            openStepBoard(language)
            let isLeading = app.buttons["board.stop"].frame.midX < app.buttons["board.need_toothache"].frame.midX
            XCTAssertEqual(isLeading, language == "en")
            shot("\(language) AAC-01 wide")
            tap("board.need_toothache")
            XCTAssertTrue(app.buttons["response.continue"].waitForExistence(timeout: 5))
            XCTAssertEqual(app.buttons["response.continue"].frame.midX < app.staticTexts["response.phrase"].frame.midX, language == "en")
            shot("\(language) AAC-03 wide")
            tap("response.get_someone")
            shot("\(language) AAC-04 wide")
        }
    }
    func testAccessibilityAudit() throws {
        /// The contrast check looks at a whole tile, also at the white eyes on LOOMI's green face. The words are measured in ContrastTests.
        let pictures = ["Happy", "Sad", "Upset", "Scared", "Tired", "Sleepy", "My tooth hurts", "I don't get it", "Can't find brush",
                        "Can't find paste", "Paste is empty", "Show me how", "Get someone", "Stop"]
        func audit() throws {
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .trait]) { issue in
                issue.auditType == .contrast && pictures.contains(issue.element?.label ?? "")
            }
        }
        openHomeBoard("en")
        tap("board.feel_happy")
        try audit()
        openStepBoard("en")
        try audit()
        tap("board.need_toothache")
        Thread.sleep(forTimeInterval: 1)
        try audit()
    }
}
