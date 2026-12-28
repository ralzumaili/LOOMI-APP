import SwiftUI

@Observable @MainActor final class ActivitySettingsViewModel {
    let activityID: String
    let title: String
    /// Nil if the activity has no steps yet. An activity without a timer shows no timer settings.
    let content: ActivityContent?
    private(set) var setting: ActivitySetting?
    private(set) var savingFailed = false
    /// Off in Sensory Comfort: the row keeps its own value, but it cannot be used.
    private(set) var voiceIsLimited = false
    private(set) var timerIsLimited = false
    @ObservationIgnored private let activities: any ActivityRepository

    init(activityID: String, activities: any ActivityRepository, preferences: any PreferencesRepository) {
        self.activityID = activityID
        self.activities = activities
        title = (try? activities.activities().first { $0.activityID == activityID }?.nameKey) ?? "settings.activities"
        content = try? activities.content(for: activityID)
        setting = try? activities.setting(for: activityID)
        savingFailed = setting == nil
        if let global = try? preferences.load() {
            voiceIsLimited = !global.spokenInstructions
            timerIsLimited = !global.showTimer
        }
    }

    func binding<Value>(_ path: ReferenceWritableKeyPath<ActivitySetting, Value>, empty: Value) -> Binding<Value> {
        Binding(get: { self.setting?[keyPath: path] ?? empty }, set: { self.set(path, to: $0) })
    }
    func set<Value>(_ path: ReferenceWritableKeyPath<ActivitySetting, Value>, to value: Value) {
        guard let setting else { savingFailed = true; return }
        let old = setting[keyPath: path]
        setting[keyPath: path] = value
        do { try activities.save(); savingFailed = false } catch { setting[keyPath: path] = old; savingFailed = true }
    }
}
