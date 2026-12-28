import AVFoundation

/// Plays one local file and returns when it ends or is stopped.
@MainActor protocol ClipPlayer: AnyObject {
    /// Returns false if the file could not be played.
    func play(_ url: URL) async -> Bool
    func stop()
}

@MainActor final class FileClipPlayer: NSObject, ClipPlayer, AVAudioPlayerDelegate {
    private(set) var player: AVAudioPlayer?
    private var waiting: CheckedContinuation<Bool, Never>?
    private let volume: Float

    init(volume: Float = 1) { self.volume = volume }

    func play(_ url: URL) async -> Bool {
        stop()
        guard let new = try? AVAudioPlayer(contentsOf: url) else { return false }
        new.delegate = self
        new.volume = volume
        player = new
        return await withCheckedContinuation { continuation in
            waiting = continuation
            if !new.play() { finish(false) }
        }
    }

    func stop() {
        player?.delegate = nil
        player?.stop()
        finish(true)
    }

    private func finish(_ played: Bool) {
        player = nil
        waiting?.resume(returning: played)
        waiting = nil
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        let ended = ObjectIdentifier(player)
        Task { @MainActor in self.ended(ended, flag) }
    }
    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        let ended = ObjectIdentifier(player)
        Task { @MainActor in self.ended(ended, false) }
    }
    private func ended(_ id: ObjectIdentifier, _ played: Bool) {
        guard let player, ObjectIdentifier(player) == id else { return }   // an older clip
        finish(played)
    }
}
