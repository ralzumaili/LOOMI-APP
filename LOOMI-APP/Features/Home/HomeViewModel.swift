import Foundation
import Observation

@Observable @MainActor final class HomeViewModel {
    enum Card: Equatable {
        case start(activityID: String)
        case resume(sessionID: UUID, step: Int)
        case empty
    }

    private(set) var name = ""
    private(set) var card: Card = .empty
    private(set) var isLoaded = false
    private(set) var savingFailed = false

    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let activities: any ActivityRepository
    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let audio: (any LineAudio)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var greeting = GreetingRule()

    init(profiles: any ProfileRepository, activities: any ActivityRepository, sessions: any SessionRepository,
         audio: (any LineAudio)?, now: @escaping () -> Date = { .now }) {
        self.profiles = profiles
        self.activities = activities
        self.sessions = sessions
        self.audio = audio
        self.now = now
    }

    /// Reads everything again. Home calls it whenever it appears.
    func load() {
        defer { isLoaded = true }
        savingFailed = false
        do {
            name = try profiles.load()?.name ?? ""
            try sessions.closeExpired(now: now())
            let open = try sessions.openSessions()
            let action = ActivityPlanner.cardAction(
                activities: try activities.orderInputs(),
                openSessions: open.map { .init(id: $0.id, activityID: $0.activityID, lastActivityAt: $0.lastActivityAt) },
                now: now())
            switch action {
            case .start(let id): card = .start(activityID: id)
            case .nothing: card = .empty
            case .resume(let id):
                guard let session = open.first(where: { $0.id == id }) else { card = .empty; return }
                let step = try activities.steps(for: session.activityID).first { $0.stepID == session.currentStepID }?.number
                card = .resume(sessionID: id, step: step ?? 1)
            }
        } catch {
            card = .empty        // nothing can start from data that cannot be read
        }
    }

    /// The greeting, once, and then the empty state if there is nothing to do.
    func speak() async {
        var row: [SpokenLine] = []
        if let line = greeting.next(now: now()) { row.append((line, .automaticInstruction)) }
        if card == .empty { row.append(("home_empty", .automaticInstruction)) }
        guard !row.isEmpty else { return }
        await audio?.play(inOrder: row)
    }

    /// The card was tapped: the open session, or a new one at step 1. Nil if nothing can start.
    func sessionForCard() -> UUID? {
        load()
        switch card {
        case .empty: return nil
        case .resume(let id, _): return id
        case .start(let id):
            do {
                guard let first = try activities.steps(for: id).first else { return nil }
                return try sessions.start(activityID: id, firstStepID: first.stepID, timerSeconds: try activities.setting(for: id).timerSeconds).id
            } catch {
                savingFailed = true
                return nil
            }
        }
    }

    func leave() { audio?.stop() }
}
