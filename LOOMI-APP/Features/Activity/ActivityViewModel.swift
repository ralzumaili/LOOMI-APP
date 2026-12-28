import Foundation
import Observation
import SwiftUI

/// ACT-01 to ACT-11. The only place that changes a running session.
/// Only Done moves forward. The timer, the voice and the pictures never do.
@Observable @MainActor final class ActivityViewModel {
    /// After Done, further taps are ignored for this long.
    static let doneWait: TimeInterval = 0.8
    private static let saveEvery = 5

    private(set) var steps: [ActivityStep] = []
    /// Timer and last screen, from the steps file of the activity.
    private(set) var content: ActivityContent?
    private(set) var index = 0
    private(set) var status: SessionStatus = .active
    private(set) var secondsLeft = 0
    private(set) var isTimerHidden = false
    private(set) var isDoneWaiting = false
    /// The last change could not be saved. The screen shows a calm message until a later save works.
    private(set) var savingFailed = false
    private(set) var showsConfetti = false
    /// Goes up when the clip of the step should begin again, together with the voice.
    private(set) var clipRound = 0
    private var timer = StepTimer(total: 1, remaining: 0)

    @ObservationIgnored private(set) var instruction: Task<Void, Never>?
    @ObservationIgnored private let sessionID: UUID
    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let preferences: any PreferencesRepository
    @ObservationIgnored private let activities: any ActivityRepository
    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let audio: (any ActivityAudio)?
    @ObservationIgnored private let haptics: LoomiHaptics?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let systemReduceMotion: () -> Bool
    @ObservationIgnored private let announce: (String) -> Void
    @ObservationIgnored private let goHome: () -> Void
    @ObservationIgnored private let openBoard: () -> Void
    @ObservationIgnored private let continuesFromBoard: () -> Bool
    @ObservationIgnored private var session: ActivitySession?
    private var settings: EffectiveSettings?
    private var form: AddressForm = .masculine
    @ObservationIgnored private var praise = PraiseRule()
    @ObservationIgnored private var lastDone: Date?
    @ObservationIgnored private var lastSavedSeconds = 0
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var isOnScreen = false

    init(sessionID: UUID, profiles: any ProfileRepository, preferences: any PreferencesRepository,
         activities: any ActivityRepository, sessions: any SessionRepository, audio: (any ActivityAudio)?, haptics: LoomiHaptics? = nil,
         now: @escaping () -> Date = { .now },
         systemReduceMotion: @escaping () -> Bool = { UIAccessibility.isReduceMotionEnabled },
         announce: @escaping (String) -> Void = { AccessibilityNotification.Announcement($0).post() },
         goHome: @escaping () -> Void, openBoard: @escaping () -> Void, continuesFromBoard: @escaping () -> Bool = { false }) {
        self.sessionID = sessionID
        self.profiles = profiles
        self.preferences = preferences
        self.activities = activities
        self.sessions = sessions
        self.audio = audio
        self.haptics = haptics
        self.now = now
        self.systemReduceMotion = systemReduceMotion
        self.announce = announce
        self.goHome = goHome
        self.openBoard = openBoard
        self.continuesFromBoard = continuesFromBoard
    }

    // MARK: What the screen shows

    var step: ActivityStep? { steps.indices.contains(index) ? steps[index] : nil }
    var instructionText: String {
        step?.instructionKeys.text(for: form) ?? ""
    }
    var isCompleted: Bool { status == .completed }
    /// A call can interrupt a step that is still on screen. It looks paused too.
    var isPaused: Bool { status == .paused || status == .interrupted }
    var showsTimer: Bool { step?.timerGroup != nil && settings?.showsTimer == true }
    var isCounting: Bool { timer.isRunning }
    var timerFinishedText: String { (content?.timer?.finishedKey).map { L10n.string($0) } ?? "" }
    var timerShare: Double { Double(secondsLeft) / Double(timer.total) }
    var reducesMotion: Bool { settings?.reducesMotion ?? true }
    /// The clip of this step, or nil if the still picture is shown: Calm Mode, Reduce Motion, or no clip.
    var clip: String? { reducesMotion ? nil : step?.videoAsset }
    /// The clip moves only while the step is active. Pause, the board, a call and the background hold it on its picture.
    var clipIsMoving: Bool { status == .active }

