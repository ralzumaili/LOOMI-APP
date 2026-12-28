import Foundation
import SwiftData

/// What an activity is comes from the bundled JSON. What the caregiver chose comes from SwiftData.
@MainActor final class BundledActivityRepository: ActivityRepository {
    private struct ActivityFile: Decodable { let activities: [ActivityDefinition] }

    private let context: ModelContext
    private let bundle: Bundle
    init(context: ModelContext, bundle: Bundle = .main) {
        self.context = context
        self.bundle = bundle
    }

    func activities() throws -> [ActivityDefinition] {
        try bundle.decodeJSON(ActivityFile.self, from: "activities").activities
    }

    func content(for activityID: String) throws -> ActivityContent? {
        guard let file = try activities().first(where: { $0.activityID == activityID })?.stepsFile else { return nil }
        return try bundle.decodeJSON(ActivityContent.self, from: file)
    }

    /// A coming-soon activity gets the default values, but never a saved record.
    func setting(for activityID: String) throws -> ActivitySetting {
        let descriptor = FetchDescriptor<ActivitySetting>(predicate: #Predicate { $0.activityID == activityID })
        if let saved = try context.fetch(descriptor).first { return saved }
        let new = ActivitySetting(activityID: activityID)
        if let timer = try content(for: activityID)?.timer { new.timerSeconds = timer.defaultSeconds }
        if try activities().contains(where: { $0.activityID == activityID && $0.availability == .implemented }) {
            context.insert(new)
            try context.saveOrRollBack()
        }
        return new
    }

    func save() throws { try context.saveOrRollBack() }
}

extension ActivityRepository {
    /// In their order. Empty for an activity that is not there yet.
    func steps(for activityID: String) throws -> [ActivityStep] {
        try content(for: activityID)?.steps.sorted { $0.number < $1.number } ?? []
    }
    func orderInputs() throws -> [ActivityOrderInput] {
        try activities().map { activity in
            let setting = try setting(for: activity.activityID)
            return ActivityOrderInput(activityID: activity.activityID, defaultOrder: activity.defaultOrder,
                                      availability: activity.availability, isEnabled: setting.isEnabled,
                                      caregiverOrder: setting.caregiverOrder)
        }
    }
}
