#if DEBUG
import Foundation
import SwiftData

/// Launch arguments of the UI tests. Not part of a release.
/// All of them are silent, see AudioOutput. `-loomiSilent YES` alone: the normal app and its own store, without any sound.
/// `-loomiMuted YES`, with the others: the real player and audio session at volume zero, for the test of the whole journey.
/// `-loomiVoice voice2`: the voice, with `-loomiName`.
/// `-loomiTest`: an empty store in memory. `-loomiStore name`: a test store on disk, to check what stays after the app is closed.
/// `-loomiName Noor`: setup is already done. With it: `-loomiAppearance light`, `-loomiForm feminine`, `-loomiCalm YES`, `-loomiNoActivities YES`.
/// `-loomiPIN 2580`: the caregiver PIN. `-loomiDevice confirmed|cancelled|notSetUp`: what the device lock answers.
/// `-loomiHistory YES`: the five example sessions of the V4.2 report, on the last seven days. `-loomiFeeling happy`: chosen today.
/// `-loomiReportFails YES`: the first report cannot be created. `-loomiReadFails YES`: at the first try, the saved settings cannot be read.
/// `-loomiStep 4`: also an open session at step 4, used just now. `-loomiSeconds 84`: its time left.
extension AppDependencies {
    static func testDependencies() throws -> AppDependencies? {
        let values = UserDefaults.standard
        let store = values.string(forKey: "loomiStore")
        guard store != nil || ProcessInfo.processInfo.arguments.contains("-loomiTest") else { return nil }
        let container = try store.map { try LoomiStore.onDisk(folder: .temporaryDirectory.appending(path: $0)) } ?? LoomiStore.inMemory()
        try fill(container.mainContext, values)
        let secrets = KeychainStore(service: "com.loomi.app.uitest." + (store ?? "memory"))
        let device = values.string(forKey: "loomiDevice")
        let auth = LocalCaregiverAuthService(secrets: secrets, deviceLock: {
            switch device {
            case "confirmed": .confirmed
            case "notSetUp": .notSetUp
            case "cancelled": .cancelled
            default: await LocalCaregiverAuthService.askDevice()
            }
        })
        if let pin = values.string(forKey: "loomiPIN"), !(store != nil && auth.hasPIN()) { try auth.install(PINHash(pin: pin)) }
        let reports: any ReportRenderer = values.bool(forKey: "loomiReportFails") ? FailsOnceRenderer() : PDFReportRenderer()
        // The introduction is remembered with a named store only. Without one every launch is a first launch.
        let suite = "com.loomi.app.uitest." + (store ?? "memory")
        if store == nil { UserDefaults.standard.removePersistentDomain(forName: suite) }
        if values.bool(forKey: "loomiReadFails"), !readHasFailed {
            readHasFailed = true
            return try AppDependencies(container: container, secrets: secrets, preferences: UnreadablePreferences(), auth: auth,
                                       defaults: UserDefaults(suiteName: suite) ?? .standard)
        }
        return try AppDependencies(container: container, secrets: secrets, auth: auth, reports: reports, defaults: UserDefaults(suiteName: suite) ?? .standard)
    }

    private static var readHasFailed = false

    private static func fill(_ context: ModelContext, _ values: UserDefaults) throws {
        let profiles = SwiftDataProfileRepository(context: context), preferences = SwiftDataPreferencesRepository(context: context)
        let activities = BundledActivityRepository(context: context), sessions = SwiftDataSessionRepository(context: context)
        guard let name = values.string(forKey: "loomiName"), try profiles.load() == nil else { return }
        try profiles.create(name: name, addressForm: AddressForm(rawValue: values.string(forKey: "loomiForm") ?? "") ?? .masculine,
                            voice: VoiceOption(rawValue: values.string(forKey: "loomiVoice") ?? "") ?? .voice1)
        let saved = try preferences.load()
        saved.setupCompleted = true
        saved.appearance = AppearanceOption(rawValue: values.string(forKey: "loomiAppearance") ?? "") ?? .dark
        saved.calmMode = values.bool(forKey: "loomiCalm")
        try activities.setting(for: "ADL01").isEnabled = !values.bool(forKey: "loomiNoActivities")
        try preferences.save()

        if let feeling = FeelingKind(rawValue: values.string(forKey: "loomiFeeling") ?? "") {
            try SwiftDataTodayFeelingRepository(context: context).choose(feeling, now: .now)
        }
        if values.bool(forKey: "loomiHistory") { try SampleSessions.insert(into: context, steps: activities.steps(for: "ADL01").map(\.stepID)) }

        let number = values.integer(forKey: "loomiStep")
        guard number > 0 else { return }
        let steps = try activities.steps(for: "ADL01")
        let session = try sessions.start(activityID: "ADL01", firstStepID: steps[0].stepID, timerSeconds: 120)
        let seconds = values.object(forKey: "loomiSeconds") == nil ? 120 : values.integer(forKey: "loomiSeconds")
        for step in steps.prefix(number - 1) {
            try sessions.move(session, to: steps[number - 1].stepID, marking: step.stepID, status: .interrupted, remainingSeconds: seconds)
        }
    }
}

/// The numbers of the V4.2 report design: 3, 10, 10, 6 and 10 marks, 4 help requests, 6 replays. For tests only.
enum SampleSessions {
    static func insert(into context: ModelContext, steps: [String], now: Date = .now, calendar: Calendar = LoomiDates.onScreen.calendar) throws {
        let plan: [(daysAgo: Int, hour: Int, minute: Int, marks: Int, help: [Int], replays: [Int])] = [
            (6, 7, 50, 3, [2, 4], [4]), (4, 20, 5, 10, [], [5, 6]), (2, 7, 45, 10, [4], []), (1, 20, 10, 6, [7], [6, 7]), (0, 7, 40, 10, [], [3])]
        for day in plan {
            let start = calendar.date(byAdding: .day, value: -day.daysAgo, to: calendar.startOfDay(for: now)) ?? now
            let began = min(start.addingTimeInterval(TimeInterval(day.hour * 3600 + day.minute * 60)), now)
            let session = ActivitySession(activityID: "ADL01", firstStepID: steps[0], timerSeconds: 120, now: began)
            session.completions = steps.prefix(day.marks).map { StepCompletionRecord(stepID: $0, markedAt: began) }
            session.assistanceRequests = day.help.map { AssistanceRequest(stepID: steps[$0 - 1], requestedAt: began) }
            session.replays = day.replays.map { InstructionReplay(stepID: steps[$0 - 1], replayedAt: began) }
            session.status = day.marks == steps.count ? .completed : .stopped
            session.endedAt = began.addingTimeInterval(300)
            context.insert(session)
        }
        try context.save()
    }
}

@MainActor private final class UnreadablePreferences: PreferencesRepository {
    func load() throws -> CaregiverPreferences { throw CocoaError(.fileReadUnknown) }
    func save() throws { throw CocoaError(.fileWriteUnknown) }
}

private actor FailsOnceRenderer: ReportRenderer {
    struct Failure: Error {}
    private var hasFailed = false
    func render(_ summary: ReportSummary) async throws -> URL {
        guard hasFailed else { hasFailed = true; throw Failure() }
        return try await PDFReportRenderer().render(summary)
    }
}
#endif