    // MARK: Coming and going

    /// The screen appears: from Home the first time, from the picture board after that.
    func appear() {
        isOnScreen = true
        guard session == nil else { return comeBack(continuing: continuesFromBoard()) }
        do {
            guard let found = try sessions.openSessions().first(where: { $0.id == sessionID }) else { return leaveForHome() }
            content = try activities.content(for: found.activityID)
            steps = try activities.steps(for: found.activityID)
            settings = EffectiveSettings(global: try preferences.load(), activity: try activities.setting(for: found.activityID),
                                         systemReduceMotion: systemReduceMotion())
            form = try profiles.load()?.addressForm ?? .masculine
            index = steps.firstIndex { $0.stepID == found.currentStepID } ?? 0
            timer = StepTimer(total: found.timerTotalSeconds, remaining: found.timerRemainingSeconds)
            secondsLeft = timer.seconds(at: now())
            lastSavedSeconds = secondsLeft
            isTimerHidden = found.timerHiddenByPerson
            session = found
        } catch {
            return leaveForHome()
        }
        guard !steps.isEmpty else { return leaveForHome() }
        audio?.onInterruption = { [weak self] in self?.interrupt() }
        audio?.onHeadphonesRemoved = { [weak self] in self?.pause() }
        change(.resumeFromHome)
        speakInstruction()
    }

    /// The app is in front again, or the board was closed with Back. The step waits, paused.
    /// With Continue on the board it goes on at once, with the same time left. The voice does not repeat.
    /// After 4 hours without use the session is over.
    func comeBack(continuing: Bool = false) {
        guard isOnScreen, let session, status.isOpen else { return }
        do { try sessions.closeExpired(now: now()) } catch { savingFailed = true }
        guard session.status.isOpen else { return leaveForHome() }
        guard status == .interrupted else { return }
        change(continuing ? .continueFromBoard : .returnedPaused)
        if continuing { startTimer() }
    }

    /// A call, or the app goes to the background.
    func interrupt() {
        guard isOnScreen, status.isOpen, status != .interrupted else { return }
        silence()
        change(.interrupt)
    }

    func home() {
        interrupt()
        leaveForHome()
    }

    func board() {
        guard isOnScreen else { return }
        interrupt()
        isOnScreen = false
        openBoard()
    }

    /// Also a line that is about to begin.
    private func silence() {
        instruction?.cancel()
        audio?.stop()
    }

    private func leaveForHome() {
        isOnScreen = false
        visit += 1
        silence()
        audio?.onInterruption = nil
        audio?.onHeadphonesRemoved = nil
        goHome()
    }

    // MARK: Steps

    func done() {
        guard let session, let step, status.isOpen, !steps.isEmpty else { return }
        let time = now()
        if let lastDone, time.timeIntervalSince(lastDone) < Self.doneWait { return }
        lastDone = time
        waitAfterDone()

        let marked = Set(session.completions.map(\.stepID)).union([step.stepID])
        let isNew = !session.completions.contains { $0.stepID == step.stepID }
        // After the last step: the first one without a mark, or the end.
        let next = index + 1 < steps.count ? index + 1 : steps.firstIndex { !marked.contains($0.stepID) }
        guard move(to: next ?? index, marking: step.stepID, status: next == nil ? .completed : .active) else { return }

        if next == nil {
            finish()        // its own sound and vibration, no button sound
        } else {
            audio?.playButtonSound()
            haptics?.play(.step)
            speakInstruction(praise: isNew ? praise.next(markedSteps: marked.count, totalSteps: steps.count) : nil)
        }
    }

    /// The step before. Its mark stays. From the first step: Home.
    func back() {
        guard status.isOpen else { return }
        guard index > 0 else { return home() }
        if move(to: index - 1, marking: nil, status: .active) { speakInstruction() }
    }

