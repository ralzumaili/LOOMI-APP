import OSLog
import SwiftUI

@main struct LoomiApp: App {
    @State private var app: AppDependencies?

    init() { _app = State(initialValue: Self.start()) }

    var body: some Scene {
        WindowGroup {
            if let app {
                RootView(app: app)
            } else {
                StoreErrorView {
                    app = Self.start()
                    if app == nil { AccessibilityNotification.Announcement(L10n.string("report.error.note")).post() }      // the screen looks the same
                }
            }
        }
    }

    private static func start() -> AppDependencies? {
        #if DEBUG
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil { return nil }   // unit tests make their own
        #endif
        do {
            return try AppDependencies.live()
        } catch {
            Logger.launch.error("LOOMI could not read its data. Nothing was changed")
            return nil
        }
    }
}

struct RootView: View {
    let app: AppDependencies
    @AppStorage(AppLanguage.key) private var language = ""
    private var chosen: AppLanguage { AppLanguage(rawValue: language) ?? .current }
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch app.router.phase {
            case .introduction:
                IntroductionView(model: IntroductionViewModel(record: app.introduction, finished: app.router.introductionFinished))
            case .onboarding:
                OnboardingFlowView(model: OnboardingViewModel(profiles: app.profiles, preferences: app.preferences, auth: app.auth,
                                                              audio: app.audio, haptics: app.haptics, finished: app.router.setupFinished))
            case .main:
                BeneficiaryView(app: app)
            }
        }
        .background { LoomiColor.canvas.ignoresSafeArea() }
        .preferredColorScheme(app.appearance.colorScheme)
        .environment(\.locale, chosen.locale)
        .environment(\.layoutDirection, chosen.direction)
        .loomiHaptics(app.haptics, isInFront: !app.router.showsCaregiver)
        // LOOMI never speaks while nobody sees the app. Every screen can count on it.
        .onChange(of: scenePhase) { if scenePhase == .background { app.audio.stop() } }
    }
}

/// The person's side. Home is the root.
struct BeneficiaryView: View {
    let app: AppDependencies
    @AppStorage(AppLanguage.key) private var language = ""
        private var chosen: AppLanguage { AppLanguage(rawValue: language) ?? .current }

    var body: some View {
        @Bindable var router = app.router
        NavigationStack(path: $router.path) {
            HomeView(model: HomeViewModel(profiles: app.profiles, activities: app.activities, sessions: app.sessions, audio: app.audio),
                     isCovered: router.showsCaregiver, open: { router.open($0) }, openCaregiver: router.openCaregiver)
                .navigationDestination(for: BeneficiaryRoute.self) { route in
                    switch route {
                    case .activity(let id):
                        ActivityView(model: ActivityViewModel(sessionID: id, profiles: app.profiles, preferences: app.preferences,
                                                              activities: app.activities, sessions: app.sessions, audio: app.audio, haptics: app.haptics,
                                                              goHome: { router.path = [] },
                                                              openBoard: { router.openBoard() },
                                                              continuesFromBoard: { router.takeContinue() }))
                    case .homeFeelings:
                        BoardView(model: board(.home))
                    case .activityBoard(let id):
                        BoardView(model: board(.activity(sessionID: id)))
                    case .aacResponse(let itemID, let context):
                        ResponseView(model: ResponseViewModel(itemID: itemID, context: context, board: app.board, profiles: app.profiles,
                                                              sessions: app.sessions, audio: app.audio, haptics: app.haptics, router: router))
                    }
                }
        }
        .id(language)
        .fullScreenCover(isPresented: Binding(get: { router.showsCaregiver }, set: { if !$0 { router.closeCaregiver() } })) {
            CaregiverView(app: app, close: router.closeCaregiver).preferredColorScheme(app.appearance.colorScheme)
                .environment(\.locale, chosen.locale)
                .environment(\.layoutDirection, chosen.direction)
        }
    }

    private func board(_ context: AACContext) -> BoardViewModel {
        BoardViewModel(context: context, board: app.board, profiles: app.profiles, activities: app.activities, sessions: app.sessions,
                       feelings: app.todayFeeling, audio: app.audio, haptics: app.haptics, speech: app.speech, router: app.router)
    }
}

/// The store could not be opened, or the profile or the settings could not be read. Nothing is deleted, and the PIN stays.
struct StoreErrorView: View {
    let retry: () -> Void
    var body: some View {
        VStack(spacing: 24) {
            Text("report.error.note").font(.title3).multilineTextAlignment(.center).foregroundStyle(LoomiColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("launch.failed")
            Button("common.try_again", action: retry).buttonStyle(LoomiPrimaryButtonStyle()).accessibilityIdentifier("launch.retry").frame(maxWidth: 361)
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(LoomiColor.canvas)
        .preferredColorScheme(.dark)
    }
}

private extension Logger { static let launch = Logger(subsystem: "LOOMI", category: "launch") }
