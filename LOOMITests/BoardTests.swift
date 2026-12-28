import Foundation
import SwiftData
import Testing
@testable import LOOMI

/// The picture boards. The names D1 to D11 and J1 to J12 are the acceptance criteria of V4.2.
@MainActor @Suite struct BoardTests {
    let container: ModelContainer, context: ModelContext
    let clock = Clock(), audio = FakeHomeAudio(), router = AppRouter(phase: .main)
    let board: AACBoard, sessions: BreakableSessions, feelings: BreakableFeelings
    let saving = SaveSwitch()
    private let calendar: Calendar

    init() throws {
        container = try LoomiStore.inMemory()
        context = container.mainContext
        board = try .load()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        self.calendar = calendar
        sessions = BreakableSessions(SwiftDataSessionRepository(context: context, now: { [clock] in clock.now }, retryWaits: [], save: { [saving] in try saving.save($0) }))
        feelings = BreakableFeelings(SwiftDataTodayFeelingRepository(context: context, calendar: calendar))
        try SwiftDataProfileRepository(context: context).create(name: "Test", addressForm: .feminine, voice: .voice1)
        clock.now = at(23, 9, 41)
    }
    private func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }
    private func openBoard(_ place: AACContext) -> BoardViewModel {
        router.path = place == .home ? [.homeFeelings] : [.activity(sessionID: id(place)), place.boardRoute]
        let model = BoardViewModel(context: place, board: board, profiles: SwiftDataProfileRepository(context: context),
                                   activities: BundledActivityRepository(context: context), sessions: sessions, feelings: feelings,
                                   audio: audio, router: router, now: { [clock] in clock.now })
        model.appear()
        return model
    }
    private func openResponse(_ item: String, _ place: AACContext) -> ResponseViewModel {
        let model = ResponseViewModel(itemID: item, context: place, board: board, profiles: SwiftDataProfileRepository(context: context),
                                      sessions: sessions, audio: audio, router: router, now: { [clock] in clock.now })
        model.appear()
        return model
    }
    private func id(_ place: AACContext) -> UUID { if case .activity(let id) = place { id } else { UUID() } }
    private func session(at step: Int = 4) throws -> (ActivitySession, AACContext) {
        let session = try sessions.start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
        try sessions.move(session, to: String(format: "ADL01_S%02d", step), marking: nil, status: .interrupted, remainingSeconds: 84)
        return (session, .activity(sessionID: session.id))
    }
    private func picture(_ id: String, _ model: BoardViewModel) throws -> AACItem { try #require(model.pictures.first { $0.id == id }) }
    private func settle() async { for _ in 0..<20 { await Task.yield() } }
    private func records() throws -> [TodayFeeling] { try context.fetch(FetchDescriptor<TodayFeeling>()) }

    // MARK: From a step

    @Test func D6_opensOnNeedsWithTheStepThatWaits() throws {
        let (_, place) = try session()
        let model = openBoard(place)
        #expect(model.group == .needs && model.waitingStep == 4 && model.markedID == nil)
        #expect(model.pictures.map(\.id) == ["need_toothache", "need_dont_understand", "need_no_toothbrush", "need_no_toothpaste", "need_toothpaste_empty", "need_show_me"])
        #expect(model.getSomeoneItem != nil && model.stopItem != nil)
        model.show(.feelings)
        #expect(model.pictures.map(\.id) == FeelingKind.allCases.map(\.itemID))
        #expect(openBoard(place).group == .needs, "every time")
    }
    @Test func D1_D10_aFeelingInAnActivitySpeaksAndSavesNothing() async throws {
        let (session, place) = try session()
        let model = openBoard(place)
        model.show(.feelings)
        model.choose(try picture("feel_sad", model))
        model.choose(try picture("feel_happy", model))      // a second quick tap
        #expect(router.path.last == .aacResponse(itemID: "feel_sad", context: place) && router.path.count == 3)
        let response = openResponse("feel_sad", place)
        await settle()
        #expect(audio.rows == [["aac_feel_sad"]] && audio.purposes == [.communication])
        #expect(response.item?.phrase(response.form) == L10n.string("aac.feel.sad.phrase.feminine"))
        #expect(try records().isEmpty && session.assistanceRequests.isEmpty)
        response.appear()                                   // back from Get someone
        await settle()
        #expect(audio.rows.count == 1)
        response.sayAgain()
        await settle()
        #expect(audio.rows.last == ["aac_feel_sad"] && audio.rows.count == 2)
        response.continueActivity()
        #expect(router.path == [.activity(sessionID: session.id)] && router.takeContinue() && !router.takeContinue())
    }
    @Test func D5_stopSavesAndGoesHome() async throws {
        let (session, place) = try session()
        let model = openBoard(place)
        model.stopActivity()
        model.stopActivity()
        await settle()
        #expect(session.status == .stopped && session.endedAt == clock.now && router.path.isEmpty && audio.rows == [["aac_stop"]])
        #expect(session.timerRemainingSeconds == 84 && session.completions.isEmpty)
    }
    @Test func stopLeadsHomeAlsoWhenSavingFails() async throws {
        let (session, place) = try session()
        let model = openBoard(place)
        saving.fails = true
        model.stopActivity()
        #expect(router.path.isEmpty && session.status == .interrupted, "Home at once, the store still has the old state")
        #expect(try sessions.openSessions().isEmpty, "and it cannot be continued")
        await settle()
        #expect(audio.rows == [["aac_stop"]], "the phrase is heard")
    }
    @Test func D7_getSomeoneAddsOneHelpRecord() async throws {
        let (session, place) = try session()
        openBoard(place).getSomeone()
        #expect(router.path.last == .aacResponse(itemID: "get_someone", context: place))
        let response = openResponse("get_someone", place)
        response.sayAgain()
        response.appear()
        await settle()
        #expect(session.assistanceRequests.map(\.stepID) == ["ADL01_S04"] && !response.savingFailed)
        #expect(audio.rows == [["aac_get_someone"], ["aac_get_someone"]])
        sessions.fails = true
        let again = openResponse("get_someone", place)
        await settle()
        #expect(again.savingFailed && audio.rows.count == 3 && session.assistanceRequests.count == 1, "it still speaks")
    }
    @Test func afterFourHoursTheBoardLeadsHome() throws {
        let (session, place) = try session()
        let model = openBoard(place)
        clock.now += 4 * 3600
        model.refresh()
        #expect(router.path.isEmpty && session.status == .stopped)
        router.path = [.activity(sessionID: session.id), place.boardRoute, .aacResponse(itemID: "get_someone", context: place)]
        _ = openResponse("get_someone", place)
        #expect(router.path.isEmpty && session.assistanceRequests.isEmpty)
    }

    // MARK: From Home

    @Test func J1_J2_onlyFeelingsAndNothingChosen() async throws {
        _ = try session()                                   // an open session changes nothing here
        let model = openBoard(.home)
        await settle()
        #expect(model.pictures.map(\.id) == FeelingKind.allCases.map(\.itemID) && model.stopItem == nil && model.waitingStep == nil)
        #expect(model.markedID == nil && audio.rows == [["aac_ask_feeling"]] && audio.purposes == [.automaticInstruction])
        model.show(.needs)
        #expect(model.group == .feelings)
        model.appear()
        await settle()
        #expect(audio.rows.count == 1, "the question is asked once")
    }
    @Test func J3_J4_J5_oneFeelingWithItsTime() async throws {
        let model = openBoard(.home)
        await settle()
        model.choose(try picture("feel_happy", model))
        await settle()
        #expect(model.markedID == "feel_happy" && router.path == [.homeFeelings] && audio.rows.last == ["aac_feel_happy"] && audio.purposes.last == .communication)
        clock.now = at(23, 10, 0)
        model.choose(try picture("feel_sad", model))
        #expect(model.markedID == "feel_sad")
        #expect(try records().map(\.feeling) == [.sad] && records().first?.chosenAt == at(23, 10, 0))
        clock.now = at(23, 11, 0)
        model.choose(try picture("feel_sad", model))
        await settle()
        #expect(audio.rows.count == 4)
        #expect(try records().map(\.chosenAt) == [at(23, 10, 0)])
    }
    @Test func J6_J7_J8_theMarkBelongsToTheDay() throws {
        let model = openBoard(.home)
        model.choose(try picture("feel_tired", model))
        clock.now = at(23, 23, 59)
        #expect(openBoard(.home).markedID == "feel_tired")
        clock.now = at(24, 0, 0)
        model.refresh()
        #expect(model.markedID == nil)
        #expect(try records().isEmpty)
    }
    @Test func J9_getSomeoneFromHomeRecordsNothing() async throws {
        let (session, _) = try session()
        let model = openBoard(.home)
        model.choose(try picture("feel_scared", model))
        model.getSomeone()
        await settle()
        let response = openResponse("get_someone", .home)
        await settle()
        #expect(audio.rows.last == ["aac_get_someone", "aac_reassure"] && audio.purposes.suffix(2) == [.communication, .automaticInstruction])
        #expect(session.assistanceRequests.isEmpty)
        response.back()
        model.appear()
        #expect(router.path == [.homeFeelings] && model.markedID == "feel_scared")
    }
    @Test func aFailedSaveStillSpeaksAndMarksOnlyWhatIsSaved() async throws {
        let model = openBoard(.home)
        model.choose(try picture("feel_happy", model))
        await settle()
        feelings.fails = true
        model.choose(try picture("feel_sad", model))
        await settle()
        #expect(model.markedID == "feel_happy" && model.savingFailed && audio.rows.last == ["aac_feel_sad"])
        feelings.fails = false
        model.choose(try picture("feel_sad", model))
        #expect(model.markedID == "feel_sad" && !model.savingFailed)
    }
    @Test func everyPictureHasALineThatMayPlay() throws {
        let catalog = try AudioCatalog.load(from: .main)
        for item in board.items { #expect(catalog.line(item.audioLineID)?.use == .mvp, "\(item.id)") }
        for id in ["aac_ask_feeling", "aac_reassure"] { #expect(catalog.line(id)?.use == .mvp) }
    }
    @Test func J12_onlyLOOMIsOwnWordsFollowTheSettings() {
        for settings in [AudioSettings(speaksInstructions: false), AudioSettings(isVoiceOverRunning: true)] {
            #expect(LoomiAudioService.mayPlay(.communication, settings) && !LoomiAudioService.mayPlay(.automaticInstruction, settings))
        }
    }
}
