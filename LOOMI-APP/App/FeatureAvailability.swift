/// Features that are in the design but not open yet. This is the only place that decides it, for every build.
/// There is no launch argument, setting or link that can change it.
enum FeatureAvailability {
    /// Speech and Intent Recognition, "Talk to LOOMI". Architecture prepared, model under development, feature disabled.
    /// Off: the microphone is shown with a lock, and nothing of Services/Speech is looked for, loaded or asked.
    /// On: SpeechFeature opens the lock only if the model, the map and the engine are really there.
    /// Before it is set to true: Documentation/Speech and Intent Integration.md.
    static let speechIntentRecognition = false
}
