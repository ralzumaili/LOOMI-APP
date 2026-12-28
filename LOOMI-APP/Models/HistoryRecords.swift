import Foundation

/// A closed session as history and the report show it. It has no feelings, because sessions do not store any.
struct SessionRecord: Identifiable, Hashable, Sendable {
    let id: UUID
    let startedAt: Date
    let isCompleted: Bool
    let marked: Set<String>
    let help: [String: Int]
    let replays: [String: Int]
    var helpCount: Int { help.values.reduce(0, +) }
    var replayCount: Int { replays.values.reduce(0, +) }
}
extension SessionRecord {
    init(_ session: ActivitySession) {
        self.init(id: session.id, startedAt: session.startedAt, isCompleted: session.status == .completed,
                  marked: Set(session.completions.map(\.stepID)),
                  help: session.assistanceRequests.reduce(into: [:]) { $0[$1.stepID, default: 0] += 1 },
                  replays: session.replays.reduce(into: [:]) { $0[$1.stepID, default: 0] += 1 })
    }
}

enum PeriodChoice: String, CaseIterable { case seven = "7", thirty = "30", custom }

/// Whole days, both included. 7 days is today and the six days before.
struct HistoryPeriod: Hashable {
    var choice: PeriodChoice = .seven
    var customFrom: Date
    var customTo: Date

    init(now: Date, calendar: Calendar) {
        customTo = calendar.startOfDay(for: now)
        customFrom = calendar.date(byAdding: .day, value: -6, to: customTo) ?? customTo
    }
    /// The first and the last day. Never in the future, and never in the wrong order.
    func days(now: Date, calendar: Calendar) -> (from: Date, to: Date) {
        let today = calendar.startOfDay(for: now)
        func before(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        switch choice {
        case .seven: return (before(6), today)
        case .thirty: return (before(29), today)
        case .custom:
            let to = min(calendar.startOfDay(for: customTo), today)
            return (min(calendar.startOfDay(for: customFrom), to), to)
        }
    }
}

struct ReportSummary: Equatable, Sendable {
    struct Step: Equatable, Sendable { let id: String, number: Int, name: String }
    let beneficiaryName: String
    let activityName: String
    let from: Date
    let to: Date
    let generatedAt: Date
    let steps: [Step]
    let sessions: [SessionRecord]       // newest first

    var completedCount: Int { sessions.count(where: \.isCompleted) }
    var helpCount: Int { sessions.reduce(0) { $0 + $1.helpCount } }
    var replayCount: Int { sessions.reduce(0) { $0 + $1.replayCount } }
    func markedSessions(_ step: Step) -> Int { sessions.count { $0.marked.contains(step.id) } }
    func help(_ step: Step) -> Int { sessions.reduce(0) { $0 + $1.help[step.id, default: 0] } }
    func replays(_ step: Step) -> Int { sessions.reduce(0) { $0 + $1.replays[step.id, default: 0] } }
}

/// The only way from the store to history and the report. It never reads TodayFeeling.
@MainActor struct HistoryReader {
    let sessions: any SessionRepository
    let activities: any ActivityRepository
    var now: () -> Date = { .now }

    /// The one working activity of this version.
    func activity() -> ActivityDefinition? { try? activities.activities().first { $0.availability == .implemented } }
    func steps() -> [ReportSummary.Step] {
        guard let activity = activity(), let steps = try? activities.steps(for: activity.activityID) else { return [] }
        return steps.map { .init(id: $0.stepID, number: $0.number, name: L10n.string($0.shortNameKey)) }
    }
    /// Closed sessions that started on these days, newest first.
    func records(from: Date, to: Date, calendar: Calendar) throws -> [SessionRecord] {
        try sessions.closeExpired(now: now())
        let end = calendar.date(byAdding: .day, value: 1, to: to) ?? to
        let id = activity()?.activityID
        return try sessions.closedSessions(from: from, to: end).filter { $0.activityID == id }.map { SessionRecord($0) }
    }
}
