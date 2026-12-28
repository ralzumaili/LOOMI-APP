import Foundation

struct ActivityOrderInput: Equatable {
    let activityID: String
    let defaultOrder: Int
    let availability: Availability
    let isEnabled: Bool
    let caregiverOrder: Int?
}

enum ActivityPlanner {
    /// Implemented and enabled activities, caregiver order first, then default order.
    static func eligible(_ all: [ActivityOrderInput]) -> [ActivityOrderInput] {
        all.filter { $0.availability == .implemented && $0.isEnabled }
            .sorted { a, b in
                switch (a.caregiverOrder, b.caregiverOrder) {
                case let (x?, y?) where x != y: return x < y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return a.defaultOrder < b.defaultOrder
                }
            }
    }

    enum CardAction: Equatable { case resume(sessionID: UUID), start(activityID: String), nothing }

    struct OpenSession { let id: UUID; let activityID: String; let lastActivityAt: Date }

    static let resumeWindow: TimeInterval = 4 * 60 * 60

    static func cardAction(activities: [ActivityOrderInput], openSessions: [OpenSession], now: Date) -> CardAction {
        let list = eligible(activities)
        let ids = Set(list.map(\.activityID))
        let recent = openSessions
            .filter { ids.contains($0.activityID) && now.timeIntervalSince($0.lastActivityAt) < resumeWindow }
            .max { $0.lastActivityAt < $1.lastActivityAt }
        if let recent { return .resume(sessionID: recent.id) }
        if let first = list.first { return .start(activityID: first.activityID) }
        return .nothing
    }
}
