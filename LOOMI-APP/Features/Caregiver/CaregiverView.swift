import SwiftUI

/// The caregiver area over Home. First the PIN, then the settings.
struct CaregiverView: View {
    let app: AppDependencies
    @State private var model: CaregiverViewModel
    @State private var history: HistoryViewModel
    @Environment(\.scenePhase) private var scenePhase

    init(app: AppDependencies, close: @escaping () -> Void) {
        self.app = app
        _model = State(initialValue: CaregiverViewModel(auth: app.auth, haptics: app.haptics, close: close))
        _history = State(initialValue: HistoryViewModel(reader: HistoryReader(sessions: app.sessions, activities: app.activities),
                                                        feelings: app.todayFeeling, profiles: app.profiles, board: app.board))
    }

    var body: some View {
        ZStack {
            if let screen = model.screen {
                PINGateView(model: model, screen: screen)
            } else {
                CaregiverSettingsView(app: app, model: model, history: history)
            }
            // The app switcher must not show a caregiver page.
            if model.isClosed || scenePhase != .active && model.screen == nil {
                LoomiColor.canvas.ignoresSafeArea().accessibilityHidden(true)
            }
        }
        .background { LoomiColor.canvas.ignoresSafeArea() }
        .loomiHaptics(app.haptics)
        .onAnyTouch(model.touched)
        .onChange(of: model.pin) { model.touched() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                var atOnce = Transaction()
                atOnce.disablesAnimations = true
                withTransaction(atOnce, model.wentToBackground)
            }
            if phase == .active { model.checkIdle() }
        }
        .onAppear(perform: model.start)
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                model.checkIdle()
            }
        }
        .onDisappear { app.audio.stop() }
    }
}

/// CAR-01. A list on iPhone. On iPad the same list stays beside the open page.
struct CaregiverSettingsView: View {
    let app: AppDependencies
    @Bindable var model: CaregiverViewModel
    let history: HistoryViewModel
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // With the largest texts a sidebar is too narrow for whole words.
        if width == .regular, !textSize.isAccessibilitySize {
            GeometryReader { space in
                HStack(spacing: 0) {
                    CaregiverSidebar(model: model, section: section)
                        .frame(width: space.size.width > space.size.height ? 340 : 280)
                        .padding(.leading, 12)
                    NavigationStack(path: Binding(get: { Array(model.path.dropFirst()) }, set: { model.path = [section] + $0 })) {
                        page(section).navigationDestination(for: CaregiverRoute.self) { page($0) }
                    }
                    .id(section)
                }
            }
        } else {
            NavigationStack(path: $model.path) {
                CaregiverMenu(model: model).navigationDestination(for: CaregiverRoute.self) { page($0) }
            }
            .tint(LoomiColor.textPrimary)
        }
    }

    private var section: CaregiverRoute { model.path.first ?? .profile }

    @ViewBuilder private func page(_ route: CaregiverRoute) -> some View {
        Group {
            switch route {
            case .profile:
                ProfileVoiceView(model: ProfileViewModel(profiles: app.profiles, audio: app.audio, haptics: app.haptics), changed: model.touched)
            case .activities:
                ActivitiesView(model: ActivitiesViewModel(activities: app.activities, profiles: app.profiles))
            case .activity(let id):
                ActivitySettingsView(model: ActivitySettingsViewModel(activityID: id, activities: app.activities, preferences: app.preferences))
            case .reviewSteps(let id):
                ReviewStepsView(title: (try? app.activities.content(for: id))?.review.titleKey ?? "activities.steps.header",
                                steps: (try? app.activities.steps(for: id)) ?? [], form: (try? app.profiles.load())?.addressForm ?? .masculine)
            case .sensory:
                SensoryComfortView(model: SensoryViewModel(preferences: app.preferences, appearance: app.appearance))
            case .history:
                HistoryView(model: history, open: { model.path.append($0) })
            case .session(let id):
                SessionDetailView(record: history.record(id), steps: history.steps)
            case .report:
                ReportPreviewView(history: history, model: ReportViewModel(renderer: app.reports), back: { if model.path.last == .report { model.path.removeLast() } })
            }
        }
        .tint(LoomiColor.textPrimary)
    }
}

/// The five places of CAR-01.
private enum MenuItem: CaseIterable {
    case profile, activities, sensory, history, changePIN
    var title: String {
        switch self {
        case .profile: "settings.profile"
        case .activities: "settings.activities"
        case .sensory: "settings.sensory"
        case .history: "settings.history"
        case .changePIN: "settings.change_pin"
        }
    }
    var symbol: String {
        switch self {
        case .profile: "person.fill"
        case .activities: "checklist"
        case .sensory: "slider.horizontal.3"
        case .history: "clock.arrow.circlepath"
        case .changePIN: "lock.fill"
        }
    }
    var route: CaregiverRoute? {
        switch self {
        case .profile: .profile
        case .activities: .activities
        case .sensory: .sensory
        case .history: .history
        case .changePIN: nil
        }
    }
    @MainActor func open(in model: CaregiverViewModel) {
        if let route { if model.path != [route] { model.path = [route] } } else { model.changePIN() }
    }
}

private struct CaregiverMenu: View {
    let model: CaregiverViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsSection(lineInset: 52) {
                    ForEach(MenuItem.allCases.dropLast(), id: \.self) { row($0) }
                }
                SettingsSection(note: "settings.lock_note") { row(.changePIN) }
            }
            .frame(maxWidth: 620)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .loomiCanvas()
        .navigationTitle(L10n.string("settings.title"))
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("common.home", systemImage: "house.fill", action: model.leave).accessibilityIdentifier("settings.home")
            }
        }
    }

    private func row(_ item: MenuItem) -> some View {
        Button { item.open(in: model) } label: {
            SettingsRow(title: L10n.string(item.title), opens: true) { RowSymbol(name: item.symbol) }
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityIdentifier(item.title)
    }
}

private struct CaregiverSidebar: View {
    let model: CaregiverViewModel
    let section: CaregiverRoute

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                RoundIconButton(systemImage: "house.fill", label: "common.home", size: 44, action: model.leave)
                    .padding(.leading, 8)
                    .accessibilityIdentifier("settings.home")
                Text("settings.title")
                    .font(.largeTitle.bold())
                    .foregroundStyle(LoomiColor.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 12)
                    .accessibilityAddTraits(.isHeader)
                ForEach(MenuItem.allCases, id: \.self) { item in
                    let isOpen = item.route == section
                    Button { item.open(in: model) } label: {
                        SettingsRow(title: L10n.string(item.title), isStrong: isOpen, minHeight: 50) { RowSymbol(name: item.symbol) }
                            .background(isOpen ? LoomiColor.surfacePressed : .clear, in: .rect(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOpen ? .isSelected : [])
                    .accessibilityIdentifier(item.title)
                }
                Text("settings.lock_note")
                    .font(.footnote)
                    .foregroundStyle(LoomiColor.textSecondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 10)
            }
            .padding(12)
            .padding(.top, 12)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background { RoundedRectangle(cornerRadius: 32, style: .continuous).fill(LoomiColor.surface).padding(.vertical, 12).ignoresSafeArea(edges: .vertical) }
        .accessibilityElement(children: .contain)
    }
}
