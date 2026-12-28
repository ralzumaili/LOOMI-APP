import Foundation
import Observation

enum OnboardingRoute: Int, Hashable, CaseIterable { case name = 1, address, voice, createPIN, confirmPIN }

/// Holds the choices in memory. Nothing is saved before both PINs match.
@Observable @MainActor final class OnboardingViewModel {
    var path: [OnboardingRoute] = []
    var name = ""
    var addressForm: AddressForm?
    private(set) var voice: VoiceOption?
    var firstPIN = "" { didSet { if firstPIN.count == PINInput.length, firstPIN != oldValue { openConfirm() } } }
    var secondPIN = ""
    private(set) var pinsDiffer = false
    private(set) var isSaving = false
    var savingFailed = false

    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let preferences: any PreferencesRepository
    @ObservationIgnored private let auth: any CaregiverAuthService
    @ObservationIgnored private let audio: LoomiAudioService?
    @ObservationIgnored private let haptics: LoomiHaptics?
    @ObservationIgnored private let finished: () -> Void

    init(profiles: any ProfileRepository, preferences: any PreferencesRepository, auth: any CaregiverAuthService,
         audio: LoomiAudioService?, haptics: LoomiHaptics? = nil, finished: @escaping () -> Void) {
        self.profiles = profiles
        self.preferences = preferences
        self.auth = auth
        self.audio = audio
        self.haptics = haptics
        self.finished = finished
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    func canContinue(from route: OnboardingRoute) -> Bool {
        switch route {
        case .name: !trimmedName.isEmpty
        case .address: addressForm != nil
        case .voice: voice != nil
        case .createPIN, .confirmPIN: false      // the fourth digit continues
        }
    }

    func start() { path = [.name] }

    func next(from route: OnboardingRoute) {
        guard canContinue(from: route), path.last == route, let following = OnboardingRoute(rawValue: route.rawValue + 1) else { return }
        audio?.stop()
        firstPIN = ""
        path.append(following)
    }

    func back() {
        guard !isSaving, !path.isEmpty else { return }
        audio?.stop()
        path.removeLast()
        firstPIN = ""
        secondPIN = ""
        pinsDiffer = false
    }

    /// Marks the voice and plays its sample at once. It is saved with everything else, after both PINs match.
    func choose(_ voice: VoiceOption) {
        if self.voice != voice { haptics?.play(.selection) }
        self.voice = voice
        preview(voice)
    }
    func preview(_ voice: VoiceOption) { audio?.preview(voice) }

    /// A key of the PIN pages. It counts only for the page in front, so a double tap on the fourth digit does not begin the next page.
    func press(_ key: PINKey, on route: OnboardingRoute) {
        guard path.last == route, !isSaving else { return }
        switch route {
        case .createPIN: firstPIN = PINInput.apply(key, to: firstPIN)
        case .confirmPIN: secondPIN = PINInput.apply(key, to: secondPIN)
        default: break
        }
    }

    private func openConfirm() {
        guard path.last == .createPIN else { return }
        secondPIN = ""
        pinsDiffer = false
        path.append(.confirmPIN)
    }

    /// Call after every change of the second PIN.
    func secondPINChanged() async {
        if !secondPIN.isEmpty { pinsDiffer = false }
        guard secondPIN.count == PINInput.length, !isSaving else { return }
        guard secondPIN == firstPIN else {
            secondPIN = ""
            pinsDiffer = true
            return
        }
        await save()
    }

    /// First the PIN, then the profile, then "setup finished". If one fails, setup is not finished and no PIN stays behind.
    func save() async {
        guard let addressForm, let voice, !trimmedName.isEmpty, !isSaving else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            try await auth.setPIN(firstPIN)
            try profiles.create(name: trimmedName, addressForm: addressForm, voice: voice)
            let saved = try preferences.load()
            saved.setupCompleted = true
            do { try preferences.save() } catch { saved.setupCompleted = false; throw error }
        } catch {
            try? auth.deleteAll()
            secondPIN = ""
            savingFailed = true
            return
        }
        firstPIN = ""
        secondPIN = ""
        finished()
    }
}
