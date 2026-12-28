import Foundation

/// The shared time of steps 4 to 6. Computed from dates, so it stays right after a pause or a slow screen.
struct StepTimer: Equatable {
    let total: Int
    private var remainingAtStart: TimeInterval
    private var startedAt: Date?

    init(total: Int, remaining: Int) {
        self.total = max(1, total)
        remainingAtStart = TimeInterval(max(0, min(remaining, total)))
    }

    var isRunning: Bool { startedAt != nil }

    /// Whole seconds as shown on screen, never below 0.
    func seconds(at now: Date) -> Int { Int((remaining(at: now) - 0.01).rounded(.up)) }

    mutating func start(at now: Date) {
        if startedAt == nil, remainingAtStart > 0 { startedAt = now }
    }
    /// Stops counting and keeps the time left.
    mutating func hold(at now: Date) {
        remainingAtStart = remaining(at: now)
        startedAt = nil
    }

    private func remaining(at now: Date) -> TimeInterval {
        max(0, remainingAtStart - (startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0))
    }
}
