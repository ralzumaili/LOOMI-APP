import Foundation
import SwiftData
import Testing
@testable import LOOMI

/// A store that cannot be read is not a new start: the PIN, the profile and the sessions stay as they are.
@MainActor @Suite struct LaunchReadTests {
    let container: ModelContainer
    let secrets = FakeSecrets(), defaults = TestDefaults.fresh()
    init() throws { container = try LoomiStore.inMemory() }

    /// A finished setup with an open session.
    private func finishSetup() async throws {
        let context = container.mainContext
        try await LocalCaregiverAuthService(secrets: secrets, rounds: 1_000).setPIN("2580")
        try SwiftDataProfileRepository(context: context).create(name: "Test", addressForm: .feminine, voice: .voice2)
        let preferences = SwiftDataPreferencesRepository(context: context)
        try preferences.load().setupCompleted = true
        try preferences.save()
        _ = try SwiftDataSessionRepository(context: context).start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
    }

    @Test func aFailedReadKeepsEverythingAndASecondTryWorks() async throws {
        try await finishSetup()
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        let context = container.mainContext, before = secrets.everything
        let profiles = UnreadableProfiles(context), preferences = UnreadablePreferences(context)
        func launch() throws -> AppDependencies {
            try AppDependencies(container: container, secrets: secrets, profiles: profiles, preferences: preferences, defaults: defaults)
        }
        for _ in 1...3 {
            (profiles.fails, preferences.fails) = (true, false)
            #expect(throws: UnreadableProfiles.Failure.self) { try launch() }
            (profiles.fails, preferences.fails) = (false, true)
            #expect(throws: UnreadablePreferences.Failure.self) { try launch() }
            #expect(secrets.everything == before, "the PIN is untouched")
        }
        preferences.fails = false
        let app = try launch()
        #expect(app.router.phase == .main && secrets.everything == before)
        #expect(try await app.auth.check("2580") == .correct)
        let profile = try #require(try app.profiles.load())
        #expect(profile.name == "Test" && profile.addressForm == .feminine && profile.voice == .voice2)
        #expect(try app.sessions.openSessions().count == 1)
    }
    @Test func aFirstInstallStartsWithTheIntroduction() async throws {
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        let app = try AppDependencies(container: container, secrets: secrets, defaults: defaults)
        #expect(app.router.phase == .introduction && secrets.isEmpty)
    }
    /// Setup saves the PIN first, then the profile, then "finished". If it ended between the last two, setup begins again.
    @Test func anUnfinishedSetupWithAProfileStartsAgain() async throws {
        try await finishSetup()
        try SwiftDataPreferencesRepository(context: container.mainContext).load().setupCompleted = false
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        let app = try AppDependencies(container: container, secrets: secrets, defaults: defaults)
        #expect(app.router.phase != .main && secrets.isEmpty)
    }
    /// The old PIN still counts if the new one could not be written, or only a part of it.
    @Test(arguments: ["caregiver.pin", "caregiver.tries"]) func aHalfSavedNewPINKeepsTheOldOne(account: String) async throws {
        let auth = LocalCaregiverAuthService(secrets: secrets, rounds: 1_000)
        try await auth.setPIN("2580")
        secrets.failWrites(to: account)
        await #expect(throws: FakeSecrets.Failure.self) { try await auth.setPIN("9999") }
        secrets.failWrites(to: "nothing")
        #expect(try await auth.check("2580") == .correct)
    }
    @Test func historySaysWhenItCannotBeRead() throws {
        let context = container.mainContext
        let profiles = UnreadableProfiles(context)
        let model = HistoryViewModel(reader: HistoryReader(sessions: SwiftDataSessionRepository(context: context), activities: BundledActivityRepository(context: context)),
                                     feelings: SwiftDataTodayFeelingRepository(context: context), profiles: profiles, board: try .load())
        profiles.fails = true
        model.load()
        #expect(model.readingFailed && model.today == nil)
        profiles.fails = false
        model.load()
        #expect(!model.readingFailed)
    }
}

