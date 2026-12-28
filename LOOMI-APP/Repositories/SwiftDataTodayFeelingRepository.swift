import Foundation
import SwiftData

@MainActor final class SwiftDataTodayFeelingRepository: TodayFeelingRepository {
    private let context: ModelContext
    private let calendar: Calendar
    init(context: ModelContext, calendar: Calendar = .autoupdatingCurrent) {
        self.context = context
        self.calendar = calendar
    }

    func current(now: Date) throws -> TodayFeeling? {
        let all = try context.fetch(FetchDescriptor<TodayFeeling>(sortBy: [SortDescriptor(\.chosenAt, order: .reverse)]))
        let keep = all.first { calendar.isDate($0.chosenAt, inSameDayAs: now) && $0.feeling != nil }
        let old = all.filter { $0 !== keep }
        if !old.isEmpty { old.forEach(context.delete); try context.saveOrRollBack() }
        return keep
    }

    func choose(_ feeling: FeelingKind, now: Date) throws {
        if let today = try current(now: now) {
            guard today.feeling != feeling else { return }   // same picture again: nothing changes
            today.feelingRaw = feeling.rawValue
            today.chosenAt = now
        } else {
            context.insert(TodayFeeling(feeling: feeling, chosenAt: now))
        }
        try context.saveOrRollBack()
    }
}
