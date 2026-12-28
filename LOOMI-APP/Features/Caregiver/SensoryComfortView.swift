import SwiftUI

/// CAR-06.
struct SensoryComfortView: View {
    @State var model: SensoryViewModel

    var body: some View {
        SettingsPage(title: "settings.sensory", savingFailed: model.savingFailed) {
            SettingsSection(header: "sensory.appearance", note: "sensory.appearance.note") {
                Picker("sensory.appearance", selection: model.chosenAppearance) {
                    ForEach(AppearanceOption.allCases, id: \.self) { Text(L10n.string("sensory.appearance.\($0.rawValue)")).tag($0) }
                }
                .pickerStyle(.segmented)
                .controlSize(.large)
                .padding(12)
                .accessibilityIdentifier("sensory.appearance")
            }
            SettingsSection(note: "sensory.calm.note") { toggle("sensory.calm", "leaf.fill", \.calmMode) }
            SettingsSection(header: "sensory.sound.header", note: "sensory.aac.note", lineInset: 52) {
                toggle("sensory.spoken", "speaker.wave.2.fill", \.spokenInstructions)
                toggle("sensory.buttons", "hand.tap.fill", \.buttonSounds)
                toggle("sensory.celebration", "party.popper.fill", \.celebrationSound)
                toggle("sensory.vibration", "iphone.radiowaves.left.and.right", \.vibration)
            }
            SettingsSection { toggle("sensory.timer", "timer", \.showTimer) }
        }
    }

    private func toggle(_ key: String, _ symbol: String, _ path: ReferenceWritableKeyPath<CaregiverPreferences, Bool>) -> some View {
        SettingsToggle(title: LocalizedStringKey(key), symbol: symbol, isOn: model.isOn(path)).accessibilityIdentifier(key)
    }
}
