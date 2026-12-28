import AVFoundation
import Foundation
import Testing
import SwiftData
@testable import LOOMI

private let resources = Bundle.main

/// Remembers what was played. `hold` keeps a clip running until stop().
@MainActor private final class FakeClips: ClipPlayer {
    var played: [String] = []
    var hold: Set<String> = []
    var broken: Set<String> = []
    var turns = 0
    var isPlaying: Bool { waiting != nil }
    private var waiting: CheckedContinuation<Void, Never>?
    func play(_ url: URL) async -> Bool {
        stop()
        played.append(url.lastPathComponent)
        if broken.contains(url.lastPathComponent) { return false }
        if hold.contains(url.lastPathComponent) { await withCheckedContinuation { waiting = $0 } }
        return true
    }
    func stop() { waiting?.resume(); waiting = nil }
}
@MainActor private final class FakeSpeaker: StandInSpeaker {
    var spoken: [String] = []
    func speak(_ text: String, language: String) async -> Bool { spoken.append(text); return true }
    func stop() {}
}

@MainActor private final class FakeSession: AudioSessionControl {
    var log: [String] = []
    func activate() { log.append("on") }
    func deactivate() { log.append("off") }
}

/// A bundle folder with empty files, and a catalog in which every file is accepted, or none.
private func world(accepted: Bool = true) throws -> (AudioCatalog, Bundle) {
    let url = try #require(resources.url(forResource: "loomi_audio_catalog", withExtension: "json"))
    let json = try String(contentsOf: url, encoding: .utf8)
        .replacingOccurrences(of: "\"accepted\": \(!accepted)", with: "\"accepted\": \(accepted)")
    let catalog = try JSONDecoder().decode(AudioCatalog.self, from: Data(json.utf8))
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".bundle")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for name in catalog.lines.flatMap(\.files).map(\.name) + ["sfx_celebration.caf", "sfx_button.caf"] {
        try Data().write(to: folder.appending(path: name))
    }
    return (catalog, try #require(Bundle(url: folder)))
}
private func plain(_ text: String) -> String {
    String(String.UnicodeScalarView(text.unicodeScalars.filter { !(0x064B...0x0652).contains($0.value) && $0.value != 0x0670 }))
}

@Suite struct CatalogTests {
    let catalog: AudioCatalog
    init() throws { catalog = try .load(from: resources) }

    @Test func hasEveryLineAndFileOfRevB() {
        #expect(catalog.lines.count == 91)
        let names = catalog.lines.flatMap(\.files).map(\.name)
        #expect(names.count == 304 && Set(names).count == 304)
        #expect(catalog.lines.flatMap(\.files).allSatisfy { $0.locale == "ar-SA" })
    }
    @Test func everyMixOfFormAndVoiceHasAFile() {
        for line in catalog.lines { for form in AddressForm.allCases { for voice in VoiceOption.allCases {
            let file = line.file(form: form, voice: voice)
            #expect(file?.voice == voice && file?.name.hasSuffix("_\(voice.rawValue).m4a") == true, "\(line.id)")
            #expect(file?.form == .shared || file?.form.rawValue == form.rawValue, "\(line.id)")
        } } }
    }
    @Test func revBWordsAreInPlace() throws {
        for line in catalog.lines {
            #expect(!plain(line.text.masculine + line.text.feminine).contains("الله"), "\(line.id)")
            #expect(!line.text.feminine.contains("كفو") && !line.text.masculine.contains("برافو"), "\(line.id)")
        }
        let kafu = try #require(catalog.line("praise_kafu"))
        #expect(kafu.file(form: .masculine, voice: .voice1)?.name == "023_praise_kafu_ar_m_voice1.m4a")
        #expect(kafu.file(form: .feminine, voice: .voice2)?.name == "023_praise_bravo_ar_f_voice2.m4a")
        #expect(catalog.line("praise_mashaallah")?.file(form: .feminine, voice: .voice1)?.name == "030_praise_great_effort_ar_f_voice1.m4a")
        #expect(plain(catalog.line("adl01_complete")?.text.feminine ?? "") == "برافو! خلصتي تفريش أسنانك!")
    }
    @Test func praiseLinesExistAndMayPlay() {
        #expect(PraiseRule.mvpLines.count == 11 && PraiseRule.mvpLines.allSatisfy { catalog.line($0)?.use == .mvp })
    }
}

