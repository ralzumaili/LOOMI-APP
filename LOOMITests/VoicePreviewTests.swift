import AVFoundation
import Foundation
import SwiftData
import Testing
@testable import LOOMI

/// Writes down starts and stops in their order. Every clip runs until it is stopped.
@MainActor private final class LoggingPlayer: ClipPlayer {
    var log: [String] = []
    private var current: String?
    private var waiting: CheckedContinuation<Void, Never>?
    func play(_ url: URL) async -> Bool {
        stop()
        current = url.lastPathComponent
        log.append("start " + url.lastPathComponent)
        await withCheckedContinuation { waiting = $0 }
        return true
    }
    func stop() {
        if let current { log.append("stop " + current) }
        current = nil
        waiting?.resume(); waiting = nil
    }
}

/// "Choosing a voice was silent." The app ran in English, where no line has a recording, and touching the row never played anything.
@MainActor @Suite(.serialized) struct VoicePreviewTests {
    private let player = LoggingPlayer(), container: ModelContainer
    private let one = "001_voice_sample_ar_voice1.m4a", two = "001_voice_sample_ar_voice2.m4a"
    init() throws { container = try LoomiStore.inMemory() }

    /// The rules of a release: approved recordings only, no stand-in.
    private func service(language: String = "ar") throws -> LoomiAudioService {
        LoomiAudioService(catalog: try .load(from: .main), bundle: .main, settings: { AudioSettings(voice: .voice1, speaksInstructions: false, language: language) },
                          clips: player, effects: SilentPlayer(), session: NoAudioSession())
    }
    private func setup(_ audio: LoomiAudioService) -> OnboardingViewModel {
        OnboardingViewModel(profiles: SwiftDataProfileRepository(context: container.mainContext), preferences: SwiftDataPreferencesRepository(context: container.mainContext),
                            auth: LocalCaregiverAuthService(secrets: FakeSecrets(), rounds: 1_000), audio: audio, finished: {})
    }
    /// Lets the tasks that were started run as far as they can.
    private func settle() async { for _ in 0..<50 { await Task.yield() } }

    @Test(arguments: ["ar", "en"]) func choosingInSetupPlaysTheRightSampleInEveryLanguage(language: String) async throws {
        let model = setup(try service(language: language))
        model.choose(.voice1); await settle()
        #expect(player.log == ["start " + one] && model.voice == .voice1)
        model.choose(.voice2); await settle()
        #expect(player.log == ["start " + one, "stop " + one, "start " + two] && model.voice == .voice2)
    }
    @Test func quickTapsPlayOnlyTheLastVoice() async throws {
        let model = setup(try service())
        model.choose(.voice1); model.choose(.voice2); model.choose(.voice1); model.choose(.voice2)
        await settle()
        #expect(player.log == ["start " + two])
    }
    @Test func leavingRightAfterTheTapStaysSilent() async throws {
        let audio = try service(), model = setup(audio)
        model.start(); model.name = "Test"; model.next(from: .name); model.addressForm = .feminine; model.next(from: .address)
        model.choose(.voice2); model.next(from: .voice)
        await settle()
        #expect(player.log.isEmpty && model.path.last == .createPIN)
        model.back(); model.choose(.voice1); await settle(); model.back()
        #expect(player.log == ["start " + one, "stop " + one])
        #expect(model.addressForm == .feminine, "the voice does not change the form of address")
    }
    @Test func theProfilePlaysAndSavesTheVoice() async throws {
        let profiles = SwiftDataProfileRepository(context: container.mainContext)
        try profiles.create(name: "Test", addressForm: .feminine, voice: .voice1)
        let model = ProfileViewModel(profiles: profiles, audio: try service(language: "en"))
        model.choose(.voice2); await settle()
        #expect(player.log == ["start " + two])
        #expect(try profiles.load()?.voice == .voice2 && profiles.load()?.addressForm == .feminine)
        model.preview(.voice1); await settle()
        #expect(try profiles.load()?.voice == .voice2, "listening does not choose")
        model.stopPreview()
        #expect(player.log.last == "stop " + one)
    }
    /// What LOOMI says after setup uses the voice that was chosen there.
    @Test func laterLinesUseTheChosenVoice() async throws {
        let profiles = SwiftDataProfileRepository(context: container.mainContext)
        try profiles.create(name: "Test", addressForm: .feminine, voice: .voice2)
        let audio = LoomiAudioService(catalog: try .load(from: .main), bundle: .main, settings: {
            let saved = try? profiles.load()
            return AudioSettings(addressForm: saved?.addressForm ?? .masculine, voice: saved?.voice ?? .voice1)
        }, clips: player, effects: SilentPlayer(), session: NoAudioSession())
        audio.speak([("adl01_step04", .automaticInstruction)]); await settle()
        #expect(player.log == ["start 014_adl01_step04_ar_f_voice2.m4a"])
        audio.stop()
    }
    /// The 33 ms in the console: "ended" of voice 1 was written after voice 2 had begun. That is only the note of a task that wakes up later.
    /// Here are the real players, at volume zero: when the second one is running, the first one has already stopped.
    @Test func twoRealPlayersNeverSoundTogether() async throws {
        let real = FileClipPlayer(volume: 0)
        let first = try #require(Bundle.main.url(forResource: one, withExtension: nil)), second = try #require(Bundle.main.url(forResource: two, withExtension: nil))
        let a = Task { await real.play(first) }
        try await Task.sleep(for: .milliseconds(200))
        let old = try #require(real.player)
        #expect(old.isPlaying && old.url == first)
        let b = Task { await real.play(second) }
        for _ in 0..<200 where real.player === old || real.player == nil { await Task.yield() }
        let new = try #require(real.player)
        #expect(new !== old && !old.isPlaying && new.url == second)
        try await Task.sleep(for: .milliseconds(100))
        #expect(new.isPlaying && !old.isPlaying && new.currentTime > 0)
        real.stop()
        #expect(!new.isPlaying)
        _ = await (a.value, b.value)
    }
}
