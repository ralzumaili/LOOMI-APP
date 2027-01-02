import SwiftUI

@Observable @MainActor final class ActivitiesViewModel {
    struct Row: Identifiable, Equatable {
        let id: String
        let name: String
        let icon: String?
        let isShown: Bool
        let stepCount: Int
    }

    /// Activities shown only when the form of address is feminine.
    static let feminineOnly: Set<String> = ["ADL09"]

    private(set) var available: [Row] = []
    private(set) var comingSoon: [Row] = []

    @ObservationIgnored private let activities: any ActivityRepository
    @ObservationIgnored private let profiles: (any ProfileRepository)?

    init(activities: any ActivityRepository, profiles: (any ProfileRepository)? = nil) {
        self.activities = activities
        self.profiles = profiles
        load()
    }

    func load() {
        let form = (try? profiles?.load())?.addressForm
        let all = ((try? activities.activities()) ?? [])
            .filter { !(form == .masculine && Self.feminineOnly.contains($0.activityID)) }
            .sorted { $0.defaultOrder < $1.defaultOrder }

        func rows(_ availability: Availability) -> [Row] {
            all.filter { $0.availability == availability }.map {
                Row(
                    id: $0.activityID,
                    name: L10n.string($0.nameKey),
                    icon: $0.iconAsset,
                    isShown: (try? activities.setting(for: $0.activityID).isEnabled) ?? false,
                    stepCount: (try? activities.steps(for: $0.activityID).count) ?? 0
                )
            }
        }

        available = rows(.implemented)
        comingSoon = rows(.comingSoon)
    }
}