@Suite struct RuleTests {
    var riyadh: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Riyadh")!; return c }
    func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        riyadh.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    @Test func greetingFollowsTheClock() {
        for (hour, minute, id) in [(4, 59, "night"), (5, 0, "morning"), (11, 59, "morning"), (12, 0, "evening"), (19, 59, "evening"), (20, 0, "night"), (0, 0, "night")] {
            #expect(GreetingRule.lineID(at: at(23, hour, minute), calendar: riyadh) == "home_greeting_" + id)
        }
    }
    @Test func greetsOnceAndAgainOnANewDay() {
        var rule = GreetingRule()
        #expect(rule.next(now: at(23, 9, 0), calendar: riyadh) == "home_greeting_morning")
        #expect(rule.next(now: at(23, 21, 0), calendar: riyadh) == nil)
        #expect(rule.next(now: at(24, 9, 0), calendar: riyadh) == "home_greeting_morning")
    }
    @Test func praiseIsNotAfterEveryTapAndDoesNotRepeat() {
        var rule = PraiseRule()
        #expect((1...10).filter { rule.next(markedSteps: $0, totalSteps: 10) != nil } == [3, 6, 9])
        var every = PraiseRule(everySteps: 1)
        let row = (1...110).compactMap { every.next(markedSteps: $0, totalSteps: 1000) }
        #expect(zip(row, row.dropFirst()).allSatisfy { $0 != $1 })
        #expect(Set(row.prefix(11)).count == 11)
        #expect(every.next(markedSteps: 10, totalSteps: 10) == nil)
    }
}

/// One after the other: the interruption test posts a real system notification, and every audio service in the process hears it.
@MainActor @Suite(.serialized) struct ServiceTests {
    private let clips = FakeClips(), effects = FakeClips(), speaker = FakeSpeaker(), session = FakeSession()
    private final class Box { var value = AudioSettings() }
    private let box = Box()

    private func service(standIn: Bool = false) throws -> LoomiAudioService {
        let (catalog, bundle) = try world()
        return LoomiAudioService(catalog: catalog, bundle: bundle, settings: { [box] in box.value }, clips: clips, effects: effects, session: session, standIn: standIn ? speaker : nil)
    }

