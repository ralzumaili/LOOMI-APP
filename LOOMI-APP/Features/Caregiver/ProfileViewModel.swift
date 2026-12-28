import SwiftUI

/// Name, form of address and voice. Each is saved on its own, and none changes another.
@Observable @MainActor final class ProfileViewModel {
    var name = ""
    private(set) var addressForm: AddressForm?
    private(set) var voice: VoiceOption?
    private(set) var savingFailed = false

    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let audio: LoomiAudioService?
    @ObservationIgnored private let haptics: LoomiHaptics?

    init(profiles: any ProfileRepository, audio: LoomiAudioService?, haptics: LoomiHaptics? = nil) {
        self.profiles = profiles
        self.audio = audio
        self.haptics = haptics
        show()
        savingFailed = voice == nil      // there is always a profile here, so it could not be read
    }

    private func show() {
        let saved = try? profiles.load()
        name = saved?.name ?? ""
        addressForm = saved?.addressForm
        voice = saved?.voice
    }

    /// When the field is left. An empty name is not saved: the old one comes back.
    func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed != (try? profiles.load())?.name else { return show() }
        save { $0.name = trimmed }
    }
    func choose(_ form: AddressForm) { save { $0.addressForm = form } }
    /// Saves the voice and plays its sample at once. From now on LOOMI speaks with it.
    func choose(_ voice: VoiceOption) {
        if self.voice != voice { haptics?.play(.selection) }
        save { $0.voice = voice }
        preview(voice)
    }
    func preview(_ voice: VoiceOption) { audio?.preview(voice) }
    func stopPreview() { audio?.stop() }

    private func save(_ change: (BeneficiaryProfile) -> Void) {
        do {
            guard let profile = try profiles.load() else { throw CocoaError(.fileNoSuchFile) }
            change(profile)
            try profiles.save()
            savingFailed = false
        } catch {
            savingFailed = true
        }
        show()
    }
}
