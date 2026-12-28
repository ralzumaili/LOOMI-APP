import Foundation
import PDFKit
import SwiftData
import Testing
import SwiftUI
@testable import LOOMI

/// SEC-01 to SEC-07 and the lock.
@MainActor @Suite struct CaregiverGateTests {
    private final class Count { var value = 0 }
    let secrets = FakeSecrets(), clock = Clock()
    private let closed = Count()

    private func auth(_ device: DeviceCheck = .confirmed) async throws -> LocalCaregiverAuthService {
        let auth = LocalCaregiverAuthService(secrets: secrets, rounds: 1_000, now: { [clock] in clock.now }, deviceLock: { device })
        if !auth.hasPIN() { try await auth.setPIN("2580") }
        return auth
    }
    private func model(_ auth: LocalCaregiverAuthService) -> CaregiverViewModel {
        let model = CaregiverViewModel(auth: auth, now: { [clock] in clock.now }, close: { [closed] in closed.value += 1 })
        model.start()
        return model
    }
    /// All digits in one moment, as from a very quick hand.
    private func type(_ pin: String, in model: CaregiverViewModel) async {
        let screen = model.screen ?? .enter
        for digit in pin.compactMap(\.wholeNumberValue) { model.press(.digit(digit), on: screen) }
        await model.pinChanged()
    }

