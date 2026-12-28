import Foundation

/// The greeting of Rev B. Once when Home first appears after the app starts, not when coming back from an activity.
/// If the app stays open overnight, the new day gets its own greeting.
struct GreetingRule {
    private var lastDay: Date?
    init() {}

    static func lineID(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        switch calendar.component(.hour, from: date) {
        case 5..<12: "home_greeting_morning"
        case 12..<20: "home_greeting_evening"
        default: "home_greeting_night"
        }
    }

    /// The line to play, or nil if this person was already greeted.
    mutating func next(now: Date, calendar: Calendar = .autoupdatingCurrent) -> String? {
        let day = calendar.startOfDay(for: now)
        guard day != lastDay else { return nil }
        lastDay = day
        return Self.lineID(at: now, calendar: calendar)
    }
}

/// Praise after Done. PROPOSED TIMING, the team decides: after every third step, never after the last one,
/// because the completion line follows there. No line is repeated until all were used.
struct PraiseRule {
    static let mvpLines = ["praise_shater", "praise_kafu", "praise_excellent", "praise_well_done", "praise_hero",
                           "praise_personal", "praise_personal_extra", "praise_sweet", "praise_mashaallah",
                           "praise_great_job", "praise_yasalam"]
    let everySteps: Int
    let lines: [String]
    private var bag: [String] = []
    private var last: String?

    init(everySteps: Int = 3, lines: [String] = PraiseRule.mvpLines) {
        self.everySteps = max(1, everySteps)
        self.lines = lines
    }

    mutating func next(markedSteps: Int, totalSteps: Int) -> String? {
        guard !lines.isEmpty, markedSteps > 0, markedSteps < totalSteps, markedSteps % everySteps == 0 else { return nil }
        if bag.isEmpty {
            bag = lines.shuffled()
            if bag.count > 1, bag.last == last { bag.swapAt(0, bag.count - 1) }
        }
        last = bag.popLast()
        return last
    }
}