    @Test func voiceAndFormAreSeparateChoices() async throws {
        let audio = try service()
        box.value.addressForm = .feminine; box.value.voice = .voice2
        #expect(await audio.play(lineID: "adl01_step04", purpose: .automaticInstruction))
        box.value.addressForm = .masculine
        #expect(await audio.play(lineID: "adl01_step04", purpose: .automaticInstruction))
        #expect(await audio.preview(.voice1).value)
        #expect(clips.played == ["014_adl01_step04_ar_f_voice2.m4a", "014_adl01_step04_ar_m_voice2.m4a", "001_voice_sample_ar_voice1.m4a"])
    }
    @Test func settingsStopOnlyAutomaticSpeech() async throws {
        let audio = try service()
        for change in [{ $0.speaksInstructions = false }, { $0.isVoiceOverRunning = true }] as [(inout AudioSettings) -> Void] {
            box.value = AudioSettings(); change(&box.value)
            #expect(await !audio.play(lineID: "adl01_step01", purpose: .automaticInstruction))
            #expect(await audio.play(lineID: "adl01_step01", purpose: .requestedInstruction))
            #expect(await audio.play(lineID: "aac_stop", purpose: .communication))
        }
    }
    @Test func linesOnHoldNeverPlay() async throws {
        let audio = try service(standIn: true)
        for id in ["aac_support_happy", "aac_call_mom", "activity_pause", "talk_prompt", "unknown"] {
            #expect(await !audio.play(lineID: id, purpose: .communication), "\(id)")
        }
        box.value.includesTalk = true
        #expect(await audio.play(lineID: "talk_prompt", purpose: .automaticInstruction))
        #expect(speaker.spoken.isEmpty)
    }
    @Test func nothingPlaysWhileTheMicrophoneIsOpen() async throws {
        let audio = try service(standIn: true)
        audio.isListening = true
        #expect(await !audio.play(lineID: "aac_stop", purpose: .communication))
        audio.isListening = false
        #expect(await audio.play(lineID: "aac_stop", purpose: .communication))
    }
    @Test func otherLanguagesStaySilentAndNoOtherVoiceStepsIn() async throws {
        let audio = try service(standIn: true)
        box.value.language = "en"
        #expect(await !audio.play(lineID: "aac_stop", purpose: .communication))
        #expect(clips.played.isEmpty && speaker.spoken.isEmpty && session.log.isEmpty)
        // Voice 2 is missing: a release says nothing. It never plays Voice 1 instead.
        let (catalog, bundle) = try world()
        try FileManager.default.removeItem(at: bundle.bundleURL.appending(path: "084_aac_stop_ar_voice2.m4a"))
        let release = LoomiAudioService(catalog: catalog, bundle: bundle, settings: { AudioSettings(voice: .voice2) }, clips: clips, effects: effects, session: session)
        #expect(await !release.play(lineID: "aac_stop", purpose: .communication))
        #expect(clips.played.isEmpty && session.log.isEmpty)
    }
    @Test func theSessionIsTakenOnceAndGivenBack() async throws {
        let audio = try service()
        await audio.play(inOrder: [("praise_kafu", .automaticInstruction), ("adl01_step04", .automaticInstruction)])
        #expect(session.log == ["on", "off"])
        audio.stop()
        #expect(session.log == ["on", "off"])
    }
    /// Development builds let the team hear new recordings. A release waits until somebody has listened.
    @Test func onlyDevelopmentPlaysUnreviewedRecordings() async throws {
        let (catalog, bundle) = try world(accepted: false)
        for (plays, count) in [(false, 0), (true, 1)] {
            let audio = LoomiAudioService(catalog: catalog, bundle: bundle, settings: { AudioSettings() }, clips: clips, effects: effects, session: session, playsUnreviewed: plays)
            #expect(await audio.play(lineID: "aac_stop", purpose: .communication) == plays)
            #expect(clips.played.count == count)
        }
    }
    @Test func anInterruptionStopsTheLineAndItDoesNotComeBack() async throws {
        let audio = try service()
        clips.hold = ["014_adl01_step04_ar_m_voice1.m4a"]
        var interruptions = 0
        audio.onInterruption = { interruptions += 1 }
        let line = Task { await audio.play(inOrder: [("adl01_step04", .automaticInstruction), ("adl01_step05", .automaticInstruction)]) }
        while clips.played.isEmpty { await Task.yield() }
        for type in [AVAudioSession.InterruptionType.began, .ended] {
            NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [AVAudioSessionInterruptionTypeKey: type.rawValue])
        }
        await line.value
        #expect(interruptions == 1 && clips.played.count == 1 && session.log.last == "off")
    }
    @Test func praiseFinishesBeforeTheInstruction() async throws {
        let audio = try service()
        await audio.play(inOrder: [("praise_kafu", .automaticInstruction), ("adl01_step04", .automaticInstruction)])
        #expect(clips.played == ["023_praise_kafu_ar_m_voice1.m4a", "014_adl01_step04_ar_m_voice1.m4a"])
    }
    @Test func aNewLineEndsTheWholeRow() async throws {
        let audio = try service()
        clips.hold = ["023_praise_kafu_ar_m_voice1.m4a"]
        let row = Task { await audio.play(inOrder: [("praise_kafu", .automaticInstruction), ("adl01_step04", .automaticInstruction)]) }
        while clips.played.isEmpty { await Task.yield() }
        #expect(await audio.play(lineID: "aac_get_someone", purpose: .communication))
        await row.value
        #expect(clips.played == ["023_praise_kafu_ar_m_voice1.m4a", "078_aac_get_someone_ar_voice1.m4a"])
    }
    private static let sentence = "021_adl01_complete_ar_m_voice1.m4a", chime = "sfx_celebration.caf", tap = "sfx_button.caf"
    /// Lets everything that waits for the main actor run. The counter belongs to the main actor and is needed: without it,
    /// an optimised build runs the empty loop elsewhere and comes back before anything has begun.
    private func settle() async { for _ in 0..<20 { await Task.yield(); clips.turns += 1 } }

    @Test func chimeAndSentencePlayAtTheSameTimeAndTheSessionWaitsForBoth() async throws {
        // Whichever ends first, the session is given back once, after the second.
        for chimeEndsFirst in [true, false] {
            let audio = try service(), before = session.log.count
            clips.hold = [Self.sentence]; effects.hold = [Self.chime]
            let done = Task { await audio.playCompletion(lineID: "adl01_complete") }
            await settle()
            #expect(clips.isPlaying && effects.isPlaying, "neither waits for the other")
            #expect(clips.played.last == Self.sentence && effects.played.last == Self.chime)
            chimeEndsFirst ? effects.stop() : clips.stop()
            await settle()
            #expect(session.log.count == before + 1 && session.log.last == "on", "one of the two is still playing")
            chimeEndsFirst ? clips.stop() : effects.stop()
            await done.value
            #expect(session.log.count == before + 2 && session.log.last == "off")
        }
        #expect(clips.played.count == 2 && effects.played.count == 2)
    }
    @Test func chimeAndSentenceFollowTheirOwnSettings() async throws {
        let audio = try service()
        box.value.playsCelebrationSound = false
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(clips.played.count == 1 && effects.played.isEmpty, "speech alone")
        box.value = AudioSettings(speaksInstructions: false)
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(clips.played.count == 1 && effects.played == [Self.chime], "chime alone")
        box.value = AudioSettings(isVoiceOverRunning: true)
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(clips.played.count == 1 && effects.played.count == 2, "VoiceOver reads the sentence itself")
        box.value = AudioSettings()
        await audio.playCompletion(lineID: nil)
        #expect(clips.played.count == 1 && effects.played.count == 3 && session.log.last == "off")
    }
    @Test func aMissingOrBrokenChimeChangesNothingForTheSentence() async throws {
        effects.broken = [Self.chime]
        let audio = try service()
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(clips.played == [Self.sentence] && session.log == ["on", "off"])
        let (catalog, bundle) = try world()
        try FileManager.default.removeItem(at: bundle.bundleURL.appending(path: Self.chime))
        let without = LoomiAudioService(catalog: catalog, bundle: bundle, settings: { AudioSettings() }, clips: clips, effects: effects, session: session)
        await without.playCompletion(lineID: "adl01_complete")
        #expect(clips.played.count == 2 && effects.played.count == 1 && session.log == ["on", "off", "on", "off"])
        clips.broken = [Self.sentence]; effects.broken = []
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(effects.played.count == 2 && session.log.last == "off", "and the other way round")
    }
    @Test func calmModeIsWithoutSoundsButNotWithoutSpeech() async throws {
        let audio = try service()
        box.value.isCalm = true; box.value.playsButtonSounds = true
        audio.playButtonSound()
        await settle()
        await audio.playCompletion(lineID: "adl01_complete")
        #expect(await audio.play(lineID: "aac_stop", purpose: .communication))
        #expect(await audio.play(lineID: "adl01_step01", purpose: .requestedInstruction))
        #expect(effects.played.isEmpty && clips.played.count == 3)
    }
    @Test func leavingStopsChimeAndSentenceAtOnce() async throws {
        let audio = try service()
        clips.hold = [Self.sentence]; effects.hold = [Self.chime]
        let done = Task { await audio.playCompletion(lineID: "adl01_complete") }
        await settle()
        audio.stop()
        #expect(!clips.isPlaying && !effects.isPlaying && session.log == ["on", "off"])
        await done.value
        await settle()
        #expect(session.log == ["on", "off"] && clips.played.count == 1 && effects.played.count == 1)
        let never = Task { await audio.playCompletion(lineID: nil) }
        await Task.yield()      // stopped in the moment it begins
        audio.stop()
        await never.value
        #expect(!effects.isPlaying && session.log.last == "off")
    }
    @Test func anInterruptionStopsChimeAndSentence() async throws {
        let audio = try service()
        clips.hold = [Self.sentence]; effects.hold = [Self.chime]
        for (name, info) in [(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]),
                             (AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])] {
            let done = Task { await audio.playCompletion(lineID: "adl01_complete") }
            await settle()
            #expect(clips.isPlaying && effects.isPlaying)
            NotificationCenter.default.post(name: name, object: nil, userInfo: info)
            await done.value
            #expect(!clips.isPlaying && !effects.isPlaying && session.log.last == "off")
        }
        #expect(clips.played.count == 2 && effects.played.count == 2, "nothing starts again by itself")
    }
    @Test func aPictureEndsTheCelebrationAndTheOldTurnDoesNotEndTheNewOne() async throws {
        let audio = try service()
        let phrase = "084_aac_stop_ar_voice1.m4a"
        clips.hold = [Self.sentence, phrase]; effects.hold = [Self.chime]
        let done = Task { await audio.playCompletion(lineID: "adl01_complete") }
        await settle()
        let picture = Task { await audio.play(lineID: "aac_stop", purpose: .communication) }
        await done.value
        await settle()
        #expect(clips.isPlaying && clips.played.last == phrase && !effects.isPlaying)
        #expect(session.log == ["on"], "the phrase keeps the session")
        clips.stop()
        #expect(await picture.value)
        #expect(session.log == ["on", "off"])
    }
    @Test func theButtonSoundPlaysOnceBesideTheNextSentence() async throws {
        let audio = try service()
        audio.playButtonSound()
        await settle()
        #expect(effects.played.isEmpty, "off until somebody switches it on")
        box.value.playsButtonSounds = true
        effects.hold = [Self.tap]; clips.hold = ["014_adl01_step04_ar_m_voice1.m4a"]
        audio.playButtonSound()
        let line = Task { await audio.play(lineID: "adl01_step04", purpose: .automaticInstruction) }
        await settle()
        #expect(effects.isPlaying && clips.isPlaying && effects.played == [Self.tap], "the sentence does not cut the short sound off")
        clips.stop()
        #expect(await line.value)
        #expect(session.log == ["on"], "the sound still plays")
        effects.stop()
        await settle()
        #expect(session.log == ["on", "off"])
        audio.playButtonSound()
        audio.stop()
        await settle()
        #expect(effects.played.count == 1, "left before it began")
    }
    @Test func unacceptedFilesAreNotUsedAndStandInSpeaksRevB() async throws {
        let (catalog, bundle) = try world(accepted: false)
        let audio = LoomiAudioService(catalog: catalog, bundle: bundle, settings: { AudioSettings(addressForm: .feminine) }, clips: clips, effects: effects, session: session, standIn: speaker)
        #expect(await audio.play(lineID: "praise_kafu", purpose: .automaticInstruction))
        #expect(clips.played.isEmpty && speaker.spoken == ["برافو!"])
    }
    @Test func releaseCheckListsMissingFiles() throws {
        let (catalog, bundle) = try world()
        #expect(catalog.missingFiles(in: bundle, includesTalk: true).isEmpty)
        let real = try AudioCatalog.load(from: resources)
        let accepted = real.lines.filter { $0.use == .mvp }.flatMap(\.files).count(where: \.accepted)
        #expect(real.missingFiles(in: resources, includesTalk: false).count == 152 - accepted)
        #expect(real.missingFiles(in: resources, includesTalk: true).count == 158 - accepted)
        #expect(accepted == 152, "every recording of this version is approved for a release")
    }
    /// A real file, a quiet test tone, through AVAudioPlayer.
    @Test func realFilePlaysToTheEndAndCanBeStopped() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".m4a")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        do {
            let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1])
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 22_050))
            buffer.frameLength = 22_050
            for i in 0..<22_050 { buffer.floatChannelData![0][i] = 0.0001 * sin(Float(i) * 0.06) }
            try file.write(from: buffer)
        }
        let player = FileClipPlayer(volume: 0)      // plays through the real player, at volume zero
        let start = ContinuousClock.now
        #expect(await player.play(url))
        #expect(ContinuousClock.now - start > .milliseconds(300))
        let again = Task { await player.play(url) }
        try await Task.sleep(for: .milliseconds(50))
        player.stop()
        #expect(await again.value)
        #expect(await !player.play(URL(filePath: "/missing.m4a")))
    }
}

