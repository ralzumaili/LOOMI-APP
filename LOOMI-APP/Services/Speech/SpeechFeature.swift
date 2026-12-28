import Foundation
import Observation

/// Decides whether the microphone button is open. The flag alone is not enough: model, map and engine must be there and fit together.
/// While the flag is off, nothing is looked for, loaded or asked.
@Observable @MainActor final class SpeechFeature {
    enum Status: Equatable { case disabled, notPrepared, unavailable(SpeechProblem), ready }

    private(set) var status: Status
    @ObservationIgnored private(set) var parts: SpeechParts?
    @ObservationIgnored private let connect: () async throws(SpeechProblem) -> SpeechParts

    init(isEnabled: Bool = FeatureAvailability.speechIntentRecognition, connect: @escaping () async throws(SpeechProblem) -> SpeechParts) {
        status = isEnabled ? .notPrepared : .disabled
        self.connect = connect
    }

    var isReady: Bool { status == .ready }

    /// When a picture board appears. Launch and activities never wait for it. After a problem it is not tried again until the next launch.
    func prepare() async {
        guard status == .notPrepared, !isPreparing else { return }
        isPreparing = true
        defer { isPreparing = false }
        do {
            parts = try await connect()
            status = .ready
        } catch {
            status = .unavailable(error)
        }
    }
    @ObservationIgnored private var isPreparing = false
}
