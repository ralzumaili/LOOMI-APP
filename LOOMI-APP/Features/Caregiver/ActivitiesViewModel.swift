import SwiftUI

@Observable @MainActor final class ActivitiesViewModel {
    struct Row: Identifiable, Equatable { let id: String, name: String, icon: String?, isShown: Bool, stepCount: Int }
    private(set) var available: [Row] = []
    private(set) var comingSoon: [Row] = []
    @ObservationIgnored private let activities: any ActivityRepository

    init(activities: any ActivityRepository) { self.activities = activities; load() }

    func load() {
        let all = ((try? activities.activities()) ?? []).sorted { $0.defaultOrder < $1.defaultOrder }
        func rows(_ availability: Availability) -> [Row] {
            all.filter { $0.availability == availability }.map {
                Row(id: $0.activityID, name: L10n.string($0.nameKey), icon: $0.iconAsset,
                    isShown: (try? activities.setting(for: $0.activityID).isEnabled) ?? false,
                    stepCount: (try? activities.steps(for: $0.activityID).count) ?? 0)
            }
        }
        available = rows(.implemented)
        comingSoon = rows(.comingSoon)
    }
}
