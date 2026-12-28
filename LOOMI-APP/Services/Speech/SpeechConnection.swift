import Foundation

/// What the feature needs, once everything is there.
@MainActor struct SpeechParts {
    let engine: any IntentRecognitionEngine
    let permission: any SpeechPermissionService
    let map: IntentMap
}

/// The one place where the team's engine joins the app. It runs only if the feature flag is on.
/// Any problem leaves the microphone locked and the rest of LOOMI as it is.
@MainActor enum SpeechConnection {
    /// The name of the Core ML model in the app bundle. To be confirmed by the team.
    static let modelName = "LoomiIntentClassifier"

    static func make(bundle: Bundle, board: AACBoard) async throws(SpeechProblem) -> SpeechParts {
        guard bundle.url(forResource: modelName, withExtension: "mlmodelc") != nil else { throw .modelMissing }
        _ = try IntentMap.load(from: bundle, board: board)
        // Connect here: load the model, make the engine and the permission service, and return SpeechParts.
        throw .engineNotConnected
    }
}
