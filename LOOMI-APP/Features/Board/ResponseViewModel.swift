import Foundation
import Observation

/// AAC-03 and AAC-04. A large picture that speaks for the person. Nothing is sent and nobody is told.
@Observable @MainActor final class ResponseViewModel {
    let context: AACContext
    let item: AACItem?
    private(set) var form: AddressForm = .masculine
    private(set) var savingFailed = false

    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let sessions: any SessionRepository
    @ObservationIgnored private let audio: (any LineAudio)?
    @ObservationIgnored private let haptics: LoomiHaptics?
    @ObservationIgnored private let router: AppRouter
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var hasSpoken = false

    init(itemID: String, context: AACContext, board: AACBoard, profiles: any ProfileRepository, sessions: any SessionRepository,
         audio: (any LineAudio)?, haptics: LoomiHaptics? = nil, router: AppRouter, now: @escaping () -> Date = { .now }) {
        self.context = context
        item = board.item(itemID, in: context)
        self.profiles = profiles
        self.sessions = sessions
        self.audio = audio
        self.haptics = haptics
        self.router = router
        self.now = now
    }

    var isHome: Bool { context == .home }
    var isGetSomeone: Bool { item?.id == AACItem.getSomeone }
    private var route: BeneficiaryRoute { .aacResponse(itemID: item?.id ?? "", context: context) }

    /// Speaks once. Coming back from another picture is silent.
    func appear() {
        guard let item else { return home() }
        form = (try? profiles.load())?.addressForm ?? .masculine
        guard checkSession(), !hasSpoken else { return }
        hasSpoken = true
        var row: [SpokenLine] = [(item.audioLineID, .communication)]
        if isHome, let answer = item.home?.reassureAudioLineID { row.append((answer, .automaticInstruction)) }
        audio?.speak(row)
        if item.addsHelpRecord { addHelpRecord() }
    }

    /// The app is in front again. After 4 hours without use the activity is over.
    @discardableResult func checkSession() -> Bool {
        guard case .activity(let id) = context, sessions.openSession(id, now: now()) == nil else { return true }
        home()
        return false
    }

    func sayAgain() {
        if let item { audio?.speak([(item.audioLineID, .communication)]) }
    }

    func getSomeone() {
        guard router.path.last == route else { return }
        haptics?.play(.selection)
        audio?.stop()
        router.open(.aacResponse(itemID: AACItem.getSomeone, context: context), over: route)
    }

    func continueActivity() {
        audio?.stop()
        router.continueStep()
    }

    func back() {
        audio?.stop()
        router.back(from: route)
    }

    func home() {
        audio?.stop()
        router.goHome()
    }

    func quiet() { audio?.stop() }

    /// Only from a step. It counts how often help was wanted, for the caregiver's history.
    private func addHelpRecord() {
        guard case .activity(let id) = context, let session = sessions.openSession(id, now: now()) else { return }
        do { try sessions.addAssistanceRequest(stepID: session.currentStepID, in: session) } catch { savingFailed = true }
    }
}
