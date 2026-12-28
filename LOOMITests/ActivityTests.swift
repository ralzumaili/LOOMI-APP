import Foundation
import SwiftData
import Testing
@testable import LOOMI

/// Steps, timer and records. The names C1 to C13 are the acceptance criteria of V4.2.
@MainActor @Suite struct ActivityTests {
    let container: ModelContainer
    let clock = Clock(), audio = FakeActivityAudio()
    let activities: BundledActivityRepository, sessions: BreakableSessions, preferences: SwiftDataPreferencesRepository, haptics: LoomiHaptics
    private final class Log { var home = 0, board = 0, spoken: [String] = [], reduceMotion = false, continues = false }
    private let log = Log()

    init() throws {
        container = try LoomiStore.inMemory()
        let context = container.mainContext
        activities = BundledActivityRepository(context: context)
        let preferences = SwiftDataPreferencesRepository(context: context)
        self.preferences = preferences
        haptics = LoomiHaptics { (try? preferences.load()).map(LoomiHaptics.isAllowed) ?? false }
        sessions = BreakableSessions(SwiftDataSessionRepository(context: context, now: { [clock] in clock.now }))
        try SwiftDataProfileRepository(context: context).create(name: "Test", addressForm: .masculine, voice: .voice1)
    }

    private func id(_ number: Int) -> String { String(format: "ADL01_S%02d", number) }
    private func newSession(at step: Int = 1, marks: Range<Int>? = nil, seconds: Int = 120) throws -> ActivitySession {
        let session = try sessions.start(activityID: "ADL01", firstStepID: id(1), timerSeconds: 120)
        for number in marks ?? 1..<step { try sessions.move(session, to: id(step), marking: id(number), status: .interrupted, remainingSeconds: seconds) }
        return session
    }
    private func open(_ session: ActivitySession) async -> ActivityViewModel {
        let model = ActivityViewModel(sessionID: session.id, profiles: SwiftDataProfileRepository(context: container.mainContext),
                                      preferences: preferences, activities: activities, sessions: sessions, audio: audio, haptics: haptics,
                                      now: { [clock] in clock.now }, systemReduceMotion: { [log] in log.reduceMotion },
                                      announce: { [log] in log.spoken.append($0) },
                                      goHome: { [log] in log.home += 1 }, openBoard: { [log] in log.board += 1 },
                                      continuesFromBoard: { [log] in log.continues })
        model.appear()
        if !audio.holds { await model.instruction?.value } else { await settle() }
        return model
    }
    private func settle() async { for _ in 0..<20 { await Task.yield() } }
    private func done(_ model: ActivityViewModel) async {
        clock.now += 1
        model.done()
        if !audio.holds { await model.instruction?.value }
    }
    private func wait(_ seconds: TimeInterval, _ model: ActivityViewModel) { clock.now += seconds; model.tick() }

