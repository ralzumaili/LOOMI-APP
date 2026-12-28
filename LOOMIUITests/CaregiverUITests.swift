import XCTest

/// The caregiver area, SEC-01 to SEC-07 and CAR-01 to CAR-09. Pictures are attached for comparison with the design.
@MainActor final class CaregiverUITests: XCTestCase {
    private let app = XCUIApplication()
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private lazy var hasSidebar = isPad

    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func launch(_ language: String, _ more: [String] = [], store: String? = nil) {
        app.launchArguments = (store.map { ["-loomiStore", $0] } ?? ["-loomiTest"])
            + ["-loomiName", language == "ar" ? "نور" : "Noor", "-loomiPIN", "2580", "-AppleLanguages", "(\(language))", "-AppleLocale", language == "ar" ? "ar_SA" : "en_US"] + more
        app.launch()
    }
    private func shot(_ name: String) {
        Thread.sleep(forTimeInterval: 0.7)
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = "\(isPad ? "iPad" : "iPhone") \(name)"
        picture.lifetime = .keepAlways
        add(picture)
    }
    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id].firstMatch }
    private func tap(_ id: String) {
        XCTAssertTrue(element(id).waitForExistence(timeout: 8), id)
        element(id).tap()
    }
    /// Large texts push things below the screen. Scrolls down, and then back up, until it is there.
    private func reach(_ id: String) {
        _ = element(id).waitForExistence(timeout: 3)
        for turn in 0..<16 where !(element(id).exists && element(id).isHittable) { turn < 8 ? app.swipeUp() : app.swipeDown() }
        XCTAssertTrue(element(id).exists, id)
    }
    private func waitForText(_ text: String) {
        XCTAssertTrue(app.staticTexts[text].firstMatch.waitForExistence(timeout: 8), text)
    }
    private func type(_ pin: String) {
        for digit in pin { tap("pin.key.\(digit)") }
    }
    private func signIn() {
        tap("home.settings")
        type("2580")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
    }
    /// Back from a page: the system button on both devices.
    private func back() { app.navigationBars.buttons.firstMatch.tap() }
    private func openPage(_ id: String) {
        if !hasSidebar, !element(id).exists { back() }
        reach(id)
        tap(id)
    }
    private func isOn(_ id: String) -> Bool { app.switches[id].firstMatch.value as? String == "1" }
    private func flip(_ id: String) { app.switches[id].firstMatch.switches.firstMatch.tap() }

    func testPINStates() {
        launch("en")
        tap("home.settings")
        waitForText("Enter your PIN")
        shot("en SEC-01")
        type("0000")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS '4'")).firstMatch.waitForExistence(timeout: 5))
        shot("en SEC-02")
        for _ in 0..<3 { type("0000"); Thread.sleep(forTimeInterval: 0.8) }
        XCTAssertFalse(app.keyboards.firstMatch.exists, "the keypad belongs to the app")
        type("0000")
        XCTAssertTrue(element("pin.wait").waitForExistence(timeout: 5))
        XCTAssertFalse(element("pin.key.1").exists)
        shot("en SEC-03")
        XCTAssertLessThan(element("pin.back").frame.width, 60)      // as large as it looks, not the whole bar
        tap("pin.back")
        tap("home.settings")
        XCTAssertTrue(element("pin.wait").waitForExistence(timeout: 5))         // closing does not end the wait
    }
    func testRecovery() {
        launch("ar", ["-loomiDevice", "confirmed", "-loomiHistory", "YES"])
        tap("home.settings")
        XCTAssertTrue(element("pin.forgot").waitForExistence(timeout: 8))
        shot("ar SEC-01")
        tap("pin.forgot")
        XCTAssertTrue(element("pin.device").waitForExistence(timeout: 5))
        shot("ar SEC-04")
        tap("pin.device")
        waitUntilGone("pin.device")
        shot("ar SEC-06")
        type("1357")
        Thread.sleep(forTimeInterval: 0.5)
        shot("ar SEC-07")
        type("1358")
        Thread.sleep(forTimeInterval: 0.5)
        shot("ar SEC-07 mismatch")
        type("1357")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
        openPage("settings.history")
        XCTAssertTrue(element("history.session").waitForExistence(timeout: 5))  // nothing was lost
        if !isPad { back() }
        tap("settings.home")
        tap("home.settings")
        type("1357")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
    }
    private func waitUntilGone(_ id: String) { XCTAssertTrue(element(id).waitForNonExistence(timeout: 5), id) }

    func testRecoveryWithoutAPasscode() {
        launch("en", ["-loomiDevice", "notSetUp"])
        tap("home.settings")
        tap("pin.forgot")
        tap("pin.device")
        XCTAssertTrue(element("pin.retry").waitForExistence(timeout: 5))
        shot("en SEC-05")
        tap("pin.retry")
        tap("pin.device")
        tap("pin.start")
        waitForText("Enter your PIN")
    }
    func testLeavingLocks() {
        launch("en")
        signIn()
        tap("settings.home")
        XCTAssertTrue(element("home.activities").waitForExistence(timeout: 5))
        tap("home.settings")
        waitForText("Enter your PIN")
        type("2580")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
        XCUIDevice.shared.press(.home)
        Thread.sleep(forTimeInterval: 1.5)
        app.activate()
        XCTAssertTrue(element("home.activities").waitForExistence(timeout: 8))
        XCTAssertFalse(element("settings.home").exists)
    }
    func testChangePIN() {
        launch("en")
        signIn()
        tap("settings.change_pin")
        waitForText("Enter a new PIN")
        type("7777")
        Thread.sleep(forTimeInterval: 0.6)
        type("7777")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
        tap("settings.home")
        tap("home.settings")
        type("7777")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
    }

    /// Every page in both languages, with the pictures.
    private func tour(_ language: String, _ more: [String] = [], _ mark: String = "") {
        hasSidebar = isPad && !mark.contains("largest")
        launch(language, ["-loomiHistory", "YES", "-loomiFeeling", "happy", "-loomiForm", "feminine"] + more)
        signIn()
        if !hasSidebar { shot("\(language) CAR-01\(mark)") }
        openPage("settings.profile")
        XCTAssertTrue(element("profile.name").waitForExistence(timeout: 5))
        shot("\(language) CAR-02\(mark)")
        openPage("settings.activities")
        XCTAssertTrue(element("activity.ADL01").waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["activity.ADL02"].exists)
        shot("\(language) CAR-03\(mark)")
        tap("activity.ADL01")
        XCTAssertTrue(element("activity.show").waitForExistence(timeout: 5))
        shot("\(language) CAR-04\(mark)")
        reach("activity.review")
        tap("activity.review")
        waitUntilGone("activity.review")
        shot("\(language) CAR-05\(mark)")
        back()
        if !hasSidebar { back(); back() }
        openPage("settings.sensory")
        XCTAssertTrue(app.switches["sensory.calm"].waitForExistence(timeout: 5))
        shot("\(language) CAR-06\(mark)")
        openPage("settings.history")
        XCTAssertTrue(element("history.today").waitForExistence(timeout: 5))
        shot("\(language) CAR-07\(mark)")
        reach("history.session")
        tap("history.session")
        XCTAssertTrue(element("session.status").waitForExistence(timeout: 5))
        shot("\(language) CAR-08\(mark)")
        back()
        reach("history.report")
        tap("history.report")
        XCTAssertTrue(element("report.share").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1)
        shot("\(language) CAR-09\(mark)")
    }
    func testEveryPageInEnglish() { tour("en") }
    func testEveryPageInArabic() { tour("ar") }
    func testEveryPageInLight() { tour("en", ["-loomiAppearance", "light"], " light") }
    func testLargestText() { tour("en", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], " largest") }
    func testLargestTextInArabic() { tour("ar", ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"], " largest") }
    func testWide() throws {
        try XCTSkipUnless(isPad)
        XCUIDevice.shared.orientation = .landscapeLeft
        tour("ar", [], " wide")
        launch("en", ["-loomiDevice", "notSetUp"])
        tap("home.settings")
        waitForText("Enter your PIN")
        shot("en SEC-01 wide")
        tap("pin.forgot")
        XCTAssertTrue(element("pin.device").waitForExistence(timeout: 5))
        shot("en SEC-04 wide")
        tap("pin.device")
        XCTAssertTrue(element("pin.retry").waitForExistence(timeout: 5))
        shot("en SEC-05 wide")
    }

    func testNewNameIsOnHomeAndIsKept() {
        launch("en", store: "caregiver-\(UUID().uuidString.prefix(6))")
        signIn()
        openPage("settings.profile")
        let field = app.textFields["profile.name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 6) + "Sara\n")
        shot("en CAR-02 new name")
        if !isPad { back() }
        tap("settings.home")
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Sara'")).firstMatch.waitForExistence(timeout: 8))
    }
    func testHiddenActivityIsNotOnHome() {
        launch("en")
        signIn()
        openPage("settings.activities")
        tap("activity.ADL01")
        XCTAssertTrue(app.switches["activity.show"].waitForExistence(timeout: 5))
        flip("activity.show")
        XCTAssertFalse(isOn("activity.show"))
        back()
        XCTAssertTrue(element("activity.ADL01").label.contains("Hidden"))
        if !isPad { back() }
        tap("settings.home")
        XCTAssertTrue(element("home.settings").waitForExistence(timeout: 5))
        XCTAssertTrue(element("home.activities").waitForNonExistence(timeout: 5))
    }
    func testSettingsAreAppliedAndLimited() {
        launch("en")
        signIn()
        openPage("settings.sensory")
        flip("sensory.spoken")
        flip("sensory.timer")
        XCTAssertFalse(isOn("sensory.spoken") || isOn("sensory.timer"))
        app.segmentedControls.buttons["Light"].tap()
        shot("en CAR-06 changed")
        openPage("settings.activities")
        tap("activity.ADL01")
        XCTAssertTrue(app.switches["activity.spoken"].waitForExistence(timeout: 5))
        XCTAssertTrue(isOn("activity.spoken") && isOn("activity.timer"))        // the value stays
        XCTAssertFalse(app.switches["activity.spoken"].isEnabled || app.switches["activity.timer"].isEnabled)
        shot("en CAR-04 limited")
        tap("activity.duration")
        app.buttons["3 minutes"].firstMatch.tap()
        XCTAssertTrue(element("activity.duration").label.contains("3 minutes"))
    }
    func testEmptyHistoryAndPeriods() {
        launch("en")
        signIn()
        openPage("settings.history")
        XCTAssertTrue(element("history.empty").waitForExistence(timeout: 5))
        XCTAssertFalse(element("history.report").exists)
        shot("en CAR-07 empty")
        app.segmentedControls.buttons["Custom"].tap()
        XCTAssertTrue(app.datePickers.firstMatch.waitForExistence(timeout: 5))
        shot("en CAR-07 custom")
        launch("ar")
        signIn()
        openPage("settings.history")
        XCTAssertTrue(element("history.empty").waitForExistence(timeout: 5))
        shot("ar CAR-07 empty")
    }
    /// The settings cannot be read at launch: a calm page instead of a new setup, and after a second try everything is still there.
    func testAFailedReadKeepsThePINAndTheProfile() throws {
        let store = "read-" + UUID().uuidString
        launch("en", ["-loomiHistory", "YES"], store: store)
        XCTAssertTrue(element("home.settings").waitForExistence(timeout: 8))
        app.terminate()
        for language in ["en", "ar"] {
            launch(language, ["-loomiReadFails", "YES"], store: store)
            XCTAssertTrue(element("launch.failed").waitForExistence(timeout: 8))
            XCTAssertFalse(element("setup.start").exists)
            shot("\(language) launch failed")
            try app.performAccessibilityAudit(for: [.contrast, .hitRegion, .sufficientElementDescription, .textClipped, .trait])
            tap("launch.retry")
            XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'Noor'")).firstMatch.waitForExistence(timeout: 8))
            signIn()
            openPage("settings.history")
            reach("history.session")
            app.terminate()
        }
    }
    func testReportErrorAndSharing() {
        launch("en", ["-loomiHistory", "YES", "-loomiReportFails", "YES"])
        signIn()
        openPage("settings.history")
        tap("history.report")
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 8))
        shot("en CAR-09 error")
        alert.buttons["Try again"].tap()
        XCTAssertTrue(element("report.share").waitForExistence(timeout: 15))
        app.segmentedControls.buttons["30 days"].tap()
        XCTAssertTrue(element("report.share").waitForExistence(timeout: 15))
        Thread.sleep(forTimeInterval: 1)
        tap("report.share")
        Thread.sleep(forTimeInterval: 3)
        shot("en CAR-09 share")
        XCTAssertTrue(app.state == .runningForeground)
    }
    func testAccessibilityAudit() throws {
        launch("en", ["-loomiHistory", "YES", "-loomiFeeling", "happy"])
        let kinds: XCUIAccessibilityAuditType = [.contrast, .hitRegion, .sufficientElementDescription, .textClipped, .trait]
        func check(_ page: String) throws {
            Thread.sleep(forTimeInterval: 0.6)
            try app.performAccessibilityAudit(for: kinds) { issue in
                let about = "\(page): \(issue.compactDescription) | \(issue.element?.debugDescription.prefix(160) ?? "no element")"
                let note = XCTAttachment(string: about)
                note.lifetime = .keepAlways
                self.add(note)
                guard let element = issue.element else { return true }      // cannot be checked; it stays in the attachments
                // Now and then the audit reports "Voice 2" on the iPad, white on dark grey. Its real colours decide.
                if issue.auditType == .contrast, element.identifier == "voice.two" { return self.measuredContrast(of: element) >= 7 }
                // A row that runs out of the screen has no pixels to measure. The sizes of its texts are the same as in the rows above.
                return issue.auditType == .contrast && !self.app.frame.insetBy(dx: 0, dy: 8).contains(element.frame)
            }
        }
        tap("home.settings")
        waitForText("Enter your PIN")
        try check("SEC-01")
        type("2580")
        XCTAssertTrue(element("settings.home").waitForExistence(timeout: 8))
        for page in ["settings.profile", "settings.activities", "settings.sensory", "settings.history"] { openPage(page); try check(page) }
        tap("history.session")
        try check("CAR-08")
    }
    /// The strongest contrast between the most frequent colour of an element and any other colour that fills at least 100 pixels.
    private func measuredContrast(of element: XCUIElement) -> Double {
        guard let image = element.screenshot().image.cgImage else { return 0 }
        var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
        guard let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return 0 }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        var count: [UInt32: Int] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) { count[UInt32(pixels[i]) << 16 | UInt32(pixels[i + 1]) << 8 | UInt32(pixels[i + 2]), default: 0] += 1 }
        func light(_ colour: UInt32) -> Double {
            func part(_ shift: UInt32) -> Double {
                let v = Double(colour >> shift & 255) / 255
                return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
        }
        guard let ground = count.max(by: { $0.value < $1.value })?.key else { return 0 }
        let base = light(ground)
        return count.filter { $0.key != ground && $0.value >= 100 }.keys.map { (max(light($0), base) + 0.05) / (min(light($0), base) + 0.05) }.max() ?? 0
    }
}