    @Test func theRightPINOpensTheSettings() async throws {
        let auth = try await auth(), model = model(auth)
        #expect(model.screen == .enter)
        await type("258", in: model)
        #expect(model.screen == .enter && model.pin == "258")
        await type("0", in: model)
        #expect(model.screen == nil && auth.isSignedIn && model.pin.isEmpty)
    }
    @Test func wrongTriesCountDownAndTheFifthWaits() async throws {
        let auth = try await auth(), first = model(auth)
        for left in [4, 3, 2, 1] {
            await type("0000", in: first)
            #expect(first.attemptsLeft == left && first.pin.isEmpty && first.screen == .enter)
        }
        first.back()                                        // Close and open again: the tries stay
        #expect(closed.value == 1)
        let model = model(auth)
        await type("0000", in: model)
        #expect(model.screen == .locked && model.secondsLeft == 30)
        clock.now += 29.5
        model.refreshWait()
        #expect(model.screen == .locked && model.secondsLeft == 1)
        clock.now += 1
        model.refreshWait()
        #expect(model.screen == .enter)
        await type("2580", in: model)
        #expect(model.screen == nil)
    }
    @Test func theMessageGoesWhenTypingStartsAgain() async throws {
        let model = model(try await auth())
        await type("0000", in: model)
        #expect(model.attemptsLeft == 4)
        await type("2", in: model)
        #expect(model.attemptsLeft == nil)
    }
    /// Also during the wait. Afterwards only the PIN is different, and the tries start again.
    @Test func recoveryWithTheDeviceLock() async throws {
        let auth = try await auth(), model = model(auth)
        for _ in 0..<5 { await type("0000", in: model) }
        model.forgotPIN()
        #expect(model.screen == .forgot)
        await model.confirmDevice()
        #expect(model.screen == .new && !auth.isSignedIn)
        await type("1357", in: model)
        #expect(model.screen == .confirm && model.pin.isEmpty)
        await type("1358", in: model)
        #expect(model.pinsDiffer && model.screen == .confirm && model.pin.isEmpty)
        #expect(auth.lockedUntil != nil)                    // nothing is saved yet
        await type("1357", in: model)
        #expect(model.screen == nil && auth.isSignedIn && auth.lockedUntil == nil)
        auth.signOut()
        #expect(try await auth.check("2580") == .incorrect(attemptsLeft: 4))
        #expect(try await auth.check("1357") == .correct)
    }
    @Test func cancelledOrMissingDeviceLockChangesNothing() async throws {
        let cancelled = model(try await auth(.cancelled))
        cancelled.forgotPIN()
        await cancelled.confirmDevice()
        #expect(cancelled.screen == .forgot)
        cancelled.back()
        #expect(cancelled.screen == .enter)

        let auth = try await auth(.notSetUp), model = model(auth)
        model.forgotPIN()
        await model.confirmDevice()
        #expect(model.screen == .unavailable)
        model.forgotPIN()                                   // Try again
        #expect(model.screen == .forgot)
        await model.confirmDevice()
        model.showStart()                                   // Go back
        #expect(model.screen == .enter)
        #expect(try await auth.check("2580") == .correct)
    }
    @Test func changingThePINFromTheSettings() async throws {
        let auth = try await auth(), model = model(auth)
        model.changePIN()
        #expect(model.screen == .enter)                     // not before signing in
        await type("2580", in: model)
        model.path = [.history]
        model.changePIN()
        #expect(model.screen == .new)
        model.back()
        #expect(model.screen == nil)
        model.changePIN()
        await type("9999", in: model)
        model.back()
        #expect(model.screen == .new)
        await type("9999", in: model)
        await type("9999", in: model)
        #expect(model.screen == nil && model.path == [.history])
        #expect(try await auth.check("9999") == .correct)
    }
    @Test func aFailedSaveKeepsTheOldPIN() async throws {
        let auth = try await auth(), model = model(auth)
        await type("2580", in: model)
        model.changePIN()
        secrets.failWrites()
        await type("9999", in: model)
        await type("9999", in: model)
        #expect(model.failed && model.screen == .confirm)
        #expect(auth.hasPIN())
    }
    @Test func fiveMinutesWithoutATouchLocks() async throws {
        let auth = try await auth(), model = model(auth)
        await type("2580", in: model)
        clock.now += 299
        model.checkIdle()
        #expect(auth.isSignedIn)
        model.touched()
        clock.now += 299
        model.checkIdle()
        #expect(auth.isSignedIn && closed.value == 0)
        clock.now += 1
        model.checkIdle()
        #expect(!auth.isSignedIn && closed.value == 1)
        model.leave()
        #expect(closed.value == 1)
    }
    @Test func theBackgroundLocksTheSettingsAndEndsARecovery() async throws {
        let auth = try await auth(), settings = model(auth)
        await type("2580", in: settings)
        settings.wentToBackground()
        #expect(!auth.isSignedIn && closed.value == 1)

        let recovery = model(auth)
        recovery.forgotPIN()
        recovery.wentToBackground()                         // to turn on a passcode in the Settings app
        #expect(recovery.screen == .forgot && closed.value == 1)
        await recovery.confirmDevice()
        recovery.wentToBackground()
        #expect(closed.value == 2 && !auth.isSignedIn)

        let typing = model(auth)
        await type("25", in: typing)
        typing.wentToBackground()
        #expect(typing.pin.isEmpty && closed.value == 2)
    }
    @Test func openingAlwaysAsksAgain() async throws {
        let auth = try await auth()
        #expect(try await auth.check("2580") == .correct)
        #expect(model(auth).screen == .enter && !auth.isSignedIn)
    }
    /// SwiftUI creates models that it does not use. They must not sign the caregiver out.
    @Test func anUnusedModelChangesNothing() async throws {
        let auth = try await auth(), used = model(auth)
        await type("2580", in: used)
        _ = CaregiverViewModel(auth: auth, now: { [clock] in clock.now }, close: {})
        used.start()
        #expect(auth.isSignedIn && used.screen == nil)
        used.changePIN()
        #expect(used.screen == .new)
    }
}

/// CAR-02 to CAR-06.
@MainActor @Suite struct CaregiverSettingsTests {
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    init() throws {
        container = try LoomiStore.inMemory()
        try SwiftDataProfileRepository(context: container.mainContext).create(name: "Test", addressForm: .feminine, voice: .voice1)
    }
    private func saved() throws -> BeneficiaryProfile { try #require(try ModelContext(container).fetch(FetchDescriptor<BeneficiaryProfile>()).first) }

    @Test func nameFormAndVoiceAreSavedOnTheirOwn() throws {
        let model = ProfileViewModel(profiles: SwiftDataProfileRepository(context: context), audio: nil)
        model.name = "  New name "
        model.saveName()
        #expect(try saved().name == "New name" && saved().addressForm == .feminine && saved().voice == .voice1)
        model.choose(.voice2)
        #expect(try saved().name == "New name" && saved().addressForm == .feminine && saved().voice == .voice2)
        model.choose(.masculine)
        #expect(try saved().addressForm == .masculine && saved().voice == .voice2)
        model.name = "   "
        model.saveName()
        #expect(try model.name == "New name" && saved().name == "New name")
    }
    @Test func onlyWorkingActivitiesCanBeOpened() throws {
        let activities = BundledActivityRepository(context: context), model = ActivitiesViewModel(activities: activities)
        #expect(model.available.map(\.id) == ["ADL01"] && model.available[0].stepCount == 10 && model.available[0].isShown)
        #expect(model.comingSoon.count == 8)
    }
    @Test func activitySettingsAreSavedAndKeepTheirValueWhenLimited() throws {
        let activities = BundledActivityRepository(context: context), preferences = SwiftDataPreferencesRepository(context: context)
        let model = ActivitySettingsViewModel(activityID: "ADL01", activities: activities, preferences: preferences)
        #expect(!model.voiceIsLimited && !model.timerIsLimited)
        model.set(\.timerSeconds, to: 180)
        model.set(\.isEnabled, to: false)
        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<ActivitySetting>()).first)
        #expect(saved.timerSeconds == 180 && !saved.isEnabled && saved.spokenInstructions)
        #expect(!ActivitiesViewModel(activities: activities).available[0].isShown)

