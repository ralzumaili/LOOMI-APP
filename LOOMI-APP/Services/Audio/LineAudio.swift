import Foundation

/// Why a line is spoken. It decides which settings may silence it, see `LoomiAudioService.mayPlay`.
enum AudioPurpose { case automaticInstruction, requestedInstruction, communication, sample }

/// One line of a row: its cue ID in loomi_audio_catalog.json, and why it is spoken.
typealias SpokenLine = (lineID: String, purpose: AudioPurpose)

/// What Home and the picture boards need from the audio service. The unit tests put a silent one in its place.
@MainActor protocol LineAudio: AnyObject {
    /// One after the other. A new row, or `stop()`, ends the one before.
    func play(inOrder lines: [SpokenLine]) async
    func stop()
}

extension LineAudio {
    /// Starts a row and does not wait for its end.
    func speak(_ lines: [SpokenLine]) { Task { await play(inOrder: lines) } }
}

/// What a running activity needs in addition.
@MainActor protocol ActivityAudio: LineAudio {
    var onInterruption: (() -> Void)? { get set }
    var onHeadphonesRemoved: (() -> Void)? { get set }
    /// The chime and the sentence together. Without a line only the chime.
    func playCompletion(lineID: String?) async
    func playButtonSound()
}

extension LoomiAudioService: ActivityAudio {}