/// The two sounds as they are in the app. They are read to the end and played by the app's own player at volume zero.
@Suite struct SoundEffectTests {
    @Test(arguments: [("sfx_button", 5_733), ("sfx_celebration", 44_982)]) func theFileIsInTheAppAndCanBeRead(name: String, frames: Int64) throws {
        let url = try #require(resources.url(forResource: name, withExtension: "caf"))
        let clip = try AVAudioFile(forReading: url)
        #expect(clip.length == frames && clip.fileFormat.sampleRate == 44_100 && clip.fileFormat.channelCount == 2)
        let all = try #require(AVAudioPCMBuffer(pcmFormat: clip.processingFormat, frameCapacity: AVAudioFrameCount(frames)))
        try clip.read(into: all)
        let loudest = (0..<Int(all.frameLength)).map { abs(all.floatChannelData![0][$0]) }.max() ?? 0
        #expect(Int64(all.frameLength) == frames && loudest > 0.001 && loudest < 1, "not empty and not distorted: \(loudest)")
    }
    @Test func thereIsOneCopyOfEach() {
        let files = (resources.urls(forResourcesWithExtension: "caf", subdirectory: nil) ?? []).map(\.lastPathComponent).sorted()
        #expect(files == ["sfx_button.caf", "sfx_celebration.caf"])
    }
    @MainActor @Test func bothPlayToTheirEnd() async throws {
        for (name, seconds) in [("sfx_button", 0.13), ("sfx_celebration", 1.02)] {
            let player = FileClipPlayer(volume: 0), start = ContinuousClock.now
            #expect(await player.play(try #require(resources.url(forResource: name, withExtension: "caf"))))
            #expect(ContinuousClock.now - start > .seconds(seconds * 0.8))
        }
        #expect(FileClipPlayer().player == nil)
    }
}

