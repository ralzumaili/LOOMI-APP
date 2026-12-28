import Foundation
import SwiftData
import Testing
@testable import LOOMI

@MainActor @Suite struct SetupTests {
    let container: ModelContainer
    let secrets = FakeSecrets()
    private final class Flag { var value = false }
    private let finished = Flag()
    init() throws { container = try LoomiStore.inMemory() }

    private func auth() -> LocalCaregiverAuthService { LocalCaregiverAuthService(secrets: secrets, rounds: 1_000) }
    private func model(profiles: (any ProfileRepository)? = nil) -> OnboardingViewModel {
        OnboardingViewModel(profiles: profiles ?? SwiftDataProfileRepository(context: container.mainContext),
                            preferences: SwiftDataPreferencesRepository(context: container.mainContext),
                            auth: auth(), audio: nil, finished: { [finished] in finished.value = true })
    }
    private func fillIn(_ model: OnboardingViewModel) {
        model.start()
        model.name = "  Test  "
        model.next(from: .name)
        model.addressForm = .feminine
        model.next(from: .address)
        model.choose(.voice1)
        model.next(from: .voice)
        model.firstPIN = "2580"
    }
    private func savedProfiles() throws -> Int { try container.mainContext.fetchCount(FetchDescriptor<BeneficiaryProfile>()) }

    @Test func nextWaitsForAnAnswerAndNothingIsChosenAtFirst() {
        let model = model()
        model.start()
        model.name = "   "
        model.next(from: .name)
        #expect(model.path == [.name] && model.addressForm == nil && model.voice == nil)
        model.name = "Test"
        model.next(from: .name)
        model.next(from: .address)
        #expect(model.path == [.name, .address])
    }
    @Test func matchingPINsSaveEverything() async throws {
        let model = model()
        fillIn(model)
        #expect(model.path.last == .confirmPIN)
        #expect(try savedProfiles() == 0 && secrets.isEmpty)
        model.secondPIN = "2580"
        await model.secondPINChanged()
        let profile = try #require(try SwiftDataProfileRepository(context: container.mainContext).load())
        #expect(profile.name == "Test" && profile.addressForm == .feminine && profile.voice == .voice1)
        #expect(try SwiftDataPreferencesRepository(context: container.mainContext).load().setupCompleted)
        #expect(finished.value && auth().hasPIN() && model.firstPIN.isEmpty)
    }
    @Test func differentPINsStayOnTheSameScreen() async throws {
        let model = model()
        fillIn(model)
        model.secondPIN = "2581"
        await model.secondPINChanged()
        #expect(model.pinsDiffer && model.secondPIN.isEmpty && model.path.last == .confirmPIN && !finished.value)
        #expect(try savedProfiles() == 0 && secrets.isEmpty)
        model.secondPIN = "2"
        await model.secondPINChanged()
        #expect(!model.pinsDiffer)
    }
    /// The keypad: only digits, never more than four, delete takes one away, and quick keys all count.
    @Test func theKeypadCreatesAndConfirmsThePIN() async throws {
        let model = model()
        fillIn(model)
        model.back()
        for digit in [1, 2, 3] { model.press(.digit(digit), on: .createPIN) }
        #expect(model.firstPIN == "123" && model.path.last == .createPIN)
        model.press(.delete, on: .createPIN)
        model.press(.digit(0), on: .createPIN)
        model.press(.digit(9), on: .createPIN)
        #expect(model.firstPIN == "1209" && model.path.last == .confirmPIN)
        model.press(.digit(9), on: .createPIN)
        #expect(model.firstPIN == "1209" && model.secondPIN.isEmpty, "a double tap stays on its page")
        for digit in [1, 2, 0, 8] { model.press(.digit(digit), on: .confirmPIN) }
        await model.secondPINChanged()
        #expect(model.pinsDiffer && model.secondPIN.isEmpty && secrets.isEmpty)
        model.press(.delete, on: .confirmPIN)
        for digit in [1, 2, 0, 9, 7] { model.press(.digit(digit), on: .confirmPIN) }
        #expect(model.secondPIN == "1209")
        await model.secondPINChanged()
        #expect(finished.value && auth().hasPIN())
        #expect(!String(decoding: secrets.everything, as: UTF8.self).contains("1209"), "only the hash is saved")
    }
    @Test func backKeepsTheChoicesButNotThePIN() {
        let model = model()
        fillIn(model)
        model.back()
        #expect(model.path.last == .createPIN && model.firstPIN.isEmpty)
        model.back()
        #expect(model.path.last == .voice && model.voice == .voice1 && model.addressForm == .feminine)
    }
    @Test func aFailedSaveLeavesNoPINBehind() async throws {
        let model = model(profiles: FailingProfiles())
        fillIn(model)
        model.secondPIN = "2580"
        await model.secondPINChanged()
        #expect(model.savingFailed && secrets.isEmpty && !finished.value)
        #expect(try !SwiftDataPreferencesRepository(context: container.mainContext).load().setupCompleted)
    }
    @Test func aSetupThatNeverFinishedStartsAgainWithoutTheOldPIN() async throws {
        try await auth().setPIN("2580")
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        let app = try AppDependencies(container: container, secrets: secrets, defaults: TestDefaults.fresh())
        #expect(app.router.phase == .introduction && secrets.isEmpty)
        #expect(app.appearance.option == .dark)
    }
}

