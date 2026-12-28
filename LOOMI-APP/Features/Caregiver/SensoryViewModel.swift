import SwiftUI

@Observable @MainActor final class SensoryViewModel {
    private(set) var saved: CaregiverPreferences?
    private(set) var savingFailed = false
    @ObservationIgnored private let preferences: any PreferencesRepository
    @ObservationIgnored private let appearance: AppearanceManager

    init(preferences: any PreferencesRepository, appearance: AppearanceManager) {
        self.preferences = preferences
        self.appearance = appearance
        saved = try? preferences.load()
        savingFailed = saved == nil      // the page says so, instead of showing switches that seem to be off
    }

    func isOn(_ path: ReferenceWritableKeyPath<CaregiverPreferences, Bool>) -> Binding<Bool> {
        Binding(get: { self.saved?[keyPath: path] ?? false }, set: { self.set(path, to: $0) })
    }
    var chosenAppearance: Binding<AppearanceOption> {
        Binding(get: { self.saved?.appearance ?? .dark }, set: { self.set(\.appearance, to: $0); self.appearance.select(self.saved?.appearance ?? .dark) })
    }
    /// Saved at once. If that fails, the switch goes back.
    func set<Value>(_ path: ReferenceWritableKeyPath<CaregiverPreferences, Value>, to value: Value) {
        guard let saved else { savingFailed = true; return }
        let old = saved[keyPath: path]
        saved[keyPath: path] = value
        do { try preferences.save(); savingFailed = false } catch { saved[keyPath: path] = old; savingFailed = true }
    }
}