/// The recordings that are really in this build. Nothing is played.
@Suite struct BundledRecordingTests {
    let catalog: AudioCatalog
    init() throws { catalog = try .load(from: resources) }

    @Test func everyApprovedLineIsInTheAppAndCanBeReadToTheEnd() throws {
        let files = catalog.lines.filter { $0.use == .mvp }.flatMap(\.files)
        #expect(files.count == 152)
        for file in files {
            let url = try #require(resources.url(forResource: file.name, withExtension: nil), "\(file.name)")
            let clip = try AVAudioFile(forReading: url)
            #expect(Double(clip.length) / clip.fileFormat.sampleRate >= 0.3, "\(file.name)")
            let part = try #require(AVAudioPCMBuffer(pcmFormat: clip.processingFormat, frameCapacity: 44_100))
            var loudest: Float = 0
            while clip.framePosition < clip.length {
                try clip.read(into: part)
                guard part.frameLength > 0 else { break }
                loudest = max(loudest, (0..<Int(part.frameLength)).map { abs(part.floatChannelData![0][$0]) }.max() ?? 0)
            }
            #expect(clip.framePosition == clip.length && loudest > 0.05, "\(file.name)")
        }
    }
    /// The rules of a release: approved files only, and nobody steps in. Every line, in both forms of address and both voices.
    @MainActor @Test func aReleasePlaysTheRightRecordingForEveryPerson() async throws {
        var heard: Set<String> = []
        for form in AddressForm.allCases { for voice in VoiceOption.allCases {
            let clips = FakeClips()
            let audio = LoomiAudioService(catalog: catalog, bundle: resources, settings: { AudioSettings(addressForm: form, voice: voice) },
                                          clips: clips, effects: FakeClips(), session: FakeSession())
            for line in catalog.lines where line.use == .mvp {
                #expect(await audio.play(lineID: line.id, purpose: .automaticInstruction), "\(line.id)")
                let name = try #require(clips.played.last)
                #expect(name.hasPrefix(line.number + "_") && name.hasSuffix("_\(voice.rawValue).m4a"), "\(name)")
                #expect(!name.contains(form == .masculine ? "_ar_f_" : "_ar_m_"), "\(name)")
            }
            heard.formUnion(clips.played)
        } }
        #expect(heard.count == 152)
    }
    /// All 152 files through the app's own player, at volume zero, each to its end. In groups, so that it takes seconds and not minutes.
    @MainActor @Test func everyRecordingPlaysToItsEnd() async throws {
        let files = catalog.lines.filter { $0.use == .mvp }.flatMap(\.files)
        for start in stride(from: 0, to: files.count, by: 16) {
            let group = files[start..<min(start + 16, files.count)].map { file in
                Task { @MainActor in
                    guard let url = resources.url(forResource: file.name, withExtension: nil), let clip = try? AVAudioFile(forReading: url) else {
                        Issue.record("\(file.name) is missing"); return
                    }
                    let length = Double(clip.length) / clip.fileFormat.sampleRate, begin = ContinuousClock.now
                    let played = await FileClipPlayer(volume: 0).play(url)
                    #expect(played && ContinuousClock.now - begin > .seconds(length * 0.8), "\(file.name)")
                }
            }
            for play in group { await play.value }
        }
    }
    @Test func theAppHasNoRecordingThatIsNotInTheCatalogOrOnHold() {
        let allowed = Set(catalog.lines.filter { $0.use == .mvp }.flatMap(\.files).map(\.name))
        let found = (resources.urls(forResourcesWithExtension: "m4a", subdirectory: nil) ?? []).map(\.lastPathComponent)
        #expect(Set(found).isSubset(of: allowed))
    }
}

