import Foundation
import SwiftData
@testable import LOOMI

/// A Keychain in memory. Unit tests never touch the real one.
final class FakeSecrets: SecretStore, @unchecked Sendable {
    struct Failure: Error {}
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    private var failsToWrite = false, failingAccount: String?
    var isEmpty: Bool { lock.withLock { items.isEmpty } }
    var everything: Data { lock.withLock { items.values.reduce(Data(), +) } }
    /// One account, or all of them.
    func failWrites(to account: String? = nil) { lock.withLock { failsToWrite = true; failingAccount = account } }
    func read(_ account: String) throws -> Data? { lock.withLock { items[account] } }
    func write(_ data: Data, to account: String) throws {
        try lock.withLock { if failsToWrite, failingAccount == nil || failingAccount == account { throw Failure() }; items[account] = data }
    }
    func delete(_ account: String) throws { lock.withLock { items[account] = nil } }
}

/// Making AppDependencies clears the report folder, as at launch. A test that needs a report file must not run at that moment.
@MainActor enum ReportFolder {
    private static var isTaken = false
    static func take() async { while isTaken { try? await Task.sleep(for: .milliseconds(5)) }; isTaken = true }
    static func giveBack() { isTaken = false }
}

final class Clock { var now = Date(timeIntervalSince1970: 1_798_000_000) }

@MainActor final class FailingProfiles: ProfileRepository {
    struct Failure: Error {}
    func load() throws -> BeneficiaryProfile? { nil }
    func create(name: String, addressForm: AddressForm, voice: VoiceOption) throws { throw Failure() }
    func save() throws {}
}

@MainActor final class FakeHomeAudio: LineAudio {
    var rows: [[String]] = [], purposes: [AudioPurpose] = []
    func play(inOrder lines: [SpokenLine]) async { rows.append(lines.map(\.lineID)); purposes += lines.map(\.purpose) }
    func stop() {}
}

@MainActor final class BreakableFeelings: TodayFeelingRepository {
    struct Failure: Error {}
    let real: SwiftDataTodayFeelingRepository
    var fails = false
    init(_ real: SwiftDataTodayFeelingRepository) { self.real = real }
    func current(now: Date) throws -> TodayFeeling? { try real.current(now: now) }
    func choose(_ feeling: FeelingKind, now: Date) throws { if fails { throw Failure() }; try real.choose(feeling, now: now) }
}

/// Lines end at once, or wait until `endLine()` when `holds` is true.
@MainActor final class FakeActivityAudio: ActivityAudio {
    var onInterruption: (() -> Void)?
    var onHeadphonesRemoved: (() -> Void)?
    var rows: [[String]] = [], purposes: [AudioPurpose] = [], completions: [String?] = [], buttonSounds = 0
    var holds = false
    private var waiting: CheckedContinuation<Void, Never>?
    func play(inOrder lines: [SpokenLine]) async {
        stop()
        rows.append(lines.map(\.lineID))
        purposes += lines.map(\.purpose)
        if holds { await withCheckedContinuation { waiting = $0 } }
    }
    func playCompletion(lineID: String?) async { completions.append(lineID) }
    func playButtonSound() { buttonSounds += 1 }
    func stop() { waiting?.resume(); waiting = nil }
}

/// The real repository with a switch that makes saving fail.
@MainActor final class BreakableSessions: SessionRepository {
    struct Failure: Error {}
    let real: SwiftDataSessionRepository
    var fails = false
    init(_ real: SwiftDataSessionRepository) { self.real = real }
    private func check() throws { if fails { throw Failure() } }
    func openSessions() throws -> [ActivitySession] { try real.openSessions() }
    func start(activityID: String, firstStepID: String, timerSeconds: Int) throws -> ActivitySession {
        try check(); return try real.start(activityID: activityID, firstStepID: firstStepID, timerSeconds: timerSeconds)
    }
    func move(_ session: ActivitySession, to stepID: String, marking marked: String?, status: SessionStatus, remainingSeconds: Int) throws {
        try check(); try real.move(session, to: stepID, marking: marked, status: status, remainingSeconds: remainingSeconds)
    }
    func setTimerHidden(_ isHidden: Bool, in session: ActivitySession) throws { try check(); try real.setTimerHidden(isHidden, in: session) }
    func addReplay(stepID: String, in session: ActivitySession) throws { try check(); try real.addReplay(stepID: stepID, in: session) }
    func addAssistanceRequest(stepID: String, in session: ActivitySession) throws { try check(); try real.addAssistanceRequest(stepID: stepID, in: session) }
    func update(_ session: ActivitySession, status: SessionStatus, remainingSeconds: Int?) throws {
        try check(); try real.update(session, status: status, remainingSeconds: remainingSeconds)
    }
    @discardableResult func stop(_ id: UUID, at date: Date) -> Bool { real.stop(id, at: date) }
    func closeExpired(now: Date) throws { try real.closeExpired(now: now) }
    func closedSessions(from: Date, to: Date) throws -> [ActivitySession] { try real.closedSessions(from: from, to: to) }
}

/// Settings of the system that belong to one test only.
enum TestDefaults {
    static func fresh() -> UserDefaults { UserDefaults(suiteName: "loomi.test." + UUID().uuidString)! }
}

/// Lets a store fail in the moment of saving, with the same rollback as the real one.
@MainActor final class SaveSwitch {
    struct Failure: Error {}
    var fails = false
    private(set) var tries = 0
    func save(_ context: ModelContext) throws {
        tries += 1
        if fails { context.rollback(); throw Failure() }
        try context.saveOrRollBack()
    }
}

/// The real repositories with a switch that makes reading fail.
@MainActor final class UnreadableProfiles: ProfileRepository {
    struct Failure: Error {}
    let real: SwiftDataProfileRepository
    var fails = false
    init(_ context: ModelContext) { real = SwiftDataProfileRepository(context: context) }
    func load() throws -> BeneficiaryProfile? { if fails { throw Failure() }; return try real.load() }
    func create(name: String, addressForm: AddressForm, voice: VoiceOption) throws { try real.create(name: name, addressForm: addressForm, voice: voice) }
    func save() throws { try real.save() }
}
@MainActor final class UnreadablePreferences: PreferencesRepository {
    struct Failure: Error {}
    let real: SwiftDataPreferencesRepository
    var fails = false
    init(_ context: ModelContext) { real = SwiftDataPreferencesRepository(context: context) }
    func load() throws -> CaregiverPreferences { if fails { throw Failure() }; return try real.load() }
    func save() throws { try real.save() }
}