    @Test func C1_fiveQuickTapsAreOneStep() async throws {
        let session = try newSession()
        let model = await open(session)
        for _ in 1...5 { model.done(); clock.now += 0.1 }
        #expect(model.index == 1 && session.completions.count == 1 && model.isDoneWaiting && haptics.last == .init(kind: .step, number: 1) && audio.buttonSounds == 1)
        clock.now += 0.4
        model.done()
        #expect(model.index == 2 && session.completions.count == 2)
    }
    @Test func C2_backKeepsTheMarkAndDoneAddsNoSecondOne() async throws {
        let session = try newSession(at: 3)
        let model = await open(session)
        model.back()
        #expect(model.index == 1 && session.currentStepID == id(2) && session.completions.count == 2)
        await done(model)
        #expect(model.index == 2 && session.completions.count == 2)
    }
    @Test func C3_zeroChangesOnlyTheTimer() async throws {
        let session = try newSession(at: 4, seconds: 61)
        let model = await open(session)
        #expect(model.showsTimer && model.isCounting)
        wait(1, model); wait(30, model); wait(29, model); wait(5, model)
        #expect(model.secondsLeft == 0 && !model.isCounting && model.index == 3 && model.status == .active)
        #expect(log.spoken.count == 3 && log.spoken.last == L10n.string("a11y.timer.finished"))
        #expect(session.timerRemainingSeconds == 0 && session.completions.count == 3)
    }
    @Test func C4_pauseKeepsTheTimeAndResumeIsSilent() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        wait(36, model)
        model.pause()
        #expect(session.status == .paused && session.timerRemainingSeconds == 84 && model.isPaused)
        clock.now += 600
        model.tick()
        #expect(model.secondsLeft == 84)
        model.resume()
        await settle()
        #expect(audio.rows.count == 1 && session.status == .active)
        wait(4, model)
        #expect(model.secondsLeft == 80)
    }
    @Test func C5_replayDoesNotTouchTheTimerOrThePause() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        wait(10, model)
        model.replay()
        await settle()
        #expect(model.isCounting && model.secondsLeft == 110 && session.replays.map(\.stepID) == [id(4)])
        #expect(audio.rows.last == ["adl01_step04"] && audio.purposes.last == .requestedInstruction)
        model.pause()
        model.replay()
        await settle()
        #expect(model.isPaused && session.replays.count == 2 && audio.rows.count == 3)
    }
    @Test func theClipFollowsTheStep() async throws {
        let model = await open(try newSession(at: 3))
        #expect(model.clip == "adl01_03_apply_toothpaste" && model.clipIsMoving && model.clipRound == 0)
        model.replay()
        #expect(model.clipRound == 1, "voice and clip begin again together")
        model.pause()
        #expect(!model.clipIsMoving)
        model.resume()
        #expect(model.clipIsMoving)
        audio.onInterruption?()
        #expect(!model.clipIsMoving)
        model.comeBack()
        #expect(!model.clipIsMoving, "back from a call, the step waits")
        await done(model)
        #expect(model.clip == "adl01_04_brush_outer" && model.clipIsMoving)
    }
    @Test func calmModeAndReduceMotionShowThePicture() async throws {
        log.reduceMotion = true
        #expect(await open(try newSession(at: 2)).clip == nil)
        log.reduceMotion = false
        try preferences.load().calmMode = true
        #expect(await open(try newSession(at: 2)).clip == nil)
    }
    @Test func C6_aHiddenTimerCounts() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        model.toggleTimer()
        #expect(session.timerHiddenByPerson && model.isTimerHidden)
        wait(10, model)
        model.toggleTimer()
        #expect(model.secondsLeft == 110 && !model.isTimerHidden)
    }
    @Test func C7_oneTimeForThreeSteps() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        clock.now += 29
        await done(model)                       // 30 seconds on step 4
        #expect(model.index == 4 && model.secondsLeft == 90 && model.isCounting)
        clock.now += 19
        await done(model)
        #expect(model.index == 5 && model.secondsLeft == 70)
        clock.now += 9
        await done(model)
        #expect(model.index == 6 && !model.showsTimer && !model.isCounting && session.timerRemainingSeconds == 60)
        clock.now += 100
        model.back()
        await model.instruction?.value
        #expect(model.showsTimer && model.secondsLeft == 60 && model.isCounting)
    }
    @Test func C8_theTimeIsSavedEveryFiveSeconds() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        for _ in 1...13 { wait(1, model) }
        #expect(session.timerRemainingSeconds == 110 && model.secondsLeft == 107)
    }
    @Test func C9_aCallOrTheBackgroundInterrupts() async throws {
        let session = try newSession(at: 5)
        let model = await open(session)
        wait(20, model)
        audio.onInterruption?()
        #expect(session.status == .interrupted && session.timerRemainingSeconds == 100 && !model.isCounting && model.isPaused)
        clock.now += 300
        model.comeBack()
        #expect(session.status == .paused && model.secondsLeft == 100)
        model.resume()
        audio.onHeadphonesRemoved?()
        #expect(session.status == .paused)
    }
    @Test func C10_tenMarksCompleteOnce() async throws {
        let session = try newSession()
        let model = await open(session)
        for _ in 1...12 { await done(model) }
        #expect(model.isCompleted && session.status == .completed && session.completions.count == 10 && session.endedAt != nil)
        #expect(audio.completions == ["adl01_complete"] && model.showsConfetti && log.home == 0)
        #expect(try sessions.closedSessions(from: .distantPast, to: .distantFuture).count == 1)
        let ended = session.endedAt
        model.home()
        #expect(log.home == 1 && session.status == .completed && session.endedAt == ended)
    }
    @Test func C11_aMissingMarkComesFirst() async throws {
        let session = try newSession(at: 10, marks: 1..<10)
        let missing = try #require(session.completions.first { $0.stepID == id(3) })
        session.completions.removeAll { $0 === missing }
        let model = await open(session)
        await done(model)
        #expect(model.index == 2 && session.status == .active && !model.isCompleted)
        for _ in 3...10 { await done(model) }
        #expect(model.isCompleted)
    }
    @Test func C12_fourHoursLaterTheSessionIsOver() async throws {
        let session = try newSession(at: 6)
        let model = await open(session)
        model.interrupt()
        let last = clock.now
        clock.now += 4 * 3600
        model.comeBack()
        #expect(session.status == .stopped && session.endedAt == last && log.home == 1)
    }
    @Test func C13_theFeminineFormChangesTheSentence() async throws {
        let profile = try #require(try SwiftDataProfileRepository(context: container.mainContext).load())
        profile.addressForm = .feminine
        let model = await open(try newSession(at: 4))
        #expect(model.instructionText == L10n.string("adl01.step.04.feminine"))
    }

    @Test func theTimerWaitsForTheVoice() async throws {
        audio.holds = true
        let model = await open(try newSession(at: 4))
        #expect(audio.rows == [["adl01_step04"]] && !model.isCounting)
        clock.now += 5
        audio.stop()                            // the sentence has ended
        await model.instruction?.value
        #expect(model.isCounting && model.secondsLeft == 120)
    }
    @Test func pauseDuringTheVoiceDoesNotStartTheTimer() async throws {
        audio.holds = true
        let model = await open(try newSession(at: 4))
        model.pause()
        await model.instruction?.value
        #expect(!model.isCounting && model.isPaused)
    }
    @Test func anOldVoiceDoesNotStartTheTimerOfTheNextStep() async throws {
        audio.holds = true
        let model = await open(try newSession(at: 4))
        let first = model.instruction
        clock.now += 1
        model.done()
        await first?.value
        #expect(model.index == 4 && !model.isCounting)
        audio.holds = false
    }
    @Test func withoutTimerTheStepsWorkTheSame() async throws {
        try activities.setting(for: "ADL01").showTimer = false
        let session = try newSession(at: 4)
        let model = await open(session)
        clock.now += 60
        #expect(!model.showsTimer && !model.isCounting)
        await done(model)
        #expect(model.index == 4 && session.timerRemainingSeconds == 120)
    }
    @Test func theActivityVoiceSettingSilencesOnlyAutomaticSpeech() async throws {
        try activities.setting(for: "ADL01").spokenInstructions = false
        let model = await open(try newSession(at: 10))
        #expect(audio.rows.isEmpty)
        model.replay()
        await settle()
        #expect(audio.rows == [["adl01_step10"]])
        await done(model)
        #expect(audio.completions == [nil])     // the chime follows its own setting
    }
    @Test func calmModeAndReduceMotionAreStill() async throws {
        log.reduceMotion = true
        let model = await open(try newSession(at: 10))
        await done(model)
        #expect(model.isCompleted && !model.showsConfetti && haptics.last == .init(kind: .completed, number: 1) && audio.buttonSounds == 0, "Reduce Motion does not take the vibration away")
        try preferences.load().calmMode = true
        log.reduceMotion = false
        let calm = await open(try newSession(at: 10))
        await done(calm)
        #expect(calm.isCompleted && !calm.showsConfetti && haptics.last?.number == 1, "nothing new is felt in Calm Mode")
    }
    @Test func praiseComesAfterThreeNewMarksAndBeforeTheNextSentence() async throws {
        let model = await open(try newSession())
        for _ in 1...3 { await done(model) }
        let row = try #require(audio.rows.last)
        #expect(row.count == 2 && PraiseRule.mvpLines.contains(row[0]) && row[1] == "adl01_step04")
        #expect(audio.rows.dropLast().allSatisfy { $0.count == 1 })
        model.back()
        await done(model)                       // the same mark again: no praise
        #expect(audio.rows.last == ["adl01_step04"])
    }
    @Test func boardAndHomeKeepTheStep() async throws {
        let session = try newSession(at: 6)
        let model = await open(session)
        wait(7, model)
        model.board()
        model.board()
        #expect(log.board == 1 && session.status == .interrupted && session.timerRemainingSeconds == 113)
        model.comeBack()                        // the app comes to the front while the board is open
        #expect(session.status == .interrupted)
        model.appear()
        #expect(session.status == .paused && model.index == 5 && model.secondsLeft == 113 && audio.rows.count == 1)
        model.home()
        #expect(log.home == 1 && session.status == .interrupted && session.currentStepID == id(6))
    }
    @Test func backOnTheFirstStepGoesHome() async throws {
        let session = try newSession()
        let model = await open(session)
        model.back()
        #expect(log.home == 1 && session.status == .interrupted)
    }
    @Test func H6_aFailedSaveKeepsTheStepAndSaysSo() async throws {
        let session = try newSession(at: 4)
        let model = await open(session)
        sessions.fails = true
        clock.now += 1
        model.done()
        #expect(model.savingFailed && model.index == 3 && session.completions.count == 3 && model.isCounting && haptics.last == nil && audio.buttonSounds == 0)
        model.pause()
        #expect(model.isPaused && model.savingFailed)
        sessions.fails = false
        await done(model)
        #expect(!model.savingFailed && model.index == 4 && session.completions.count == 4 && session.status == .active)
    }
    @Test func D3_continueRunsWithTheSameTime() async throws {
        let session = try newSession(at: 6, seconds: 84)
        let model = await open(session)
        model.board()
        #expect(session.status == .interrupted && !model.isCounting)
        clock.now += 300
        log.continues = true
        model.appear()
        #expect(session.status == .active && model.isCounting && model.secondsLeft == 84 && model.index == 5 && audio.rows.count == 1)
    }
    @Test func D4_backFromTheBoardWaits() async throws {
        let session = try newSession(at: 6, seconds: 84)
        let model = await open(session)
        model.board()
        model.appear()
        #expect(session.status == .paused && !model.isCounting && model.secondsLeft == 84 && model.index == 5)
    }
    @Test func aSessionThatIsGoneLeadsHome() async throws {
        let session = try newSession()
        try sessions.update(session, status: .stopped, remainingSeconds: nil)
        _ = await open(session)
        #expect(log.home == 1 && audio.rows.isEmpty)
    }
}

@MainActor @Suite struct RouterTests {
    @Test func quickTapsOpenAScreenOnce() {
        let router = AppRouter(phase: .main), id = UUID()
        router.open(.activity(sessionID: id))
        router.open(.activity(sessionID: id))
        router.openBoard()
        router.openBoard()
        #expect(router.path == [.activity(sessionID: id), .activityBoard(sessionID: id)])
        let board = BeneficiaryRoute.activityBoard(sessionID: id), happy = BeneficiaryRoute.aacResponse(itemID: "feel_happy", context: .activity(sessionID: id))
        router.open(happy, over: board)
        router.open(.aacResponse(itemID: "stop", context: .activity(sessionID: id)), over: board)
        #expect(router.path.count == 3 && router.path.last == happy)
        router.back(from: board)        // a late tap on a screen that is covered
        #expect(router.path.count == 3)
        router.back(from: happy)
        router.back(from: happy)
        router.back(from: board)
        #expect(!router.takeContinue())
        #expect(router.path == [.activity(sessionID: id)])
    }
}
