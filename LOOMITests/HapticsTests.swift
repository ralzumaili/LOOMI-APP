import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import LOOMI

/// What is asked for, not what a hand feels: that needs a real iPhone. Nothing vibrates here, there is no view.
@MainActor @Suite struct HapticsTests {
    let container: ModelContainer, haptics: LoomiHaptics, preferences: SwiftDataPreferencesRepository
    init() throws {
        container = try LoomiStore.inMemory()
        let preferences = SwiftDataPreferencesRepository(context: container.mainContext)
        self.preferences = preferences
        haptics = LoomiHaptics { (try? preferences.load()).map(LoomiHaptics.isAllowed) ?? false }
    }
    private var number: Int { haptics.last?.number ?? 0 }

    @Test func everyMomentHasItsNativeFeedback() {
        #expect(HapticKind.step.feedback == .impact(weight: .light) && HapticKind.completed.feedback == .success)
        #expect(HapticKind.selection.feedback == .selection)
        #expect(HapticKind.gentleError.feedback == .impact(flexibility: .soft, intensity: 0.6) && HapticKind.gentleError.feedback != .error)
    }
    @Test func theSettingAndCalmModeDecide() throws {
        let saved = try preferences.load()
        haptics.play(.selection)
        haptics.play(.selection)
        #expect(haptics.last == .init(kind: .selection, number: 2), "two equal moments are two events")
        saved.calmMode = true
        haptics.play(.completed)
        saved.calmMode = false; saved.vibration = false
        haptics.play(.gentleError)
        #expect(number == 2)
        saved.vibration = true
        haptics.play(.step)
        #expect(haptics.last == .init(kind: .step, number: 3), "a changed setting counts at once")
    }
    @Test func anAutomatedLaunchNeverVibrates() async throws {
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        for output in [AudioOutput.silent, .muted, .device] {
            let app = try AppDependencies(container: container, secrets: FakeSecrets(), audioOutput: output, defaults: TestDefaults.fresh())
            app.haptics.play(.completed)
            #expect((app.haptics.last != nil) == (output == .device))
        }
    }
    @Test func aPictureIsFeltOnceAndAQuickSecondTapIsNot() throws {
        let context = container.mainContext, router = AppRouter(phase: .main)
        let session = try SwiftDataSessionRepository(context: context).start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
        func board(_ place: AACContext) throws -> BoardViewModel {
            router.path = place == .home ? [.homeFeelings] : [.activity(sessionID: session.id), place.boardRoute]
            return BoardViewModel(context: place, board: try .load(), profiles: SwiftDataProfileRepository(context: context),
                                  activities: BundledActivityRepository(context: context), sessions: SwiftDataSessionRepository(context: context),
                                  feelings: SwiftDataTodayFeelingRepository(context: context), audio: FakeHomeAudio(), haptics: haptics, router: router)
        }
        let step = try board(.activity(sessionID: session.id)), picture = try #require(step.pictures.first)
        step.choose(picture)
        step.choose(picture)
        #expect(haptics.last == .init(kind: .selection, number: 1) && router.path.count == 3)
        let home = try board(.home)
        home.choose(try #require(home.pictures.first))
        #expect(haptics.last == .init(kind: .selection, number: 2))
        let stop = try board(.activity(sessionID: session.id))
        stop.stopActivity()
        stop.stopActivity()
        #expect(haptics.last == .init(kind: .selection, number: 3))
    }
    @Test func aVoiceIsFeltWhenItChanges() throws {
        let profiles = SwiftDataProfileRepository(context: container.mainContext)
        let setup = OnboardingViewModel(profiles: profiles, preferences: preferences, auth: LocalCaregiverAuthService(secrets: FakeSecrets()),
                                        audio: nil, haptics: haptics, finished: {})
        setup.choose(.voice1)
        setup.choose(.voice1)
        setup.preview(.voice2)
        #expect(haptics.last == .init(kind: .selection, number: 1), "listening is not choosing")
        try profiles.create(name: "Test", addressForm: .feminine, voice: .voice1)
        let profile = ProfileViewModel(profiles: profiles, audio: nil, haptics: haptics)
        profile.choose(.voice1)
        #expect(number == 1)
        profile.choose(.voice2)
        #expect(number == 2)
    }
    @Test func aWrongPINIsFeltAndARightOneIsNot() async throws {
        let auth = LocalCaregiverAuthService(secrets: FakeSecrets(), rounds: 1_000)
        try await auth.setPIN("2580")
        let model = CaregiverViewModel(auth: auth, haptics: haptics, close: {})
        model.start()
        func type(_ pin: String) async {
            for digit in pin.compactMap(\.wholeNumberValue) { model.press(.digit(digit), on: .enter) }
            await model.pinChanged()
        }
        for count in 1...5 {
            await type("0000")
            #expect(haptics.last == .init(kind: .gentleError, number: count))
        }
        #expect(model.screen == .locked)
        await type("0000")
        #expect(number == 5, "the keypad is closed now")
        let again = LocalCaregiverAuthService(secrets: FakeSecrets(), rounds: 1_000)
        try await again.setPIN("2580")
        let right = CaregiverViewModel(auth: again, haptics: haptics, close: {})
        right.start()
        for digit in [2, 5, 8, 0] { right.press(.digit(digit), on: .enter) }
        await right.pinChanged()
        #expect(right.screen == nil && number == 5)
    }
}
