import AVFoundation
import OSLog

/// The choices that decide what is heard. Read again for every line, so a change applies at once.
struct AudioSettings: Equatable {
    var addressForm: AddressForm = .masculine
    var voice: VoiceOption = .voice1
    /// On a step: app setting and activity setting together (EffectiveSettings). Elsewhere: the app setting.
    var speaksInstructions = true
    var playsCelebrationSound = true
    var playsButtonSounds = false
    /// Calm Mode: no chime and no button sound. Speech follows its own setting.
    var isCalm = false
    var isVoiceOverRunning = false
    /// The app language. Only Arabic has a script for recordings so far, so other languages stay silent.
    var language = "ar"
    var includesTalk = FeatureAvailability.speechIntentRecognition
}

/// Plays LOOMI's prerecorded lines from the app bundle. No network, no service, no key.
@MainActor final class LoomiAudioService {
    private let catalog: AudioCatalog
    private let bundle: Bundle
    private let settings: () -> AudioSettings
    private let clips: any ClipPlayer
    private let effects: any ClipPlayer
    private let standIn: (any StandInSpeaker)?
    private let session: any AudioSessionControl
    /// Development builds also play recordings that are not approved yet. A release plays approved recordings only.
    private let playsUnreviewed: Bool
    /// Goes up with every new line and every stop, so an old line knows that it is no longer wanted.
    private var turn = 0
    /// The turn whose lines are not over yet.
    private var openTurn: Int?
    private var sessionIsActive = false
    /// Goes up with every sound, so an old sound knows that it is no longer the one that plays.
    private var sound = 0
    private var soundIsPlaying = false
    private var tapIsPlaying = false
    private var observers: [any NSObjectProtocol] = []

    /// A call or Siri. The session becomes interrupted. Speech never starts again by itself.
    var onInterruption: (() -> Void)?
    /// Headphones were removed. The activity pauses.
    var onHeadphonesRemoved: (() -> Void)?
    /// Set to true before the microphone opens. Nothing plays until it is false again.
    var isListening = false { didSet { if isListening { stop() } } }

    /// The app's own service.
    convenience init(catalog: AudioCatalog, bundle: Bundle, output: AudioOutput, settings: @escaping () -> AudioSettings) {
        var playsUnreviewed = false
        #if DEBUG
        playsUnreviewed = true
        #endif
        self.init(catalog: catalog, bundle: bundle, settings: settings, clips: output.makePlayer(), effects: output.makePlayer(),
                  session: output.makeSession(), standIn: output.makeStandIn(), playsUnreviewed: playsUnreviewed)
        let missing = catalog.missingFiles(in: bundle, includesTalk: FeatureAvailability.speechIntentRecognition).count
        if missing > 0 { Logger.audio.notice("\(missing) approved recordings are not in the app yet") }
    }

    /// - Parameter standIn: the system voice in development, nil in a release.
    init(catalog: AudioCatalog, bundle: Bundle, settings: @escaping () -> AudioSettings,
         clips: any ClipPlayer, effects: any ClipPlayer, session: any AudioSessionControl,
         standIn: (any StandInSpeaker)? = nil, playsUnreviewed: Bool = false) {
        self.catalog = catalog
        self.bundle = bundle
        self.settings = settings
        self.clips = clips
        self.effects = effects
        self.standIn = standIn
        self.session = session
        self.playsUnreviewed = playsUnreviewed
        observeSession()
    }

    // MARK: Lines

    func play(lineID: String, purpose: AudioPurpose) async -> Bool {
        let mine = beginTurn()
        defer { endTurn(mine) }
        return await speak(lineID, purpose, voice: nil, turn: mine)
    }

    /// Plays lines one after the other: praise and then the next instruction, or a phrase and then LOOMI's answer.
    /// A new line, or stop(), ends the whole row.
    func play(inOrder lines: [SpokenLine]) async {
        let mine = beginTurn()
        defer { endTurn(mine) }
        for line in lines {
            guard mine == turn else { return }
            _ = await speak(line.lineID, line.purpose, voice: nil, turn: mine)
        }
    }

    /// The approved sample of a voice, on ONB-04 and CAR-02. It stops the one before at once, before this function returns,
    /// so two samples are never heard together, and a page that is left right after the tap stays silent.
    /// The value tells whether the sample was really played. Only tests wait for it.
    @discardableResult func preview(_ voice: VoiceOption) -> Task<Bool, Never> {
        let mine = beginTurn()
        return Task {
            defer { endTurn(mine) }
            guard mine == turn else { return false }
            return await speak("voice_sample", .sample, voice: voice, turn: mine)
        }
    }

