import Foundation

/// The app settings and the settings of one activity together, for the steps. The sounds are decided in AudioSettings, vibration in LoomiHaptics.
struct EffectiveSettings: Equatable {
    let speaksInstructions: Bool
    let showsTimer: Bool
    let reducesMotion: Bool

    init(global: CaregiverPreferences, activity: ActivitySetting, systemReduceMotion: Bool) {
        speaksInstructions = global.spokenInstructions && activity.spokenInstructions
        showsTimer = global.showTimer && activity.showTimer
        reducesMotion = global.calmMode || systemReduceMotion
    }
}