        SensoryViewModel(preferences: preferences, appearance: AppearanceManager(saved: .dark)).set(\.spokenInstructions, to: false)
        let limited = ActivitySettingsViewModel(activityID: "ADL01", activities: activities, preferences: preferences)
        #expect(limited.voiceIsLimited && !limited.timerIsLimited && limited.setting?.spokenInstructions == true)
    }
    @Test func appearanceChangesAtOnceAndIsSaved() throws {
        let appearance = AppearanceManager(saved: .dark), model = SensoryViewModel(preferences: SwiftDataPreferencesRepository(context: context), appearance: appearance)
        model.chosenAppearance.wrappedValue = .light
        model.isOn(\.calmMode).wrappedValue = true
        #expect(appearance.option == .light)
        let saved = try #require(try ModelContext(container).fetch(FetchDescriptor<CaregiverPreferences>()).first)
        #expect(saved.appearance == .light && saved.calmMode && saved.vibration)
    }
}

// The example sessions exist in development builds only.
#if DEBUG
/// CAR-07 to CAR-09, with the example of the V4.2 report design.
@MainActor @Suite struct HistoryAndReportTests {
    let container: ModelContainer
    let calendar: Calendar
    let dates: LoomiDates
    let now: Date
    private var context: ModelContext { container.mainContext }

