import Foundation

// What an activity is. All of it comes from JSON files in the app, so a new activity needs files and texts, but no new screen.
// See "Add an activity" in Documentation/Architecture Guide.md.

enum Availability: String, Codable { case implemented, comingSoon }

/// One entry of activities.json.
struct ActivityDefinition: Codable, Identifiable, Equatable {
    let activityID: String
    let defaultOrder: Int
    let availability: Availability
    let nameKey: String
    let iconAsset: String?
    let stepsFile: String?
    var id: String { activityID }
}

/// The steps file of one activity, for example brushing_teeth_steps.json.
struct ActivityContent: Decodable, Equatable {
    /// The timer that some steps share. A step takes part with `timerGroup`.
    struct TimerGroup: Decodable, Equatable {
        let id: String
        let defaultSeconds: Int
        /// The durations a caregiver can choose.
        let allowedSeconds: [Int]
        /// Texts: the setting, its explanation, and what is announced when the time is over.
        let nameKey: String
        let noteKey: String
        let finishedKey: String
    }
    /// Texts of the page where a caregiver reads the steps.
    struct Review: Decodable, Equatable {
        let openKey: String
        let titleKey: String
    }
    /// The last screen, after every step is marked.
    struct Completion: Decodable, Equatable {
        let messageKey: String
        let imageAsset: String
        let audioLineID: String
    }
    let steps: [ActivityStep]
    let timerGroups: [TimerGroup]
    let completion: Completion
    let review: Review

    /// A session has one timer, so an activity has one group at most.
    var timer: TimerGroup? { timerGroups.first }
}

/// A text in the two forms of address, as keys of Localizable.xcstrings.
struct FormKeys: Codable, Equatable {
    let masculine: String
    let feminine: String
    func text(for form: AddressForm) -> String { L10n.string(form == .masculine ? masculine : feminine) }
}

struct ActivityStep: Codable, Identifiable, Equatable {
    /// What VoiceOver says about the picture.
    struct ImageDescription: Codable, Equatable {
        let ar: String, en: String
        var text: String { L10n.isArabic ? ar : en }
    }
    /// How a picture or a clip sits in its card. Without a value it is whole.
    enum Placement: String, Codable {
        case whole          // complete, above the controls
        case closeUp        // runs out at the lower edge of the card
        case edgeToEdge     // as wide as the card
    }
    let stepID: String
    let number: Int
    let imageAsset: String
    let imagePlacement: Placement?
    /// A silent clip of the same step, a .mov in the app. The picture takes its place with Reduce Motion, in Calm Mode and if the clip cannot play.
    let videoAsset: String?
    let videoPlacement: Placement?
    let instructionKeys: FormKeys
    let shortNameKey: String
    let imageDescription: ImageDescription
    /// Only where the clip shows something else than the picture: all of LOOMI, not just the hands.
    let videoDescription: ImageDescription?
    let audioLineID: String
    let timerGroup: String?
    var id: String { stepID }
}
