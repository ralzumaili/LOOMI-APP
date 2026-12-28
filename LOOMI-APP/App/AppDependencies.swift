import Foundation
import OSLog
import SwiftData
import UIKit

/// Everything the features share. Made once at launch and passed on in initialisers.
@MainActor final class AppDependencies {
    let container: ModelContainer
    let profiles: any ProfileRepository
    let preferences: any PreferencesRepository
    let activities: any ActivityRepository
    let sessions: any SessionRepository
    let todayFeeling: any TodayFeelingRepository
    let board: AACBoard
    let auth: any CaregiverAuthService
    let audio: LoomiAudioService
    let haptics: LoomiHaptics
    let speech: SpeechFeature
    let appearance: AppearanceManager
    let router: AppRouter
    let reports: any ReportRenderer
    let introduction: IntroductionRecord

    /// Fails if the saved preferences or the profile cannot be read. That is not the same as a setup that was never finished:
    /// nothing is deleted or replaced then, and the person can try again, see StoreErrorView.
    init(container: ModelContainer, secrets: any SecretStore, bundle: Bundle = .main,
         profiles: (any ProfileRepository)? = nil, preferences: (any PreferencesRepository)? = nil,
         auth: (any CaregiverAuthService)? = nil, reports: any ReportRenderer = PDFReportRenderer(),
         audioOutput: AudioOutput = .atLaunch(), defaults: UserDefaults = .standard) throws {
        let context = container.mainContext
        let profiles = profiles ?? SwiftDataProfileRepository(context: context)
        let preferences = preferences ?? SwiftDataPreferencesRepository(context: context)
        self.container = container
        self.profiles = profiles
        self.preferences = preferences
        activities = BundledActivityRepository(context: context, bundle: bundle)
        sessions = SwiftDataSessionRepository(context: context, stops: StopRecord(defaults: defaults))
        todayFeeling = SwiftDataTodayFeelingRepository(context: context)
        let board = try AACBoard.load(from: bundle)
        self.board = board
        speech = SpeechFeature { () async throws(SpeechProblem) in try await SpeechConnection.make(bundle: bundle, board: board) }
        let auth = auth ?? LocalCaregiverAuthService(secrets: secrets)
        self.auth = auth
        self.reports = reports

        let saved = try preferences.load()
        let profile = try profiles.load()
        appearance = AppearanceManager(saved: saved.appearance)

        // If a later read fails, the last known choices still count. LOOMI must not change to another voice or form of address.
        var known = AudioSettings()
        audio = LoomiAudioService(catalog: try .load(from: bundle), bundle: bundle, output: audioOutput, settings: {
            do {
                let profile = try profiles.load(), global = try preferences.load()
                known.addressForm = profile?.addressForm ?? .masculine
                known.voice = profile?.voice ?? .voice1
                known.speaksInstructions = global.spokenInstructions
                known.playsCelebrationSound = global.celebrationSound
                known.playsButtonSounds = global.buttonSounds
                known.isCalm = global.calmMode
            } catch {
                Logger.audio.error("The settings could not be read, the last known ones are used")
            }
            known.isVoiceOverRunning = UIAccessibility.isVoiceOverRunning
            known.language = L10n.isArabic ? "ar" : "en"
            return known
        })
        haptics = LoomiHaptics {
            guard audioOutput == .device, let global = try? preferences.load() else { return false }
            return LoomiHaptics.isAllowed(by: global)
        }

        let isReady = saved.setupCompleted && profile != nil
        introduction = IntroductionRecord(defaults: defaults)
        router = AppRouter(phase: isReady ? .main : introduction.isCompleted ? .onboarding : .introduction)
        // A Keychain item can outlive the app or a setup that was never finished. Both were read, so this is really a new start.
        if !isReady { try? auth.deleteAll() }
        ReportFiles.deleteAll()      // left over if the app was closed during a preview
    }

    static func live() throws -> AppDependencies {
        #if DEBUG
        if let test = try testDependencies() { return test }
        #endif
        return try AppDependencies(container: LoomiStore.onDisk(), secrets: KeychainStore(service: "com.loomi.app.caregiver"))
    }
}
