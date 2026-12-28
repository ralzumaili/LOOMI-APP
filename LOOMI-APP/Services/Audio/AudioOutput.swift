import AVFoundation
import OSLog

/// Where LOOMI's sound goes. A normal launch and every release use the device.
/// Tests and quiet demonstrations use `silent`: the same rules run, but no player and no audio session is ever touched,
/// so other audio on the Mac or the device is never interrupted.
/// `muted` is for one test in the simulator: the real player, session and lengths, at volume zero.
enum AudioOutput: Equatable {
    case device, silent, muted

    /// The choice at launch. The arguments are read in Debug builds only, so a release can never be silent by accident.
    static func atLaunch(arguments: [String] = ProcessInfo.processInfo.arguments,
                         environment: [String: String] = ProcessInfo.processInfo.environment) -> AudioOutput {
        #if DEBUG
        if arguments.contains("-loomiMuted") { return .muted }
        let isTest = environment["XCTestConfigurationFilePath"] != nil
        let silencing = ["-loomiTest", "-loomiStore", "-loomiSilent"]
        if isTest || arguments.contains(where: silencing.contains) { return .silent }
        #endif
        return .device
    }

    @MainActor func makePlayer() -> any ClipPlayer {
        switch self {
        case .device: FileClipPlayer()
        case .silent: SilentPlayer()
        case .muted: FileClipPlayer(volume: 0)
        }
    }
    @MainActor func makeSession() -> any AudioSessionControl {
        switch self {
        case .device, .muted: SystemAudioSession()
        case .silent: NoAudioSession()
        }
    }
    /// The system voice reads a line whose recording is missing. Development only: a release says nothing instead.
    @MainActor func makeStandIn() -> (any StandInSpeaker)? {
        #if DEBUG
        switch self {
        case .device: return SystemStandInSpeaker()
        case .silent, .muted: return SilentPlayer()
        }
        #else
        return nil
        #endif
    }
}

/// Takes and gives back the shared audio session.
@MainActor protocol AudioSessionControl: AnyObject {
    func activate()
    func deactivate()
}

@MainActor final class SystemAudioSession: AudioSessionControl {
    func activate() {
        #if os(iOS)
        let session = AVAudioSession.sharedInstance()
        // .playback: the picture board is heard with the ring switch off. Other audio gets quieter meanwhile.
        do {
            try session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
            try session.setActive(true)
        } catch {
            Logger.audio.error("The audio session could not start: \(error.localizedDescription, privacy: .public)")
        }
        #endif
    }
    func deactivate() {
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

@MainActor final class NoAudioSession: AudioSessionControl {
    func activate() {}
    func deactivate() {}
}

/// Behaves like a short line without making a sound, so screens that wait for the end of a line still go on.
@MainActor final class SilentPlayer: ClipPlayer, StandInSpeaker {
    private let length: Duration
    private var running: Task<Void, Never>?
    init(length: Duration = .milliseconds(300)) { self.length = length }

    func play(_ url: URL) async -> Bool { await pretend(); return true }
    func speak(_ text: String, language: String) async -> Bool { await pretend(); return true }
    func stop() { running?.cancel(); running = nil }

    private func pretend() async {
        stop()
        let line = Task { [length] in _ = try? await Task.sleep(for: length) }
        running = line
        await line.value
    }
}

extension Logger {
    /// Never a person's name, and in a release never which cue was asked for.
    static let audio = Logger(subsystem: "LOOMI", category: "audio")
}
