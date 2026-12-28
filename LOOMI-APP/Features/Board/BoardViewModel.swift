import Foundation
import Observation

/// AAC-01 and AAC-02. The person's own phrases always speak, no setting switches them off.
/// From Home, a feeling is marked, saved for today, and the screen stays. From a step, a picture opens large and nothing is saved.
@Observable @MainActor final class BoardViewModel {
    let context: AACContext
    /// From a step the board always opens on needs. From Home there are only feelings.
    private(set) var group: AACGroup
    private(set) var form: AddressForm = .masculine
    /// The number of the step that waits.
    private(set) var waitingStep: Int?
    /// From Home: today's feeling, as it is saved. From a step: the picture that is opening.
    private(set) var markedID: String?
    private(set) var savingFailed = false

    @ObservationIgnored private let board: AACBoard
    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let activities: any ActivityRepository
    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let feelings: any TodayFeelingRepository
    @ObservationIgnored private let audio: (any LineAudio)?
    @ObservationIgnored private let haptics: LoomiHaptics?
    @ObservationIgnored private let speech: SpeechFeature?
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var wasOpened = false
    @ObservationIgnored private var hasLeft = false

    init(context: AACContext, board: AACBoard, profiles: any ProfileRepository, activities: any ActivityRepository,
         sessions: any SessionRepository, feelings: any TodayFeelingRepository, audio: (any LineAudio)?,
         haptics: LoomiHaptics? = nil, speech: SpeechFeature? = nil, router: AppRouter, now: @escaping () -> Date = { .now }) {
        self.context = context
        self.board = board
        self.profiles = profiles
        self.activities = activities
        self.sessions = sessions
        self.feelings = feelings
        self.audio = audio
        self.haptics = haptics
        self.speech = speech
        self.router = router
        self.now = now
        group = context == .home ? .feelings : .needs
    }

    var isHome: Bool { context == .home }
    var pictures: [AACItem] { board.pictures(group, in: context) }
    var getSomeoneItem: AACItem? { board.item(AACItem.getSomeone, in: context) }
    var stopItem: AACItem? { board.item(AACItem.stop, in: context) }

    // MARK: Coming and going

    func appear() {
        refresh()
        guard !hasLeft, !wasOpened else { return }
        wasOpened = true
        if isHome { audio?.speak([("aac_ask_feeling", .automaticInstruction)]) }
    }

    /// When the board appears, when the app is in front again, and when a new day or another time zone begins.
    func refresh() {
        form = (try? profiles.load())?.addressForm ?? .masculine
        switch context {
        case .home:
            showTodaysFeeling()
        case .activity(let id):
            markedID = nil
            guard let session = sessions.openSession(id, now: now()) else { return home() }      // over after 4 hours without use
            waitingStep = (try? activities.steps(for: session.activityID))?.first { $0.stepID == session.currentStepID }?.number
        }
    }

    func back() {
        audio?.stop()
        router.back(from: context.boardRoute)
    }

    func home() {
        hasLeft = true
        audio?.stop()
        router.goHome()
    }

    func quiet() { audio?.stop() }

    // MARK: Pictures

    func show(_ group: AACGroup) {
        guard !isHome else { return }
        self.group = group
    }

    func choose(_ item: AACItem) {
        guard isHome else { return open(item) }
        haptics?.play(.selection)
        audio?.speak([(item.audioLineID, .communication)])      // first, so it is heard also when saving fails
        guard let feeling = item.feeling else { return }
        do {
            try feelings.choose(feeling, now: now())
            savingFailed = false
        } catch {
            savingFailed = true
        }
        showTodaysFeeling()
    }

    /// Speaks for the person. Nothing is sent and nobody is told.
    func getSomeone() {
        if let item = getSomeoneItem { open(item) }
    }

    // MARK: Speech, see Services/Speech

    /// False while the feature is disabled, still loading or not usable. The button then shows its lock.
    var canTalk: Bool { speech?.isReady == true }

    /// Does nothing while the feature is disabled. Nobody waits for it.
    func prepareSpeech() async { await speech?.prepare() }

    /// The screens TLK-01 to TLK-05 do not exist yet. When they do, they open here, and only here, with a TalkSession.
    func talk() {
        guard canTalk else { return }
    }

    /// After a spoken wish and a yes, when the board is in front again. The same as touching the picture,
    /// but today's feeling is never saved from speech, and a step is never marked.
    func perform(_ action: IntentAction) {
        guard case .picture(let id) = action, let item = board.item(id, in: context) else { return }
        if item.id == AACItem.stop { stopActivity() } else { open(item) }
    }

    /// "I want to stop": no question, and Home at once. If it cannot be saved now, the repository remembers it and tries again,
    /// and Home does not offer the session any more.
    func stopActivity() {
        guard !hasLeft, case .activity(let id) = context, let item = stopItem else { return }
        hasLeft = true
        haptics?.play(.selection)
        audio?.speak([(item.audioLineID, .communication)])
        sessions.stop(id, at: now())
        router.goHome()      // the phrase goes on
    }

    /// The large picture speaks when it appears.
    private func open(_ item: AACItem) {
        guard router.path.last == context.boardRoute else { return }        // a second quick tap: the picture is already opening
        haptics?.play(.selection)
        audio?.stop()
        if !isHome { markedID = item.id }
        router.open(.aacResponse(itemID: item.id, context: context), over: context.boardRoute)
    }

    private func showTodaysFeeling() {
        do { markedID = try feelings.current(now: now())?.feeling?.itemID } catch { savingFailed = true }
    }
}

extension SessionRepository {
    /// The session, if it is still open. One that was not used for 4 hours is closed first.
    func openSession(_ id: UUID, now: Date) -> ActivitySession? {
        try? closeExpired(now: now)
        return (try? openSessions())?.first { $0.id == id }
    }
}
