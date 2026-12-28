import Foundation

/// The interfaces of the Speech and Intent Recognition Engine. The team builds the engine behind them, nothing here recognises anything.
/// Rules for every implementation: on the device only, nothing recorded or kept, no words in a log, no guess about a feeling from the tone.
/// See Documentation/Speech and Intent Integration.md.

/// Everything that can go wrong. The person never sees a reason: each of them leads to the pictures.
enum SpeechProblem: Error, Equatable, CaseIterable {
    // Before listening. The microphone button stays locked.
    case modelMissing, modelNotUsable, mapMissing, mapNotUsable, engineNotConnected
    // While somebody uses it.
    case notAllowed, notAvailable, nothingHeard, notUnderstood, tookTooLong
}

/// What a model answers: one label of the team's taxonomy and how sure it is, 0 to 1.
struct IntentPrediction: Equatable, Sendable {
    let label: String
    let confidence: Double
}

/// From the microphone to one intent. `TalkSession` knows only this, so the kind of model can still change:
/// a text model uses `SpokenTextEngine`, a model that takes sound directly implements this protocol itself.
@MainActor protocol IntentRecognitionEngine: AnyObject {
    /// Opens the microphone, and closes it before it calls `whenHeard`. Then it finds the intent.
    func recognize(whenHeard: @escaping @MainActor () -> Void) async throws(SpeechProblem) -> IntentPrediction
    /// The person is done speaking: close the microphone and go on with what was heard.
    func finishListening()
    /// Close the microphone and forget everything.
    func cancel()
}

/// Sound to words.
@MainActor protocol SpeechRecognitionService: AnyObject {
    func transcribe() async throws(SpeechProblem) -> String
    func finishListening()
    func cancel()
}

/// Words to an intent.
@MainActor protocol IntentClassificationService: AnyObject {
    func classify(_ words: String) async throws(SpeechProblem) -> IntentPrediction
}

/// Puts the two services in a row. For a model that reads text.
@MainActor final class SpokenTextEngine: IntentRecognitionEngine {
    private let speech: any SpeechRecognitionService
    private let intents: any IntentClassificationService
    init(speech: any SpeechRecognitionService, intents: any IntentClassificationService) {
        self.speech = speech
        self.intents = intents
    }

    func recognize(whenHeard: @escaping @MainActor () -> Void) async throws(SpeechProblem) -> IntentPrediction {
        let words = try await speech.transcribe().trimmingCharacters(in: .whitespacesAndNewlines)
        whenHeard()
        guard !words.isEmpty else { throw .nothingHeard }
        return try await intents.classify(words)
    }
    func finishListening() { speech.finishListening() }
    func cancel() { speech.cancel() }
}

enum SpeechPermission: Equatable { case notAsked, allowed, denied }

/// Microphone, and speech recognition if the engine needs it. Asked only after a tap on the microphone, never at launch.
/// There is no implementation yet: code that can ask also needs the permission texts in Info.plist, and the app must not have them before the feature is open.
@MainActor protocol SpeechPermissionService: AnyObject {
    var current: SpeechPermission { get }
    func request() async -> SpeechPermission
}
