import SwiftUI

/// CAR-03. Only working activities can be opened.
struct ActivitiesView: View {
    @State var model: ActivitiesViewModel

    var body: some View {
        SettingsPage(title: "settings.activities") {
            SettingsSection(header: "activities.available", lineInset: 76) {
                ForEach(model.available) { row in
                    NavigationLink(value: CaregiverRoute.activity(row.id)) {
                        SettingsRow(title: row.name,
                                    subtitle: L10n.string(row.isShown ? "activities.row.shown" : "activities.row.hidden", L10n.string("activities.steps_count", row.stepCount)),
                                    opens: true, minHeight: 64) {
                            if let icon = row.icon { Image(icon).resizable().scaledToFit().frame(width: 44, height: 44).accessibilityHidden(true) }
                        }
                    }
                    .buttonStyle(RowButtonStyle())
                    .accessibilityIdentifier("activity.\(row.id)")
                }
            }
            SettingsSection(header: "activities.coming_soon", note: "activities.coming_soon.note", lineInset: 52) {
                ForEach(model.comingSoon) { row in
                    SettingsRow(title: row.name, value: L10n.string("activities.coming_soon"), titleColor: LoomiColor.textSecondary, minHeight: 48) {
                        RowSymbol(name: "lock.fill", color: LoomiColor.textSecondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(L10n.string("a11y.activity.locked", row.name))
                    .accessibilityIdentifier("activity.\(row.id)")
                }
            }
        }
        .onAppear(perform: model.load)
    }
}

/// CAR-04.
struct ActivitySettingsView: View {
    @State var model: ActivitySettingsViewModel

    var body: some View {
        SettingsPage(title: model.title, savingFailed: model.savingFailed) {
            SettingsSection(note: "activities.show.note") {
                SettingsToggle(title: "activities.show", isOn: model.binding(\.isEnabled, empty: true)).accessibilityIdentifier("activity.show")
            }
            SettingsSection(header: "activities.steps.header") {
                NavigationLink(value: CaregiverRoute.reviewSteps(model.activityID)) {
                    SettingsRow(title: L10n.string(model.content?.review.openKey ?? "activities.steps.header"), opens: true) { RowSymbol(name: "list.number") }
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityIdentifier("activity.review")
            }
            SettingsSection(header: "activities.audio.header", note: model.voiceIsLimited ? "activities.audio.limited" : nil) {
                SettingsToggle(title: "sensory.spoken", isOn: model.binding(\.spokenInstructions, empty: true))
                    .disabled(model.voiceIsLimited)
                    .accessibilityHint(model.voiceIsLimited ? Text("activities.audio.limited") : Text(verbatim: ""))
                    .accessibilityIdentifier("activity.spoken")
            }
            if let timer = model.content?.timer {
                SettingsSection(header: "activities.timer.header", note: model.timerIsLimited ? "activities.timer.limited" : timer.noteKey) {
                    SettingsToggle(title: "sensory.timer", isOn: model.binding(\.showTimer, empty: true))
                        .disabled(model.timerIsLimited)
                        .accessibilityHint(model.timerIsLimited ? Text("activities.timer.limited") : Text(verbatim: ""))
                        .accessibilityIdentifier("activity.timer")
                    duration(timer)
                }
            }
        }
    }

    private func duration(_ timer: ActivityContent.TimerGroup) -> some View {
        let chosen = model.binding(\.timerSeconds, empty: timer.defaultSeconds)
        return Menu {
            Picker(L10n.string(timer.nameKey), selection: chosen) {
                ForEach(timer.allowedSeconds, id: \.self) { Text(L10n.string("activities.minutes", $0 / 60)).tag($0) }
            }
        } label: {
            HStack(spacing: 8) {
                SettingsRow(title: L10n.string(timer.nameKey), value: L10n.string("activities.minutes", chosen.wrappedValue / 60)).padding(.trailing, -10)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(LoomiColor.textSecondary).padding(.trailing, 16)
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("activity.duration")
    }
}

/// CAR-05. To read only, in the saved form of address.
struct ReviewStepsView: View {
    let title: String
    let steps: [ActivityStep]
    let form: AddressForm

    var body: some View {
        SettingsPage(title: title) {
            SettingsSection(note: "activities.review.note", lineInset: 76) {
                ForEach(steps) { step in
                    SettingsRow(title: "\(step.number.formatted()). \(step.instructionKeys.text(for: form))", minHeight: 62) {
                        Image(step.imageAsset).resizable().scaledToFit().frame(width: 50, height: 50).accessibilityHidden(true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}
