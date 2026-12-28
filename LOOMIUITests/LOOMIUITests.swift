import XCTest

/// Walks through setup and Home. Every run starts with an empty store in memory. Pictures are attached for comparison with the design.
@MainActor final class LOOMIUITests: XCTestCase {
    private let app = XCUIApplication()
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    override func setUp() async throws { continueAfterFailure = false }

    private func launch(_ language: String, _ more: [String] = []) {
        app.launchArguments = ["-loomiTest", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US"] + more
        app.launch()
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
        if id == "setup.next" { waitUntilStill(button) }
        button.tap()
    }
    /// typeText hides the keyboard and brings it back a moment later. The button moves with it, and a tap would miss.
    private func waitUntilStill(_ button: XCUIElement) {
        var last = CGRect.null, still = 0
        for _ in 0..<20 where still < 3 {
            let now = button.frame
            still = now == last ? still + 1 : 0
            last = now
            Thread.sleep(forTimeInterval: 0.3)
        }
    }
    /// The keypad of the app, the same on iPhone and iPad. The system keyboard must never be needed.
    private func enter(_ pin: String) {
        for digit in pin { tap("pin.key.\(digit)") }
        XCTAssertFalse(app.keyboards.firstMatch.exists, "no system keyboard")
    }
    /// Welcome, four pages, and then the start of setup.
    private func walkThroughIntroduction() {
        tap("introduction.start")
        for _ in 0..<4 { tap("introduction.next") }
    }
    private func back() { app.buttons.matching(NSPredicate(format: "label IN {'Back', 'رجوع'}")).firstMatch.tap() }

    private func setup(_ language: String, name: String) {
        launch(language)
        XCTAssertTrue(app.buttons["introduction.start"].waitForExistence(timeout: 10))
        shot("\(language) ONB-01")
        walkThroughIntroduction()
        XCTAssertTrue(app.buttons["setup.start"].waitForExistence(timeout: 5))
        shot("\(language) setup start")
        tap("setup.start")
        let field = app.textFields["setup.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["setup.next"].isEnabled)
        field.tap()
        field.typeText(name)
        shot("\(language) ONB-02")
        tap("setup.next")
        XCTAssertTrue(app.buttons["address.masculine"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["setup.next"].isEnabled)
        tap("address.masculine")
        shot("\(language) ONB-03")
        tap("setup.next")
        XCTAssertTrue(app.buttons["voice.one"].waitForExistence(timeout: 8))
        XCTAssertFalse(app.buttons["setup.next"].isEnabled)
        tap("voice.one")
        shot("\(language) ONB-04")
        tap("setup.next")
        Thread.sleep(forTimeInterval: 1)
        enter("25")
        shot("\(language) ONB-05")
        // The purpose of the PIN stands below the whole keypad.
        let helper = app.staticTexts["pin.helper"]
        XCTAssertGreaterThanOrEqual(helper.frame.minY, max(app.buttons["pin.key.0"].frame.maxY, app.buttons["pin.delete"].frame.maxY))
        XCTAssertEqual(helper.frame.midX, app.buttons["pin.key.0"].frame.midX, accuracy: 1)
        let names = app.buttons.allElementsBoundByIndex.map(\.label)
        print("PIN page buttons:", names)
        XCTAssertFalse(names.contains { $0.isEmpty || $0.contains(".") || $0 == "⌦" }, "every key has a spoken name")
        XCTAssertEqual(names.last, language == "ar" ? "حذف آخر رقم" : "Delete last digit")
        XCTAssertGreaterThanOrEqual(app.buttons["pin.key.0"].frame.width, 60)
        XCTAssertLessThan(app.buttons["pin.key.1"].frame.midX, app.buttons["pin.key.3"].frame.midX, "1 2 3 from left to right in both languages")
        // Delete takes one digit away, and an empty PIN stays empty.
        let dots = app.descendants(matching: .any)["pin.dots"].firstMatch
        let two = dots.value as? String
        for _ in 0..<3 { tap("pin.delete") }
        XCTAssertNotEqual(dots.value as? String, two)
        enter("25")
        XCTAssertEqual(dots.value as? String, two)
        enter("80")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(helper.exists, "not on the screen that repeats the PIN")
        enter("1111")
        shot("\(language) ONB-06 mismatch")
        XCTAssertFalse(app.buttons["home.activities"].exists)
        enter("2580")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["home.greeting"].label.contains(name))
        shot("\(language) HOM-01 after setup")
    }

    func testSetupEnglish() { setup("en", name: "Noor") }
    func testSetupArabic() { setup("ar", name: "نور") }

    func testGearStaysOnTheRightInBothLanguages() {
        for (language, name) in [("ar", "نور"), ("en", "Noor")] {
            launch(language, ["-loomiName", name])
            let gear = app.buttons["home.settings"]
            XCTAssertTrue(gear.waitForExistence(timeout: 10))
            XCTAssertGreaterThan(gear.frame.midX, app.frame.width * 0.75)
            XCTAssertGreaterThanOrEqual(gear.frame.width, 48)
            shot("\(language) HOM-01")
        }
    }
    /// Real store on disk and real Keychain. Closing the app during setup saves nothing. After setup, everything is still there.
    func testClosingTheApp() {
        let arguments = ["-loomiStore", UUID().uuidString, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        func open() { app.launchArguments = arguments; app.launch() }
        func untilConfirm(isFirst: Bool) {
            if isFirst { walkThroughIntroduction() }
            XCTAssertTrue(app.buttons["setup.start"].waitForExistence(timeout: 10), "the introduction is shown once")
            XCTAssertFalse(app.buttons["introduction.start"].exists)
            tap("setup.start")
            let field = app.textFields["setup.name"]
            XCTAssertTrue(field.waitForExistence(timeout: 8))
            field.typeText("Noor")
            tap("setup.next"); tap("address.feminine"); tap("setup.next"); tap("voice.two"); tap("setup.next")
            Thread.sleep(forTimeInterval: 1)
            enter("2580")
            Thread.sleep(forTimeInterval: 1)
        }
        open()
        untilConfirm(isFirst: true)
        app.terminate()
        open()
        untilConfirm(isFirst: false)
        enter("2580")
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
        app.terminate()
        open()
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["home.greeting"].label.contains("Noor"))
    }
    func testLightAppearance() {
        launch("en", ["-loomiName", "Noor", "-loomiAppearance", "light"])
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
        shot("en HOM-01 light")
    }
    func testNoActivities() {
        launch("ar", ["-loomiName", "نور", "-loomiNoActivities", "YES"])
        XCTAssertTrue(app.descendants(matching: .any)["home.empty"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertFalse(app.buttons["home.activities"].exists)
        shot("ar HOM-01 empty")
    }
    func testLargestTextStaysReachable() {
        let large = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]
        launch("ar", ["-loomiName", "عبدالرحمن"] + large)
        XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
        shot("ar HOM-01 largest text")
        if !app.buttons["home.loomi"].isHittable { app.swipeUp() }
        XCTAssertTrue(app.buttons["home.loomi"].isHittable)
        launch("en", large)
        tap("introduction.start")
        for page in 1...4 {
            shot("en introduction \(page) largest text")
            XCTAssertTrue(app.buttons["introduction.skip"].isHittable)
            tap("introduction.next")
        }
        tap("setup.start")
        shot("en ONB-02 largest text")
        XCTAssertTrue(app.buttons["setup.next"].exists)
    }
    func testWideIPad() throws {
        try XCTSkipUnless(isPad)
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        for (language, name) in [("ar", "نور"), ("en", "Noor")] {
            launch(language, ["-loomiName", name])
            XCTAssertTrue(app.buttons["home.activities"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["home.loomi"].isHittable)
            XCTAssertGreaterThan(app.buttons["home.settings"].frame.midX, app.frame.width * 0.75)
            shot("\(language) HOM-01 wide")
            launch(language)
            XCTAssertTrue(app.buttons["introduction.start"].waitForExistence(timeout: 10))
            shot("\(language) ONB-01 wide")
            tap("introduction.start")
            shot("\(language) introduction wide")
        }
    }
    func testAccessibilityAudit() throws {
        for more in [["-loomiName", "Noor"], []] {
            launch("en", more)
            XCTAssertTrue(app.buttons[more.isEmpty ? "introduction.start" : "home.activities"].waitForExistence(timeout: 10))
            let kinds: XCUIAccessibilityAuditType = [.contrast, .hitRegion, .sufficientElementDescription, .trait]
            try app.performAccessibilityAudit(for: kinds)
            guard more.isEmpty else { continue }
            tap("introduction.start")
            for _ in 1...4 { try app.performAccessibilityAudit(for: kinds); tap("introduction.next") }
            try app.performAccessibilityAudit(for: kinds)
        }
    }

    func testIntroductionBackSkipAndOnlyOnce() {
        let arguments = ["-loomiStore", UUID().uuidString, "-AppleLanguages", "(ar)", "-AppleLocale", "ar_SA"]
        func open() { app.launchArguments = arguments; app.launch() }
        let title = app.staticTexts["page.title"]
        func expect(_ text: String) { XCTAssertTrue(title.wait(for: \.label, toEqual: text, timeout: 5), "\(title.label), expected \(text)") }
        open()
        expect("هلا! أنا لومي")
        tap("introduction.start")
        for (number, text) in ["رفيق نحو الاستقلالية", "خطوة بخطوة", "التعبير بسهولة", "نتابع التقدم معًا"].enumerated() {
            expect(text)
            shot("ar introduction \(number + 1)")
            XCTAssertGreaterThanOrEqual(app.buttons["introduction.skip"].frame.height, 48)
            if number < 3 { tap("introduction.next") }
        }
        tap("introduction.back")
        expect("التعبير بسهولة")
        app.terminate()
        open()
        expect("هلا! أنا لومي")            // not finished, so it comes again
        tap("introduction.start")
        tap("introduction.skip")
        expect("خلّونا نجهّز لومي")
        app.terminate()
        open()
        expect("خلّونا نجهّز لومي")
        XCTAssertFalse(app.buttons["introduction.next"].exists)
    }
}
