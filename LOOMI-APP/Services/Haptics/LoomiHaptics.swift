import Observation
import SwiftUI

/// The four moments that are felt. Nothing else in the app vibrates.
enum HapticKind: Equatable {
    /// Done on a step that is not the last one.
    case step
    /// The whole activity is done.
    case completed
    /// A picture of the board, or a LOOMI voice, was chosen.
    case selection
    /// A wrong caregiver PIN. Soft, because it is not a failure of the person.
    case gentleError

    var feedback: SensoryFeedback {
        switch self {
        case .step: .impact(weight: .light)
        case .completed: .success
        case .selection: .selection
        case .gentleError: .impact(flexibility: .soft, intensity: 0.6)
        }
    }
}

/// The one place that decides about vibration. View models say what happened, `loomiHaptics` lets it be felt.
/// A silent or muted launch, so every automated test, never vibrates: AppDependencies makes `isAllowed` false for it.
@Observable @MainActor final class LoomiHaptics {
    /// The number makes two equal moments, one after the other, two events.
    struct Event: Equatable { let kind: HapticKind, number: Int }
    private(set) var last: Event?
    @ObservationIgnored private let isAllowed: () -> Bool

    /// - Parameter isAllowed: asked again for every event, so a changed setting applies at once.
    init(isAllowed: @escaping () -> Bool) { self.isAllowed = isAllowed }

    /// The vibration setting, and never in Calm Mode.
    static func isAllowed(by preferences: CaregiverPreferences) -> Bool { preferences.vibration && !preferences.calmMode }

    func play(_ kind: HapticKind) {
        guard isAllowed() else { return }
        last = Event(kind: kind, number: (last?.number ?? 0) + 1)
    }
}

extension View {
    /// Once for the beneficiary's side and setup, and once for the caregiver area that lies over it. `isInFront` keeps an event from being felt twice.
    func loomiHaptics(_ haptics: LoomiHaptics, isInFront: Bool = true) -> some View {
        sensoryFeedback(trigger: haptics.last) { _, new in isInFront ? new?.kind.feedback : nil }
    }
}