    /// Saves everything at once and only then changes the screen. If saving fails, the step stays.
    private func move(to new: Int, marking marked: String?, status newStatus: SessionStatus) -> Bool {
        guard let session else { return false }
        let wasCounting = timer.isRunning
        holdTimer()
        do {
            try sessions.move(session, to: steps[new].stepID, marking: marked, status: newStatus, remainingSeconds: secondsLeft)
        } catch {
            savingFailed = true
            if wasCounting { timer.start(at: now()) }
            return false
        }
        savingFailed = false
        lastSavedSeconds = secondsLeft
        index = new
        status = newStatus
        return true
    }

    private func finish() {
        visit += 1
        showsConfetti = !reducesMotion
        haptics?.play(.completed)
        let line = settings?.speaksInstructions == true ? content?.completion.audioLineID : nil
        instruction = Task { [audio] in if !Task.isCancelled { await audio?.playCompletion(lineID: line) } }
    }

    private func waitAfterDone() {
        isDoneWaiting = true
        Task {
            try? await Task.sleep(for: .seconds(Self.doneWait))
            isDoneWaiting = false
        }
    }

    // MARK: Pause and voice

    func pause() {
        guard isOnScreen, status == .active else { return }
        silence()
        change(.pause)
    }

    /// Goes on with the same time left. The voice does not repeat.
    func resume() {
        guard isPaused else { return }
        change(.resume)
        startTimer()
    }

    /// The person asked for it, so it speaks also when spoken instructions are off. A paused step stays paused.
    func replay() {
        guard let session, let step, status.isOpen else { return }
        save { try sessions.addReplay(stepID: step.stepID, in: session) }
        clipRound += 1
        audio?.speak([(step.audioLineID, .requestedInstruction)])
    }

    /// Speaks by itself when a step appears. The timer waits until the voice has ended.
    private func speakInstruction(praise: String? = nil) {
        visit += 1
        let mine = visit
        var row: [SpokenLine] = []
        if settings?.speaksInstructions == true, let step {
            if let praise { row.append((praise, .automaticInstruction)) }
            row.append((step.audioLineID, .automaticInstruction))
        }
        instruction = Task {
            guard !Task.isCancelled else { return }      // left or paused before it began
            if !row.isEmpty { await audio?.play(inOrder: row) }
            if mine == visit { startTimer() }
        }
    }

    // MARK: Timer

    /// Called about once a second while the timer counts.
    func tick() {
        guard timer.isRunning else { return }
        let before = secondsLeft
        secondsLeft = timer.seconds(at: now())
        for mark in [60, 30] where before > mark && secondsLeft <= mark && secondsLeft > 0 {
            announce(Duration.seconds(mark).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
        }
        if secondsLeft == 0 {
            holdTimer()
            announce(timerFinishedText)
        }
        if secondsLeft == 0 || lastSavedSeconds - secondsLeft >= Self.saveEvery { saveState() }
    }

    /// Hiding never stops the count.
    func toggleTimer() {
        guard let session else { return }
        isTimerHidden.toggle()
        save { try sessions.setTimerHidden(isTimerHidden, in: session) }
    }

    private func startTimer() {
        guard isOnScreen, status == .active, showsTimer else { return }
        timer.start(at: now())
    }

    private func holdTimer() {
        timer.hold(at: now())
        secondsLeft = timer.seconds(at: now())
    }

    // MARK: Saving

    /// Pausing must always work for the person, also when it could not be saved.
    private func change(_ event: SessionEvent) {
        status = nextStatus(status, event)
        if status != .active { holdTimer() }
        saveState()
    }

    private func saveState() {
        guard let session else { return }
        lastSavedSeconds = secondsLeft
        save { try sessions.update(session, status: status, remainingSeconds: secondsLeft) }
    }

    private func save(_ work: () throws -> Void) {
        do { try work(); savingFailed = false } catch { savingFailed = true }
    }
}
