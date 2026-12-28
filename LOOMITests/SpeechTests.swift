import Foundation
import SwiftData
import Testing
@testable import LOOMI

/// An engine that answers what the test tells it. For tests only, the app has none.
@MainActor private final class FakeEngine: IntentRecognitionEngine {
    enum Behaviour { case answers(String, Double), fails(SpeechProblem), waitsForStop, neverAnswers }
    var behaviour: Behaviour
    var starts = 0, stops = 0, cancels = 0
    private var waiting: CheckedContinuation<Void, Never>?
    init(_ behaviour: Behaviour) { self.behaviour = behaviour }

    func recognize(whenHeard: @escaping @MainActor () -> Void) async throws(SpeechProblem) -> IntentPrediction {
        starts += 1
        switch behaviour {
        case .answers(let label, let confidence): whenHeard(); return IntentPrediction(label: label, confidence: confidence)
        case .fails(let problem): throw problem
        case .waitsForStop: await withCheckedContinuation { waiting = $0 }; whenHeard(); return IntentPrediction(label: "tired", confidence: 1)
        case .neverAnswers: await withCheckedContinuation { waiting = $0 }; throw .notAvailable
        }
    }
    func finishListening() { stops += 1; if case .waitsForStop = behaviour { release() } }
    func cancel() { cancels += 1; release() }
    private func release() { waiting?.resume(); waiting = nil }
}

@MainActor private final class FakePermission: SpeechPermissionService {
    var current: SpeechPermission
    let answer: SpeechPermission
    var requests = 0
    init(_ current: SpeechPermission, answer: SpeechPermission = .allowed) { self.current = current; self.answer = answer }
    func request() async -> SpeechPermission { requests += 1; current = answer; return answer }
}

private let map = IntentMap(minimumConfidence: 0.7, intents: ["tired": "feel_tired", "tooth": "need_toothache", "halt": "stop", "person": "get_someone"])

/// Flag off, or something missing: the microphone stays locked and nothing else changes.
@MainActor @Suite struct SpeechFeatureTests {
    @Test func offLooksForNothing() async {
        var calls = 0
        let feature = SpeechFeature { () async throws(SpeechProblem) in calls += 1; throw .modelMissing }      // the flag of the app
        await feature.prepare()
        #expect(feature.status == .disabled && !feature.isReady && calls == 0)
    }
    @Test func theAppHasNoModelNoMapAndNoPermissionText() throws {
        #expect(Bundle.main.url(forResource: SpeechConnection.modelName, withExtension: "mlmodelc") == nil)
        #expect(Bundle.main.url(forResource: IntentMap.fileName, withExtension: "json") == nil)
        #expect((Bundle.main.urls(forResourcesWithExtension: "mlmodelc", subdirectory: nil) ?? []).isEmpty)
        #expect(Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") == nil && Bundle.main.object(forInfoDictionaryKey: "NSSpeechRecognitionUsageDescription") == nil)
    }
    /// What happens if somebody turns the flag on too early.
    @Test func onWithoutAModelStaysLocked() async throws {
        let board = try AACBoard.load()
        let feature = SpeechFeature(isEnabled: true) { () async throws(SpeechProblem) in try await SpeechConnection.make(bundle: .main, board: board) }
        await feature.prepare()
        #expect(feature.status == .unavailable(.modelMissing) && feature.parts == nil)
    }
    @Test(arguments: [SpeechProblem.modelNotUsable, .mapNotUsable, .engineNotConnected]) func aProblemIsTriedOnceAndLocks(problem: SpeechProblem) async {
        var calls = 0
        let feature = SpeechFeature(isEnabled: true) { () async throws(SpeechProblem) in calls += 1; throw problem }
        await feature.prepare()
        await feature.prepare()
        #expect(feature.status == .unavailable(problem) && calls == 1)
    }
    @Test func theLockOpensOnlyWhenEverythingIsThere() async throws {
        let feature = SpeechFeature(isEnabled: true) { () async throws(SpeechProblem) in SpeechParts(engine: FakeEngine(.neverAnswers), permission: FakePermission(.notAsked), map: map) }
        let (model, _, container) = try boardModel(.home, speech: feature)
        #expect(!model.canTalk)
        await model.prepareSpeech()
        #expect(model.canTalk && feature.isReady)
        withExtendedLifetime(container) {}
    }
}

@MainActor @Suite struct IntentMapTests {
    let session = AACContext.activity(sessionID: UUID())

