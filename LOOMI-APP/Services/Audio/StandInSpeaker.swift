import AVFoundation

/// Speaks a text while a recording is missing. For development only. Works on the device, without a network.
@MainActor protocol StandInSpeaker: AnyObject {
    func speak(_ text: String, language: String) async -> Bool
    func stop()
}

#if DEBUG
/// The system voice. It cannot show the difference between Voice 1 and Voice 2.
@MainActor final class SystemStandInSpeaker: NSObject, StandInSpeaker, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private var waiting: CheckedContinuation<Bool, Never>?

    override init() { super.init(); synthesizer.delegate = self }

    func speak(_ text: String, language: String) async -> Bool {
        stop()
        guard let voice = AVSpeechSynthesisVoice(language: language) else { return false }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        current = utterance
        return await withCheckedContinuation { continuation in
            waiting = continuation
            synthesizer.speak(utterance)
        }
    }

    func stop() {
        current = nil
        synthesizer.stopSpeaking(at: .immediate)
        waiting?.resume(returning: true)
        waiting = nil
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let ended = ObjectIdentifier(utterance)
        Task { @MainActor in
            guard let current = self.current, ObjectIdentifier(current) == ended else { return }
            self.stop()
        }
    }
}
#endif