/// Tests, previews and quiet demonstrations must never make a sound. A normal launch must keep it.
@MainActor @Suite struct SilenceTests {
    @Test func testsAreSilentAndNormalLaunchesAreNot() {
        #if !DEBUG
        #expect(AudioOutput.atLaunch(arguments: ["LOOMI", "-loomiTest", "-loomiSilent"]) == .device, "a release cannot be silenced by a test flag")
        #expect(AudioOutput.device.makeStandIn() == nil, "a release never uses the system voice")
        return
        #else
        for flag in ["-loomiTest", "-loomiStore", "-loomiSilent"] { #expect(AudioOutput.atLaunch(arguments: ["LOOMI", flag], environment: [:]) == .silent) }
        #expect(AudioOutput.atLaunch(arguments: ["LOOMI"], environment: ["XCTestConfigurationFilePath": "x"]) == .silent)
        #expect(AudioOutput.atLaunch(arguments: ["LOOMI", "-AppleLanguages", "(ar)"], environment: [:]) == .device)
        #expect(AudioOutput.atLaunch() == .silent, "this test run")
        #endif
    }
    @Test func onlyTheJourneyTestIsMuted() {
        #if DEBUG
        #expect(AudioOutput.atLaunch(arguments: ["LOOMI", "-loomiTest", "-loomiMuted", "YES"], environment: [:]) == .muted)
        #else
        #expect(AudioOutput.atLaunch(arguments: ["LOOMI", "-loomiMuted", "YES"]) == .device)
        #endif
    }
    @Test func silentOutputNeverTouchesThePlayerOrTheSession() async throws {
        #expect(AudioOutput.silent.makePlayer() is SilentPlayer)
        #if DEBUG
        #expect(AudioOutput.silent.makeStandIn() is SilentPlayer && AudioOutput.device.makeStandIn() is SystemStandInSpeaker)
        #endif
        #expect(AudioOutput.silent.makeSession() is NoAudioSession)
        #expect(AudioOutput.device.makePlayer() is FileClipPlayer && AudioOutput.device.makeSession() is SystemAudioSession)
        let player = SilentPlayer(length: .seconds(60))
        let line = Task { await player.play(URL(filePath: "/x")) }
        await Task.yield()
        player.stop()
        _ = await line.value
    }
}

/// Talk to LOOMI is closed in every build, and there is no way around the button.
@MainActor @Suite struct TalkLockTests {
    @Test func theFeatureIsOff() throws {
        #expect(!FeatureAvailability.speechIntentRecognition)
        #expect(!AudioSettings().includesTalk)
    }
    @Test func nothingOpensItFromOutside() {
        let info = Bundle.main.infoDictionary ?? [:]
        for key in ["CFBundleURLTypes", "UIApplicationShortcutItems", "NSUserActivityTypes", "NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription", "UIBackgroundModes"] {
            #expect(info[key] == nil, "\(key)")
        }
    }
    @Test(arguments: [AACContext.home, .activity(sessionID: UUID())]) func theActionDoesNothing(context: AACContext) throws {
        let container = try LoomiStore.inMemory()
        let store = container.mainContext
        let router = AppRouter(phase: .main), audio = FakeHomeAudio()
        router.path = [context.boardRoute]
        let model = BoardViewModel(context: context, board: try .load(), profiles: SwiftDataProfileRepository(context: store),
                                   activities: BundledActivityRepository(context: store), sessions: SwiftDataSessionRepository(context: store),
                                   feelings: SwiftDataTodayFeelingRepository(context: store), audio: audio, router: router)
        model.talk()
        #expect(router.path == [context.boardRoute] && audio.rows.isEmpty)
    }
}