    @Test func onlySureAnswersWithAPictureOnThisBoardCount() throws {
        let board = try AACBoard.load()
        #expect(map.fits(board))
        #expect(map.action(for: .init(label: "tooth", confidence: 0.7), in: session, board: board) == .picture(itemID: "need_toothache"))
        #expect(map.action(for: .init(label: "tooth", confidence: 0.69), in: session, board: board) == nil)
        #expect(map.action(for: .init(label: "tooth", confidence: .nan), in: session, board: board) == nil)
        #expect(map.action(for: .init(label: "tooth", confidence: 1), in: .home, board: board) == nil, "not on the board from Home")
        #expect(map.action(for: .init(label: "something else", confidence: 1), in: session, board: board) == nil)
    }
    @Test func aWrongMapIsNotAccepted() throws {
        let board = try AACBoard.load()
        #expect(!IntentMap(minimumConfidence: 0.7, intents: [:]).fits(board))
        #expect(!IntentMap(minimumConfidence: 7, intents: ["a": "stop"]).fits(board))
        #expect(!IntentMap(minimumConfidence: 0.7, intents: ["a": "step_done"]).fits(board))
        #expect(throws: SpeechProblem.mapMissing) { try IntentMap.load(from: .main, board: board) }
    }
    @Test func theFileInTheDocumentationIsReadable() throws {
        let text = #"{ "minimumConfidence": 0.8, "intents": { "LABEL_OF_THE_MODEL": "need_toothache" } }"#
        #expect(try JSONDecoder().decode(IntentMap.self, from: Data(text.utf8)).fits(try .load()))
    }
}

@MainActor @Suite struct TalkSessionTests {
    @MainActor private final class Desk { var microphone: [Bool] = [], done: [IntentAction] = [] }
    private let desk = Desk()

