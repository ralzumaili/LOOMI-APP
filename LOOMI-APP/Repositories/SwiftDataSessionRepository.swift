import Foundation
import OSLog
import SwiftData

@MainActor final class SwiftDataSessionRepository: SessionRepository {
    /// The waits between the tries to save a stop. After the last one it is tried again whenever sessions are read, and at the next launch.
    static let retryWaits: [Duration] = [.seconds(1), .seconds(5), .seconds(20)]

    private let context: ModelContext
    private let now: () -> Date
    private let saveContext: (ModelContext) throws -> Void
    private let retryWaits: [Duration]
    /// Sessions the person has stopped whose stop is not in the store yet.
    private var stops: StopRecord
    private(set) var retry: Task<Void, Never>?

    init(context: ModelContext, now: @escaping () -> Date = { .now }, stops: StopRecord = StopRecord(defaults: nil),
         retryWaits: [Duration] = SwiftDataSessionRepository.retryWaits,
         save: @escaping (ModelContext) throws -> Void = { try $0.saveOrRollBack() }) {
        self.context = context
        self.now = now
        self.stops = stops
        self.retryWaits = retryWaits
        saveContext = save
    }

    /// Without a session that was stopped, also if that could not be saved yet.
    func openSessions() throws -> [ActivitySession] {
        try all().filter(isOpen)
    }

    /// One open session per activity. Another open one is closed as stopped.
    func start(activityID: String, firstStepID: String, timerSeconds: Int) throws -> ActivitySession {
        saveStops()
        for old in try all() where old.activityID == activityID && old.status.isOpen { close(old, at: stops.dates[old.id] ?? old.lastActivityAt) }
        let session = ActivitySession(activityID: activityID, firstStepID: firstStepID, timerSeconds: timerSeconds, now: now())
        context.insert(session)
        try save()
        return session
    }

    func move(_ session: ActivitySession, to stepID: String, marking marked: String?, status: SessionStatus, remainingSeconds: Int) throws {
        guard isOpen(session) else { return }
        if let marked, !session.completions.contains(where: { $0.stepID == marked }) {
            session.completions.append(StepCompletionRecord(stepID: marked, markedAt: now()))
        }
        session.currentStepID = stepID
        try update(session, status: status, remainingSeconds: remainingSeconds)
    }

    func setTimerHidden(_ isHidden: Bool, in session: ActivitySession) throws {
        guard isOpen(session) else { return }
        session.timerHiddenByPerson = isHidden
        try touch(session)
    }

    func addReplay(stepID: String, in session: ActivitySession) throws {
        guard isOpen(session) else { return }
        session.replays.append(InstructionReplay(stepID: stepID, replayedAt: now()))
        try touch(session)
    }

    func addAssistanceRequest(stepID: String, in session: ActivitySession) throws {
        guard isOpen(session) else { return }
        session.assistanceRequests.append(AssistanceRequest(stepID: stepID, requestedAt: now()))
        try touch(session)
    }

    /// A closed session stays as it is.
    func update(_ session: ActivitySession, status: SessionStatus, remainingSeconds: Int?) throws {
        guard isOpen(session) else { return }
        session.status = status
        if let remainingSeconds { session.timerRemainingSeconds = max(0, remainingSeconds) }
        if !status.isOpen { session.endedAt = now() }
        try touch(session)
    }

    @discardableResult func stop(_ id: UUID, at date: Date) -> Bool {
        stops.dates[id] = stops.dates[id] ?? date       // written down first, so it also counts if the app is closed now
        if saveStops() { return true }
        if retry == nil {
            retry = Task { [weak self, retryWaits] in
                for wait in retryWaits {
                    try? await Task.sleep(for: wait)
                    if self?.saveStops() != false { break }
                }
                self?.retry = nil
            }
        }
        return false
    }

    /// Tries once to save every stop that is still waiting. True if none is left.
    @discardableResult private func saveStops() -> Bool {
        guard !stops.dates.isEmpty else { return true }
        do {
            let waiting = stops.dates
            for session in try all() where session.status.isOpen {
                if let date = waiting[session.id] { close(session, at: date) }
            }
            if context.hasChanges { try save() }
            stops.dates = [:]       // a session that is not in the store any more needs no stop
            return true
        } catch {
            Logger.sessions.error("A stopped session could not be saved yet")
            return false
        }
    }

    func closeExpired(now: Date) throws {
        saveStops()
        for session in try openSessions() where now.timeIntervalSince(session.lastActivityAt) >= ActivityPlanner.resumeWindow {
            close(session, at: session.lastActivityAt)
        }
        if context.hasChanges { try save() }
    }

    func closedSessions(from: Date, to: Date) throws -> [ActivitySession] {
        try all().filter { !$0.status.isOpen && $0.startedAt >= from && $0.startedAt < to }
    }

    private func all() throws -> [ActivitySession] {
        try context.fetch(FetchDescriptor<ActivitySession>(sortBy: [SortDescriptor(\.startedAt, order: .reverse)]))
    }
    private func isOpen(_ session: ActivitySession) -> Bool { session.status.isOpen && stops.dates[session.id] == nil }
    private func close(_ session: ActivitySession, at date: Date) {
        session.status = .stopped
        session.endedAt = date
    }
    private func touch(_ session: ActivitySession) throws {
        session.lastActivityAt = now()
        try save()
    }
    private func save() throws { try saveContext(context) }
}

/// Which sessions the person has stopped, until that is saved in the store. Only the random number of a session and a time, nothing about a person.
/// It is not in the SwiftData store on purpose: it is needed exactly when that store cannot be written.
struct StopRecord {
    private static let key = "stoppedSessionsNotSaved"
    /// Nil: remembered until the app is closed.
    let defaults: UserDefaults?
    var dates: [UUID: Date] {
        didSet {
            guard let defaults, dates != oldValue else { return }
            if dates.isEmpty { return defaults.removeObject(forKey: Self.key) }
            defaults.set(Dictionary(uniqueKeysWithValues: dates.map { ($0.key.uuidString, $0.value.timeIntervalSinceReferenceDate) }), forKey: Self.key)
        }
    }

    init(defaults: UserDefaults?) {
        self.defaults = defaults
        let saved = defaults?.dictionary(forKey: Self.key) as? [String: Double] ?? [:]
        dates = saved.reduce(into: [:]) { if let id = UUID(uuidString: $1.key) { $0[id] = Date(timeIntervalSinceReferenceDate: $1.value) } }
    }
}

extension Logger {
    /// Never a name, a step or a picture.
    static let sessions = Logger(subsystem: "LOOMI", category: "sessions")
}