@MainActor @Suite struct HomeTests {
    let container: ModelContainer
    let clock = Clock(), audio = FakeHomeAudio()
    let activities: BundledActivityRepository, sessions: SwiftDataSessionRepository
    init() throws {
        container = try LoomiStore.inMemory()
        activities = BundledActivityRepository(context: container.mainContext)
        sessions = SwiftDataSessionRepository(context: container.mainContext, now: { [clock] in clock.now })
        try SwiftDataProfileRepository(context: container.mainContext).create(name: "نور", addressForm: .masculine, voice: .voice1)
    }
    private func model() -> HomeViewModel {
        HomeViewModel(profiles: SwiftDataProfileRepository(context: container.mainContext), activities: activities, sessions: sessions,
                      audio: audio, now: { [clock] in clock.now })
    }

    @Test func startsTheFirstActivityAndGreetsOnce() async {
        let model = model()
        model.load()
        #expect(model.name == "نور" && model.card == .start(activityID: "ADL01"))
        await model.speak()
        await model.speak()
        #expect(audio.rows.count == 1 && audio.rows.first?.first?.hasPrefix("home_greeting_") == true)
    }
    @Test func continuesARecentSessionAndClosesAnOldOne() throws {
        let session = try sessions.start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
        session.currentStepID = try activities.steps(for: "ADL01")[3].stepID
        let model = model()
        model.load()
        #expect(model.card == .resume(sessionID: session.id, step: 4))
        clock.now += 4 * 3600
        model.load()
        #expect(model.card == .start(activityID: "ADL01") && session.status == .stopped)
    }
    @Test func theCardStartsASessionAndThenContinuesIt() throws {
        let model = model()
        model.load()
        let id = try #require(model.sessionForCard())
        let session = try #require(try sessions.openSessions().first)
        #expect(session.id == id && session.currentStepID == "ADL01_S01" && session.timerRemainingSeconds == 120)
        #expect(model.sessionForCard() == id)
        try sessions.update(session, status: .stopped, remainingSeconds: nil)
        #expect(model.sessionForCard() != id)
    }
    @Test func aHiddenActivityStartsNothing() throws {
        let model = model()
        model.load()
        try activities.setting(for: "ADL01").isEnabled = false      // hidden after Home was drawn
        #expect(model.sessionForCard() == nil)
        #expect(try sessions.openSessions().isEmpty)
    }
    @Test func emptyStateWhenTheOnlyActivityIsHidden() async throws {
        try activities.setting(for: "ADL01").isEnabled = false
        let model = model()
        model.load()
        #expect(model.card == .empty)
        await model.speak()
        #expect(audio.rows.first?.last == "home_empty")
    }
}

@Suite struct TextTests {
    /// The approved words of the first PIN screen in setup, letter by letter.
    @Test(arguments: [
        ("ar", "أنشئ رقمًا سريًا", "اختر رقمًا سريًا مكوّنًا من أربعة أرقام.", "هذا الرقم مخصّص للأهل ومقدّمي الرعاية، لحماية الإعدادات من التغيير عن طريق الخطأ. احفظه، فستحتاج إليه للدخول إلى الإعدادات لاحقًا."),
        ("en", "Create a PIN", "Choose a four-digit PIN.", "This PIN is for parents and caregivers. It protects the settings from accidental changes. Remember it so you can access the settings later.")])
    func wordsOfTheNewPIN(language: String, title: String, note: String, helper: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        for (key, words) in [("title", title), ("note", note), ("helper", helper)] {
            #expect(bundle.localizedString(forKey: "onboarding.pin.create.\(key)", value: nil, table: nil) == words)
        }
    }
    /// Every key written in the code of this stage has an Arabic and an English text.
    @Test(arguments: ["ar", "en"]) func keysHaveTexts(language: String) throws {
        let path = try #require(Bundle.main.path(forResource: language, ofType: "lproj"))
        let bundle = try #require(Bundle(path: path))
        let keys = ["onboarding.start.title", "onboarding.start.text", "onboarding.start.button", "introduction.skip", "introduction.progress",
                    "onboarding.welcome.title", "onboarding.welcome.tagline", "onboarding.welcome.note", "onboarding.welcome.start", "onboarding.progress",
                    "onboarding.name.title", "onboarding.name.placeholder", "onboarding.name.note", "onboarding.address.title", "onboarding.address.note",
                    "onboarding.address.example.masculine", "onboarding.address.example.feminine", "address.masculine", "address.feminine",
                    "onboarding.voice.title", "onboarding.voice.note", "voice.one", "voice.two", "a11y.voice.preview", "voice.arabic_only.note", "profile.voice.note",
                    "onboarding.pin.create.title", "onboarding.pin.create.note", "onboarding.pin.create.helper", "onboarding.pin.confirm.title", "onboarding.pin.confirm.note", "pin.mismatch",
                    "pin.recovery.reason", "a11y.pin.entered", "a11y.pin.delete", "a11y.back", "a11y.settings", "a11y.settings.hint", "a11y.loomi", "a11y.loomi.hint",
                    "a11y.loomi.waving", "a11y.activities.continue", "home.greeting", "home.daily_activities", "home.empty.title", "home.empty.message",
                    "step.progress", "a11y.step.progress", "a11y.pause", "a11y.resume", "a11y.replay", "a11y.timer.hide", "a11y.timer.show", "a11y.timer.finished",
                    "completion.adl01.message", "common.done", "common.next", "common.home", "common.try_again", "report.error.note",
                    "aac.group.need", "aac.group.feel", "aac.home.question.masculine", "aac.home.question.feminine", "aac.waiting", "aac.continue", "a11y.speak_again"]
            + IntroductionPage.all.flatMap { [$0.titleKey, $0.textKey] + [$0.noteKey].compactMap { $0 } }
            + (try AACBoard.load().items.flatMap { [$0.tileKey.masculine, $0.tileKey.feminine, $0.phraseKey.masculine, $0.phraseKey.feminine] })
        for key in keys { #expect(bundle.localizedString(forKey: key, value: "MISSING", table: nil) != "MISSING", "\(key)") }
    }
}