    private func session(_ engine: FakeEngine, _ permission: FakePermission = .init(.allowed), listening: Duration = .seconds(60), processing: Duration = .seconds(60)) throws -> TalkSession {
        TalkSession(parts: SpeechParts(engine: engine, permission: permission, map: map), context: .activity(sessionID: UUID()), board: try .load(),
                    listening: { [desk] in desk.microphone.append($0) }, perform: { [desk] in desk.done.append($0) }, longestListening: listening, longestProcessing: processing)
    }
    private func wait(_ session: TalkSession, for state: TalkSession.State) async {
        for _ in 0..<400 where session.state != state { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func nothingHappensBeforeTheTap() throws {
        let engine = FakeEngine(.answers("tired", 1)), permission = FakePermission(.notAsked)
        let session = try session(engine, permission)
        #expect(session.state == .ready && engine.starts == 0 && permission.requests == 0 && desk.microphone.isEmpty)
    }
    @Test func itAsksBeforeItActs() async throws {
        let session = try session(FakeEngine(.answers("tired", 0.9)))
        await session.start()
        #expect(session.state == .confirm(.picture(itemID: "feel_tired")) && desk.done.isEmpty)
        #expect(desk.microphone.first == true && desk.microphone.last == false)
        session.answer(yes: true)
        session.answer(yes: true)
        #expect(desk.done == [.picture(itemID: "feel_tired")] && session.state == .ready)
    }
    @Test func noLeadsToThePictures() async throws {
        let session = try session(FakeEngine(.answers("tired", 0.9)))
        await session.start()
        session.answer(yes: false)
        #expect(session.state == .pictures(.notUnderstood) && desk.done.isEmpty)
    }
    @Test(arguments: [("tired", 0.2), ("unknown", 1.0)]) func anUnsureOrUnknownAnswerLeadsToThePictures(label: String, confidence: Double) async throws {
        let session = try session(FakeEngine(.answers(label, confidence)))
        await session.start()
        #expect(session.state == .pictures(.notUnderstood) && desk.done.isEmpty)
    }
    @Test(arguments: SpeechProblem.allCases) func everyProblemLeadsToThePicturesAndClosesTheMicrophone(problem: SpeechProblem) async throws {
        let session = try session(FakeEngine(.fails(problem)))
        await session.start()
        #expect(session.state == .pictures(problem) && desk.microphone.last == false && desk.done.isEmpty)
    }
    @Test func aRefusedPermissionIsNotAskedAgain() async throws {
        let engine = FakeEngine(.answers("tired", 1)), permission = FakePermission(.notAsked, answer: .denied)
        let session = try session(engine, permission)
        await session.start()
        await session.start()
        #expect(session.state == .pictures(.notAllowed) && permission.requests == 1 && engine.starts == 0 && !desk.microphone.contains(true))
    }
    @Test func tappingAgainEndsListening() async throws {
        let engine = FakeEngine(.waitsForStop), session = try session(engine)
        let run = Task { await session.start() }
        await wait(session, for: .listening)
        session.finishListening()
        await run.value
        #expect(session.state == .confirm(.picture(itemID: "feel_tired")) && engine.stops == 1)
    }
    @Test func anEngineThatNeverAnswersHoldsNobody() async throws {
        let engine = FakeEngine(.neverAnswers)
        let session = try session(engine, listening: .milliseconds(20), processing: .milliseconds(20))
        await session.start()
        #expect(session.state == .pictures(.tookTooLong) && engine.stops == 1 && engine.cancels == 1 && desk.microphone.last == false)
    }
    @Test func leavingForgetsALateAnswer() async throws {
        let engine = FakeEngine(.waitsForStop), session = try session(engine)
        let run = Task { await session.start() }
        await wait(session, for: .listening)
        session.cancel()
        await run.value
        #expect(session.state == .ready && desk.done.isEmpty && desk.microphone.last == false && engine.cancels == 1)
    }

    @MainActor private final class Words: SpeechRecognitionService, IntentClassificationService {
        let words: String
        var asked: [String] = []
        init(_ words: String) { self.words = words }
        func transcribe() async throws(SpeechProblem) -> String { words }
        func classify(_ words: String) async throws(SpeechProblem) -> IntentPrediction { asked.append(words); return .init(label: "tired", confidence: 1) }
        func finishListening() {}
        func cancel() {}
    }
    @Test func wordsGoToTheClassifierAndSilenceDoesNot() async throws {
        let said = Words(" كلمة "), silence = Words("  ")
        var heard = 0
        #expect(try await SpokenTextEngine(speech: said, intents: said).recognize { heard += 1 }.label == "tired")
        await #expect(throws: SpeechProblem.nothingHeard) { try await SpokenTextEngine(speech: silence, intents: silence).recognize { heard += 1 } }
        #expect(said.asked == ["كلمة"] && silence.asked.isEmpty && heard == 2)
    }
}

/// A spoken wish does what the picture does, and no more.
@MainActor @Suite struct SpokenActionTests {
    @Test func aFeelingFromHomeIsShownButNotSaved() throws {
        let (model, router, container) = try boardModel(.home)
        model.perform(.picture(itemID: "feel_tired"))
        #expect(router.path.last == .aacResponse(itemID: "feel_tired", context: .home))
        #expect(try SwiftDataTodayFeelingRepository(context: container.mainContext).current(now: .now) == nil)
    }
    @Test func aPictureOfAnotherBoardDoesNothing() throws {
        let (model, router, container) = try boardModel(.home)
        model.perform(.picture(itemID: "need_toothache"))
        model.perform(.picture(itemID: "stop"))
        #expect(router.path == [.homeFeelings])
        withExtendedLifetime(container) {}
    }
    @Test func inAStepNothingIsEverMarked() throws {
        let container = try LoomiStore.inMemory(), store = container.mainContext
        let session = try SwiftDataSessionRepository(context: store).start(activityID: "ADL01", firstStepID: "x", timerSeconds: 120)
        let context = AACContext.activity(sessionID: session.id)
        let (model, router, _) = try boardModel(context, container: container)
        model.perform(.picture(itemID: "need_toothache"))
        #expect(router.path.last == .aacResponse(itemID: "need_toothache", context: context) && session.completions.isEmpty)
        router.path.removeLast()
        model.perform(.picture(itemID: "stop"))
        #expect(router.path.isEmpty && session.status == .stopped && session.completions.isEmpty)
    }
}

@MainActor private func boardModel(_ context: AACContext, container: ModelContainer? = nil, speech: SpeechFeature? = nil) throws -> (model: BoardViewModel, router: AppRouter, container: ModelContainer) {
    let container = try container ?? LoomiStore.inMemory(), store = container.mainContext      // the caller keeps it, a context alone is not enough
    let router = AppRouter(phase: .main)
    router.path = context == .home ? [.homeFeelings] : [context.boardRoute]
    return (BoardViewModel(context: context, board: try .load(), profiles: SwiftDataProfileRepository(context: store), activities: BundledActivityRepository(context: store),
                           sessions: SwiftDataSessionRepository(context: store), feelings: SwiftDataTodayFeelingRepository(context: store), audio: FakeHomeAudio(),
                           speech: speech, router: router), router, container)
}