    /// ACT-11: the chime and the sentence begin together, each with its own player and its own setting.
    /// The sentence never waits for the chime, and a chime that is switched off, missing or broken changes nothing for it.
    func playCompletion(lineID: String?) async {
        let mine = beginTurn()
        defer { endTurn(mine) }
        let chime = Task { if mine == turn, settings().playsCelebrationSound { await effect("sfx_celebration") } }
        if let lineID { _ = await speak(lineID, .automaticInstruction, voice: nil, turn: mine) }
        await chime.value       // the audio session stays until both are over
    }

    /// Everything is silent at once, also a sound that is still playing.
    func stop() {
        let mine = beginTurn()
        effects.stop()
        soundIsPlaying = false
        endTurn(mine)
    }

    // MARK: Sounds

    /// Done on a step that is not the last one. Off until the caregiver switches it on.
    func playButtonSound() {
        guard settings().playsButtonSounds else { return }
        let mine = turn
        Task { if mine == turn { await effect("sfx_button", isTap: true) } }
    }

    // MARK: Rules

    /// Only automatic speech listens to the setting and to VoiceOver. The person's own phrases always play.
    static func mayPlay(_ purpose: AudioPurpose, _ settings: AudioSettings) -> Bool {
        purpose != .automaticInstruction || (settings.speaksInstructions && !settings.isVoiceOverRunning)
    }

    /// Silences the line before and makes room for a new one.
    private func beginTurn() -> Int {
        turn += 1
        openTurn = turn
        clips.stop()        // silent from here on. The task that waits for the old line notices it a moment later
        if !tapIsPlaying { effects.stop() }      // the short tap sound of Done may end while the next step begins to speak
        standIn?.stop()
        return turn
    }
    /// The lines of a turn are over. An old turn never ends a newer one.
    private func endTurn(_ mine: Int) {
        guard mine == turn else { return }
        openTurn = nil
        releaseSession()
    }

    private func speak(_ id: String, _ purpose: AudioPurpose, voice: VoiceOption?, turn mine: Int) async -> Bool {
        let now = settings()
        // The sample shows how a voice sounds, so it plays in every app language. Without this, an app in English had no sample at all.
        let language = purpose == .sample ? AudioCatalog.recordedLanguage : now.language
        guard !isListening, Self.mayPlay(purpose, now), let line = catalog.line(id),
              line.use == .mvp || (line.use == .talk && now.includesTalk),
              let file = line.file(form: now.addressForm, voice: voice ?? now.voice, language: language) else { return false }
        if file.accepted || playsUnreviewed, let url = bundle.url(forResource: file.name, withExtension: nil) {
            prepareSession()
            Self.trace("begins", file)
            if await clips.play(url) { Self.trace(mine == turn ? "ended" : "was stopped before the newer one began", file); return true }
            Self.flag("cannot be played", file)
        } else {
            Self.flag("is not in the app yet", file)
        }
        // Never the other character voice. In development the system voice reads the line, a release says nothing.
        guard mine == turn, let standIn else { return false }
        prepareSession()
        return await standIn.speak(line.text(for: now.addressForm), language: file.locale)
    }

    /// A file name can tell which picture somebody chose, so it is written down in development only.
    private static func flag(_ problem: String, _ file: AudioCatalog.File) {
        #if DEBUG
        Logger.audio.notice("\(file.name, privacy: .public) \(problem, privacy: .public)")
        #else
        Logger.audio.error("A recording \(problem, privacy: .public)")
        #endif
    }

    /// Development only, to follow the order of the lines in the console.
    private static func trace(_ event: String, _ file: AudioCatalog.File) {
        #if DEBUG
        Logger.audio.debug("\(file.name, privacy: .public) \(event, privacy: .public)")
        #endif
    }

    /// One sound at a time, beside the voice. Never in Calm Mode and never while the microphone is open.
    private func effect(_ name: String, isTap: Bool = false) async {
        guard !settings().isCalm, !isListening, let url = bundle.url(forResource: name, withExtension: "caf") else { return }
        sound += 1
        let mine = sound
        soundIsPlaying = true
        tapIsPlaying = isTap
        prepareSession()
        if await !effects.play(url) { Logger.audio.error("A sound cannot be played") }
        guard mine == sound else { return }
        soundIsPlaying = false
        tapIsPlaying = false
        releaseSession()
    }

    // MARK: Audio session

    private func prepareSession() {
        guard !sessionIsActive else { return }
        sessionIsActive = true
        session.activate()
    }

    /// Lets other audio come back, as soon as neither a line nor a sound is playing.
    private func releaseSession() {
        guard sessionIsActive, openTurn == nil, !soundIsPlaying else { return }
        sessionIsActive = false
        session.deactivate()
    }

    private func observeSession() {
        #if os(iOS)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.stop(); self?.onInterruption?() }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.stop(); self?.onHeadphonesRemoved?() }
        })
        #endif
    }

    isolated deinit { observers.forEach(NotificationCenter.default.removeObserver) }
}
