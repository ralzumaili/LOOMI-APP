import Foundation
import SwiftData

/// The one feeling the person chose today on the Home board. Never more than one record.
@Model final class TodayFeeling {
    var feelingRaw: String
    var chosenAt: Date

    init(feeling: FeelingKind, chosenAt: Date) {
        self.feelingRaw = feeling.rawValue
        self.chosenAt = chosenAt
    }
    var feeling: FeelingKind? { FeelingKind(rawValue: feelingRaw) }
}
