import SwiftUI
import Combine

/// CAR-07.
struct HistoryView: View {
    @Bindable var model: HistoryViewModel
    let open: (CaregiverRoute) -> Void

    var body: some View {
        SettingsPage(title: "settings.history", savingFailed: model.readingFailed) {
            TodayFeelingRow(today: model.today, form: model.addressForm)
            PeriodPicker(model: model)
            if model.records.isEmpty { if !model.readingFailed { EmptyHistory() } } else { sessions }
        }
        .onAppear(perform: model.load)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.load() }
    }

    @ViewBuilder private var sessions: some View {
        SummaryRow(values: [("history.sessions", model.records.count), ("history.completed", model.completedCount), ("history.help", model.helpCount)])
        SettingsSection {
            Button { open(.report) } label: {
                SettingsRow(title: L10n.string("history.create_report"), titleColor: LoomiColor.accent, opens: true) { RowSymbol(name: "doc.text.fill") }
            }
            .buttonStyle(RowButtonStyle())
            .accessibilityIdentifier("history.report")
        }
        SettingsSection(header: "history.sessions", note: "history.note", lineInset: 52) {
            ForEach(model.records) { record in
                let dates = LoomiDates.onScreen
                Button { open(.session(record.id)) } label: {
                    SettingsRow(title: model.activityName, subtitle: "\(dates.day(record.startedAt)) · \(dates.time(record.startedAt))",
                                value: L10n.string(record.statusKey), opens: true, minHeight: 66) {
                        RowSymbol(name: record.isCompleted ? "checkmark.circle.fill" : "stop.circle.fill",
                                  color: record.isCompleted ? LoomiColor.accent : LoomiColor.textSecondary)
                    }
                }
                .buttonStyle(RowButtonStyle())
                .accessibilityIdentifier("history.session")
            }
        }
    }
}

extension SessionRecord {
    var statusKey: String { isCompleted ? "history.status.completed" : "history.status.stopped" }
}

/// What the person chose on the Home board today. Not a button, and never in the report.
struct TodayFeelingRow: View {
    let today: HistoryViewModel.Today?
    let form: AddressForm

    var body: some View {
        HStack(spacing: 14) {
            if let today { Image(today.image).resizable().scaledToFit().frame(width: 60, height: 56).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 4) {
                Text(LocalizedStringKey(today == nil ? "today.title" : "today.title.chosen")).font(.footnote).foregroundStyle(LoomiColor.textSecondary)
                Text(today.map { L10n.string("today.value", $0.feeling, $0.time) } ?? L10n.string("today.empty.\(form.rawValue)"))
                    .font(today == nil ? .body : .body.weight(.semibold)).foregroundStyle(LoomiColor.textPrimary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 72)
        .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.today")
    }
}

/// 7 days, 30 days, or two dates.
struct PeriodPicker: View {
    @Bindable var model: HistoryViewModel

    var body: some View {
        VStack(spacing: 12) {
            Picker("report.period", selection: $model.period.choice) {
                ForEach(PeriodChoice.allCases, id: \.self) { Text(L10n.string("history.period.\($0.rawValue)")).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
            .accessibilityIdentifier("history.period")
            if model.period.choice == .custom {
                SettingsSection {
                    date("history.period.from", $model.period.customFrom, in: .distantPast...model.period.customTo)
                    date("history.period.to", $model.period.customTo, in: model.period.customFrom...model.latestDay)
                }
            }
        }
    }
    private func date(_ key: LocalizedStringKey, _ value: Binding<Date>, in range: ClosedRange<Date>) -> some View {
        DatePicker(key, selection: value, in: range, displayedComponents: .date)
            .environment(\.calendar, LoomiDates.onScreen.calendar)
            .foregroundStyle(LoomiColor.textPrimary)
            .tint(LoomiColor.accent)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(minHeight: 52)
    }
}

/// Three numbers beside each other. Below each other with the largest texts.
private struct SummaryRow: View {
    let values: [(key: String, count: Int)]
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let isLarge = textSize.isAccessibilitySize
        let stack = isLarge ? AnyLayout(VStackLayout(spacing: 16)) : AnyLayout(HStackLayout(spacing: 0))
        stack {
            ForEach(values, id: \.key) { value in
                VStack(spacing: 4) {
                    Text(value.count, format: .number).font(.title2.bold()).foregroundStyle(LoomiColor.textPrimary)
                    Text(L10n.string(value.key)).font(.footnote).foregroundStyle(LoomiColor.textSecondary)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(L10n.string(value.key))
                .accessibilityValue(value.count.formatted())
                .accessibilityIdentifier(value.key)
                if !isLarge, value.key != values.last?.key { LoomiColor.separator.frame(width: 1, height: 44) }
            }
        }
        .padding(.horizontal, 4)
        .padding(.vertical, 16)
        .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
    }
}

struct EmptyHistory: View {
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath").font(.system(size: 50)).foregroundStyle(LoomiColor.textSecondary).accessibilityHidden(true)
            Text("history.empty.title").font(.title3.bold()).foregroundStyle(LoomiColor.textPrimary)
            Text("history.empty.note").font(.subheadline).foregroundStyle(LoomiColor.textSecondary)
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 24)
        .padding(.top, 90)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("history.empty")
    }
}

/// CAR-08.
struct SessionDetailView: View {
    let record: SessionRecord?
    let steps: [ReportSummary.Step]

    var body: some View {
        SettingsPage(title: "session.title") {
            if let record {
                SettingsSection(note: "session.replays.note") {
                    fact("session.status", L10n.string(record.statusKey))
                    fact("session.date", "\(LoomiDates.onScreen.shortDay(record.startedAt)) · \(LoomiDates.onScreen.time(record.startedAt))")
                    fact("session.steps_marked", L10n.string("report.completed_value", record.marked.count, steps.count))
                    fact("history.help", record.helpCount.formatted())
                    fact("session.replays", record.replayCount.formatted())
                }
                SettingsSection(header: "session.step_details", lineInset: 52) {
                    ForEach(steps, id: \.id) { step in row(step, record) }
                }
            }
        }
    }
    private func fact(_ key: String, _ value: String) -> some View {
        SettingsRow(title: L10n.string(key), value: value, minHeight: 44)
            .accessibilityElement(children: .ignore).accessibilityLabel(L10n.string(key)).accessibilityValue(value).accessibilityIdentifier(key)
    }
    private func row(_ step: ReportSummary.Step, _ record: SessionRecord) -> some View {
        let isMarked = record.marked.contains(step.id), help = record.help[step.id, default: 0], replays = record.replays[step.id, default: 0]
        let counts = [help > 0 ? L10n.string("session.help_count", help) : nil, replays > 0 ? L10n.string("session.replay_count", replays) : nil].compactMap(\.self)
        let title = "\(step.number.formatted()). \(step.name)"
        return SettingsRow(title: title, value: counts.isEmpty ? nil : counts.joined(separator: " · "),
                           titleColor: isMarked ? LoomiColor.textPrimary : LoomiColor.textSecondary, minHeight: 43) {
            RowSymbol(name: isMarked ? "checkmark.circle.fill" : "circle", color: isMarked ? LoomiColor.accent : LoomiColor.textSecondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(([L10n.string(isMarked ? "report.marked" : "a11y.step.not_marked")] + counts).joined(separator: ", "))
        .accessibilityIdentifier("session.step.\(step.number)")
    }
}
