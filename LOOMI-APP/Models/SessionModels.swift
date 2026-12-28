import Foundation
import SwiftData

enum SessionStatus: String, Codable {
    case active, paused, interrupted   // open
    case completed, stopped            // closed
    var isOpen: Bool { self != .completed && self != .stopped }
}

enum SessionEvent { case pause, resume, interrupt, returnedPaused, continueFromBoard, stop, allStepsMarked, resumeFromHome }

func nextStatus(_ now: SessionStatus, _ event: SessionEvent) -> SessionStatus {
    guard now.isOpen else { return now }
    switch event {
    case .pause, .returnedPaused: return .paused
    case .resume, .continueFromBoard, .resumeFromHome: return .active
    case .interrupt: return .interrupted
    case .stop: return .stopped
    case .allStepsMarked: return .completed
    }
}

@Model final class ActivitySession {
    @Attribute(.unique) var id: UUID
    var activityID: String
    var statusRaw: String
    var currentStepID: String
    var startedAt: Date
    var lastActivityAt: Date
    var endedAt: Date?
    var timerTotalSeconds: Int
    var timerRemainingSeconds: Int
    var timerHiddenByPerson: Bool = false

    @Relationship(deleteRule: .cascade, inverse: \StepCompletionRecord.session)
    var completions: [StepCompletionRecord] = []
    @Relationship(deleteRule: .cascade, inverse: \AssistanceRequest.session)
    var assistanceRequests: [AssistanceRequest] = []
    @Relationship(deleteRule: .cascade, inverse: \InstructionReplay.session)
    var replays: [InstructionReplay] = []

    init(activityID: String, firstStepID: String, timerSeconds: Int, now: Date = .now) {
        self.id = UUID()
        self.activityID = activityID
        self.statusRaw = SessionStatus.active.rawValue
        self.currentStepID = firstStepID
        self.startedAt = now
        self.lastActivityAt = now
        self.timerTotalSeconds = timerSeconds
        self.timerRemainingSeconds = timerSeconds
    }
    var status: SessionStatus {
        get { SessionStatus(rawValue: statusRaw) ?? .stopped }
        set { statusRaw = newValue.rawValue }
    }
}

@Model final class StepCompletionRecord {
    var stepID: String
    var markedAt: Date
    var session: ActivitySession?
    init(stepID: String, markedAt: Date = .now) { self.stepID = stepID; self.markedAt = markedAt }
}

@Model final class AssistanceRequest {
    var stepID: String
    var requestedAt: Date
    var session: ActivitySession?
    init(stepID: String, requestedAt: Date = .now) { self.stepID = stepID; self.requestedAt = requestedAt }
}

@Model final class InstructionReplay {
    var stepID: String
    var replayedAt: Date
    var session: ActivitySession?
    init(stepID: String, replayedAt: Date = .now) { self.stepID = stepID; self.replayedAt = replayedAt }
}