    init() throws {
        container = try LoomiStore.inMemory()
        dates = .report(isArabic: false, timeZone: try #require(TimeZone(identifier: "Asia/Riyadh")))
        calendar = dates.calendar
        now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9, minute: 41)))
        try SwiftDataProfileRepository(context: container.mainContext).create(name: "Noor", addressForm: .feminine, voice: .voice1)
    }
    private func day(_ day: Int, _ month: Int = 12, hour: Int = 0, minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }
    private func insertExample() throws {
        let steps = try BundledActivityRepository(context: context).steps(for: "ADL01").map(\.stepID)
        try SampleSessions.insert(into: context, steps: steps, now: now, calendar: calendar)
    }
    private func addSession(_ start: Date, _ status: SessionStatus) throws {
        let session = ActivitySession(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120, now: start)
        session.status = status
        if status == .completed || status == .stopped { session.endedAt = start + 60 }
        context.insert(session)
        try context.save()
    }
    private func model() throws -> HistoryViewModel {
        let model = HistoryViewModel(reader: HistoryReader(sessions: SwiftDataSessionRepository(context: context), activities: BundledActivityRepository(context: context), now: { [now] in now }),
                                     feelings: SwiftDataTodayFeelingRepository(context: context), profiles: SwiftDataProfileRepository(context: context),
                                     board: try AACBoard.load(), dates: dates)
        model.load()
        return model
    }
    private func pdf(_ summary: ReportSummary, arabic: Bool = false) throws -> PDFDocument {
        try #require(PDFDocument(data: PDFReportRenderer(isArabic: arabic, timeZone: calendar.timeZone).data(summary)))
    }
    /// With one kind of space, because the time has a narrow one.
    private func text(_ document: PDFDocument, _ page: Int) -> String { plain(document.page(at: page)?.string ?? "") }
    private func plain(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    @Test func theNumbersOfTheDesign() throws {
        try insertExample()
        let model = try model(), report = model.summary()
        #expect(model.records.map(\.marked.count) == [10, 6, 10, 10, 3])
        #expect(model.completedCount == 3 && model.helpCount == 4 && report.replayCount == 6)
        #expect(report.steps.map(report.markedSessions) == [5, 5, 5, 4, 4, 4, 3, 3, 3, 3])
        #expect(report.steps.map(report.help) == [0, 1, 0, 2, 0, 0, 1, 0, 0, 0])
        #expect(report.steps.map(report.replays) == [0, 0, 1, 1, 1, 2, 1, 0, 0, 0])
        #expect(report.from == day(16) && report.to == day(22) && report.beneficiaryName == "Noor")
    }
    @Test func periodsHaveWholeDaysAndNoFuture() throws {
        for (start, isIn) in [(day(15, hour: 23, minute: 59), false), (day(16), true), (day(22, hour: 9), true)] {
            try addSession(start, .completed)
            #expect(try model().records.contains { $0.startedAt == start } == isIn)
        }
        let model = try model()
        model.period.choice = .thirty
        #expect(model.days.from == day(23, 11) && model.records.count == 3)
        model.period.customFrom = day(15, hour: 13)
        model.period.customTo = day(15, hour: 14)
        model.period.choice = .custom
        #expect(model.records.map(\.startedAt) == [day(15, hour: 23, minute: 59)])
        model.period.customTo = day(30)
        #expect(model.days.to == day(22))
        model.period.customFrom = day(29)
        #expect(model.days.from == day(22))
    }
    /// Open sessions are not in history. One that is older than a day is closed first, and then it is.
    @Test func openSessionsStayOut() throws {
        try addSession(now - 3600, .active)
        #expect(try model().records.isEmpty)
        try addSession(day(18), .paused)
        let records = try model().records
        #expect(records.count == 1 && records[0].startedAt == day(18) && !records[0].isCompleted)
    }
    @Test func todaysFeelingIsForTodayOnlyAndStaysWithoutSessions() throws {
        #expect(try model().today == nil)
        try SwiftDataTodayFeelingRepository(context: context).choose(.happy, now: now)
        let model = try model()
        #expect(model.today?.feeling == (L10n.isArabic ? "مبسوطة" : "Happy") && model.records.isEmpty)
        #expect(model.today?.time.contains("9:41") == true)
        model.period.choice = .thirty
        #expect(model.today != nil)
    }
    @Test(arguments: [false, true]) func theReportHasRealTextAndTheRightNumbers(arabic: Bool) throws {
        try insertExample()
        let document = try pdf(try model().summary(), arabic: arabic)
        #expect(document.pageCount == 2)
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == CGSize(width: 595, height: 842))
        let first = text(document, 0), second = text(document, 1)
        #expect(first.contains("Noor"))
        if arabic {
            let all = first + second
            #expect(all.unicodeScalars.contains { ("٠"..."٩").contains($0) })
        }
        // Test complete phrases when the layout matches the app language.
        if arabic == L10n.isArabic {
            let firstParts = arabic
                ? ["١٦ إلى ٢٢ ديسمبر ٢٠٢٦", "٣ من ٥", "الثلاثاء ٢٢ ديسمبر، ٧:٤٠", "٦ من ١٠", "صفحة ١ من ٢"]
                : ["16 to 22 December 2026", "3 of 5", "Tue 22 Dec, 7:40", "6 of 10", "Page 1 of 2"]
            let secondParts = arabic
                ? ["٤. تفريش الخارج", "٤ من ٥ جلسات", "صفحة ٢ من ٢"]
                : ["4. Brush outside", "4 of 5 sessions", "Page 2 of 2"]
            for part in firstParts { #expect(first.contains(part), "\(part)") }
            for part in secondParts { #expect(second.contains(part), "\(part)") }
        }
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] != nil)
    }
    /// A replay is a tap on the button. History and the report say so in both languages, and never that somebody listened.
    @Test(arguments: [false, true]) func replaysAreCalledRequests(arabic: Bool) throws {
        try insertExample()
        let summary = try model().summary(), document = try pdf(summary, arabic: arabic)
        let first = text(document, 0), second = text(document, 1)
        #expect(summary.replayCount == 6, "the numbers stay as they were")
        // The bundle selects words. The renderer selects layout and number formatting.
        let firstParts = L10n.isArabic
            ? ["طلبات إعادة التعليمات", "طلبات الإعادة", "ضغطات زر إعادة الصوت"]
            : ["Instruction replay requests", "Replay requests", "Taps on the replay button"]
        for part in firstParts { #expect(first.contains(part), "\(part)") }
        // Check fragments separately because PDFKit can reorder punctuation.
        let secondParts = L10n.isArabic
            ? ["طلبات الإعادة", "ولا يؤكد أن", "التعليمات سُمعت"]
            : ["Replay requests", "It does not confirm that the", "instruction was heard"]
        for part in secondParts {
            let extracted = second.replacingOccurrences(of: "سُ معت", with: "سُمعت")
            #expect(extracted.contains(part), "\(part)")
        }
        let url = try #require(Bundle.main.url(forResource: arabic ? "ar" : "en", withExtension: "lproj"))
        let words = try #require(Bundle(url: url))
        for key in ["session.replays", "report.replays_total", "report.note.replays", "session.replays.note"] {
            #expect(words.localizedString(forKey: key, value: "?", table: nil).lowercased().contains(arabic ? "طلب" : "request"), "\(key)")
        }
    }
    /// The notes are the last thing on the last page. They end above the line at the bottom, also with a long name.
    @Test(arguments: [false, true]) func theNotesFitOnThePage(arabic: Bool) throws {
        try insertExample()
        try #require(try SwiftDataProfileRepository(context: context).load()).name = arabic ? "عبدالرحمن محمد عبدالله إبراهيم السليمان الطويل جدا" : "Abdulrahman Mohammed Abdullah Alexander Lastword the Second"
        let model = try model()
        model.period.choice = .thirty
        let document = try pdf(model.summary(), arabic: arabic), page = try #require(document.page(at: document.pageCount - 1))
        let limited = try #require(page.selection(for: CGRect(x: 0, y: 0, width: 595, height: 45))?.string)       // from the bottom: only the foot of the page
        #expect(limited.split(whereSeparator: \.isNewline).count <= 2, "\(limited)")
        let body = try #require(page.selection(for: CGRect(x: 0, y: 48, width: 595, height: 700))?.string)
        #expect(body.count > 300)
    }
    /// The feeling is private. It is not in the report, and neither are percentages.
    @Test func noFeelingAndNoScoreInTheReport() throws {
        try insertExample()
        let before = try pdf(try model().summary())
        for feeling in FeelingKind.allCases { try SwiftDataTodayFeelingRepository(context: context).choose(feeling, now: now) }
        let after = try pdf(try model().summary())
        #expect(text(before, 0) + text(before, 1) == text(after, 0) + text(after, 1))
        let all = (text(after, 0) + text(after, 1)).lowercased()
        for word in ["happy", "sad", "scared", "sleepy", "feeling", "%", "score"] { #expect(!all.contains(word), "\(word)") }
    }
    @Test func manySessionsContinueOnMorePages() throws {
        for number in 0..<60 { try addSession(day(1) + TimeInterval(number * 7 * 3600), number.isMultiple(of: 2) ? .completed : .stopped) }
        let model = try model()
        model.period.choice = .thirty
        let summary = model.summary()
        #expect(summary.sessions.count == 60)
        let document = try pdf(summary, arabic: L10n.isArabic)
        let reportDates = LoomiDates.report(isArabic: L10n.isArabic, timeZone: calendar.timeZone)
        #expect(document.pageCount >= 4)
        let all = (0..<document.pageCount).map { text(document, $0) }.joined(separator: "\n")
        for session in summary.sessions { #expect(all.contains(plain(reportDates.dayAndTime(session.startedAt)))) }
        #expect(text(document, 0).contains(L10n.isArabic ? "أحدث ١٠ جلسات من أصل ٦٠" : "10 newest of 60"))
        #expect(!text(document, 0).contains(L10n.isArabic ? "تفاصيل الخطوات في الصفحة التالية" : "continue"))
    }
    /// An Arabic name in an English report, and one session is not "sessions".
    @Test func anArabicNameInAnEnglishReportStaysReadable() throws {
        try addSession(day(21), .completed)
        let profile = try #require(try SwiftDataProfileRepository(context: context).load())
        profile.name = "نور"
        let document = try pdf(try model().summary(), arabic: L10n.isArabic)
        #expect(text(document, 0).contains("نور"))
        let second = text(document, 1)
        if L10n.isArabic {
            #expect(second.contains("من ١ جلسة") && !second.contains("من ١ جلسات"))
        } else {
            #expect(second.contains("of 1 session") && !second.contains("of 1 sessions"))
        }
    }
    /// Search, copy and VoiceOver need the real words, not the parts of the letters. Also in two lines and beside numbers.
    @Test func arabicInThePDFIsRealText() throws {
        let sentence = "الجلسات المكتملة: ٣ من ٥. تتم المشاركة بقرار مقدم الرعاية"
        let data = UIGraphicsPDFRenderer(bounds: PDFReportRenderer.page).pdfData { context in
            context.beginPage()
            let style = NSMutableParagraphStyle()
            style.baseWritingDirection = .rightToLeft
            style.alignment = .right
            let text = NSAttributedString(string: sentence, attributes: [.font: UIFont.systemFont(ofSize: 12), .foregroundColor: UIColor.black, .paragraphStyle: style])
            ReadableArabic.draw(text, in: CGRect(x: 40, y: 40, width: 150, height: 60), context: context.cgContext)
        }
        let words = text(try #require(PDFDocument(data: data)), 0)
        for word in ["الجلسات", "المكتملة", "٣", "٥", "المشاركة", "بقرار", "مقدم", "الرعاية"] { #expect(words.contains(word), "\(word) in \(words)") }
        #expect(!ReadableArabic.isNeeded(for: "3 of 5 sessions") && ReadableArabic.isNeeded(for: "٣"))
    }
    @Test func aLongNameIsNotCut() throws {
        try insertExample()
        let profile = try #require(try SwiftDataProfileRepository(context: context).load())
        profile.name = "Abdulrahman Mohammed Abdullah Alexander Lastword"
        let page = text(try pdf(try model().summary()), 0)
        #expect(page.contains("Lastword") && page.contains("Wed 16 Dec, 7:50"))
    }
    @Test func gregorianDatesInBothLanguages() {
        let arabic = LoomiDates.report(isArabic: true, timeZone: calendar.timeZone)
        #expect(arabic.fullDay(now).contains("٢٠٢٦") && arabic.fullDay(now).contains("ديسمبر"))
        #expect(arabic.fileDay(now) == "2026-12-22")
        if L10n.isArabic {
            let actualPeriod = arabic.period(day(28, 11), day(2))
                .replacingOccurrences(of: "\u{200F}", with: "")
                .replacingOccurrences(of: "\u{2068}", with: "")
                .replacingOccurrences(of: "\u{2069}", with: "")
            #expect(actualPeriod == "٢٨ نوفمبر إلى ٢ ديسمبر ٢٠٢٦")
        } else {
            #expect(dates.period(day(28, 11), day(2)) == "28 November to 2 December 2026")
        }
        #expect(dates.period(day(2), day(2)) == "2 December 2026")
    }
    @Test func theFileHasNoNameAndIsDeleted() async throws {
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        try insertExample()
        let renderer = PDFReportRenderer(isArabic: false, timeZone: calendar.timeZone)
        let model = ReportViewModel(renderer: renderer)
        await model.create(try self.model().summary())
        guard case .ready(let url) = model.state else { Issue.record("no report"); return }
        #expect(url.lastPathComponent == "LOOMI-Report-2026-12-16-to-2026-12-22.pdf")
        #expect(FileManager.default.fileExists(atPath: url.path))
        model.panelOpened()
        model.close()
        #expect(FileManager.default.fileExists(atPath: url.path))      // sharing still needs it
        model.panelClosed()
        #expect(!FileManager.default.fileExists(atPath: url.path))
    }
    private actor FailingRenderer: ReportRenderer {
        struct Failure: Error {}
        func render(_ summary: ReportSummary) async throws -> URL { throw Failure() }
    }
    @Test func aFailedReportSaysSoAndLosesNothing() async throws {
        try insertExample()
        let history = try model(), model = ReportViewModel(renderer: FailingRenderer(), deleteFiles: {})
        await model.create(history.summary())
        #expect(model.failed && model.state == .creating && history.records.count == 5)
    }
    @Test func noReportWithoutSessions() async throws {
        let model = ReportViewModel(renderer: FailingRenderer(), deleteFiles: {})
        await model.create(try self.model().summary())
        #expect(model.state == .empty && !model.failed)
    }
}
#endif