/// "I want to stop" when the store cannot be written.
@MainActor @Suite struct StopTests {
    let container: ModelContainer
    let clock = Clock(), saving = SaveSwitch(), defaults = TestDefaults.fresh()
    init() throws { container = try LoomiStore.inMemory() }

    private func repository(waits: [Duration] = []) -> SwiftDataSessionRepository {
        SwiftDataSessionRepository(context: container.mainContext, now: { [clock] in clock.now }, stops: StopRecord(defaults: defaults),
                                   retryWaits: waits, save: { [saving] in try saving.save($0) })
    }
    private func start(_ sessions: SwiftDataSessionRepository) throws -> ActivitySession {
        try sessions.start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
    }

    @Test func aWorkingStopIsSavedAtOnce() throws {
        let sessions = repository(), session = try start(sessions)
        #expect(sessions.stop(session.id, at: clock.now) && sessions.retry == nil)
        #expect(session.status == .stopped && session.endedAt == clock.now && StopRecord(defaults: defaults).dates.isEmpty)
        clock.now += 60
        #expect(sessions.stop(session.id, at: clock.now), "a closed session stays as it is")
        #expect(session.endedAt == clock.now - 60)
    }
    @Test func anUnsavedStopIsNeverOfferedAgain() throws {
        let sessions = repository(), session = try start(sessions), stopped = clock.now
        saving.fails = true
        #expect(!sessions.stop(session.id, at: stopped))
        #expect(session.status == .active && session.endedAt == nil, "the store still has the old state")
        let home = HomeViewModel(profiles: SwiftDataProfileRepository(context: container.mainContext), activities: BundledActivityRepository(context: container.mainContext),
                                 sessions: sessions, audio: nil, now: { [clock] in clock.now })
        home.load()
        #expect(home.card == .start(activityID: "ADL01"))
        try sessions.update(session, status: .active, remainingSeconds: 5)      // nothing can bring it back
        try sessions.addReplay(stepID: "ADL01_S01", in: session)
        #expect(session.timerRemainingSeconds == 120 && session.replays.isEmpty)

        // The app is closed and opened again, and the store works again.
        let later = repository()
        #expect(try later.openSessions().isEmpty)
        clock.now += 600
        saving.fails = false
        try later.closeExpired(now: clock.now)
        #expect(session.status == .stopped && session.endedAt == stopped, "with the time of the tap")
        #expect(StopRecord(defaults: defaults).dates.isEmpty)
        #expect(try later.closedSessions(from: stopped, to: clock.now).count == 1, "and it is in the history")
    }
    @Test func itIsTriedAgainAFewTimesAndNotForever() async throws {
        let sessions = repository(waits: [.milliseconds(1), .milliseconds(1), .milliseconds(1)]), session = try start(sessions)
        saving.fails = true
        let before = saving.tries
        sessions.stop(session.id, at: clock.now)
        await sessions.retry?.value
        #expect(saving.tries == before + 4 && sessions.retry == nil, "at once and three more times")
        sessions.stop(session.id, at: clock.now)
        saving.fails = false
        await sessions.retry?.value
        #expect(session.status == .stopped && StopRecord(defaults: defaults).dates.isEmpty)
        #expect(SwiftDataSessionRepository.retryWaits.count == 3)
    }
    @Test func aNewSessionClosesTheOldOneWithTheTimeOfTheStop() throws {
        let sessions = repository(), old = try start(sessions), stopped = clock.now + 30
        clock.now = stopped
        saving.fails = true
        sessions.stop(old.id, at: stopped)
        #expect(throws: SaveSwitch.Failure.self) { try start(sessions) }
        saving.fails = false
        clock.now += 60
        let new = try start(sessions)
        #expect(old.status == .stopped && old.endedAt == stopped)
        #expect(try sessions.openSessions().map(\.id) == [new.id])
    }
    @Test func aStopOfASessionThatIsGoneIsForgotten() throws {
        let sessions = repository()
        #expect(sessions.stop(UUID(), at: clock.now) && StopRecord(defaults: defaults).dates.isEmpty)
    }
}
