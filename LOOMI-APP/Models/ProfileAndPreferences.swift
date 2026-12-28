import Foundation
import SwiftData

@Model final class BeneficiaryProfile {
    var name: String
    var addressFormRaw: String
    var voiceRaw: String
    var createdAt: Date

    init(name: String, addressForm: AddressForm, voice: VoiceOption, createdAt: Date = .now) {
        self.name = name
        self.addressFormRaw = addressForm.rawValue
        self.voiceRaw = voice.rawValue
        self.createdAt = createdAt
    }
    var addressForm: AddressForm {
        get { AddressForm(rawValue: addressFormRaw) ?? .masculine }
        set { addressFormRaw = newValue.rawValue }
    }
    var voice: VoiceOption {
        get { VoiceOption(rawValue: voiceRaw) ?? .voice1 }
        set { voiceRaw = newValue.rawValue }
    }
}

@Model final class CaregiverPreferences {
    var setupCompleted: Bool = false
    var appearanceRaw: String = AppearanceOption.dark.rawValue
    var calmMode: Bool = false
    var spokenInstructions: Bool = true
    var buttonSounds: Bool = false
    var celebrationSound: Bool = true
    var vibration: Bool = true
    var showTimer: Bool = true

    init() {}
    var appearance: AppearanceOption {
        get { AppearanceOption(rawValue: appearanceRaw) ?? .dark }
        set { appearanceRaw = newValue.rawValue }
    }
}

@Model final class ActivitySetting {
    @Attribute(.unique) var activityID: String
    var isEnabled: Bool = true
    var caregiverOrder: Int?
    var spokenInstructions: Bool = true
    var showTimer: Bool = true
    var timerSeconds: Int = 120

    init(activityID: String) { self.activityID = activityID }
}
