import Foundation
import Observation

/// Introduction once, then setup until it is finished, then the beneficiary's Home.
enum AppPhase: Equatable { case introduction, onboarding, main }

enum BeneficiaryRoute: Hashable {
    case activity(sessionID: UUID)                          // ACT-01 to ACT-11
    case homeFeelings                                       // AAC-02 from Home
    case activityBoard(sessionID: UUID)                     // AAC-01 and AAC-02 from a step
    case aacResponse(itemID: String, context: AACContext)   // AAC-03, AAC-04
}

@Observable @MainActor final class AppRouter {
    var phase: AppPhase
    var path: [BeneficiaryRoute] = []
    /// The caregiver area lies over Home. Taking it away is what locks it.
    private(set) var showsCaregiver = false
    @ObservationIgnored private var continuesStep = false
    init(phase: AppPhase) { self.phase = phase }

    /// From Home. A second quick tap opens nothing more.
    func open(_ route: BeneficiaryRoute) { if path.isEmpty { path = [route] } }

    func openCaregiver() { if path.isEmpty { showsCaregiver = true } }
    func closeCaregiver() { showsCaregiver = false }

    /// From a step.
    func openBoard() {
        guard path.count == 1, case .activity(let id) = path[0] else { return }
        continuesStep = false
        path.append(.activityBoard(sessionID: id))
    }

    /// Opens a screen only if the one that asks is still in front, so two quick taps open one screen.
    func open(_ route: BeneficiaryRoute, over current: BeneficiaryRoute) { if path.last == current { path.append(route) } }
    func back(from current: BeneficiaryRoute) { if path.last == current { path.removeLast() } }

    /// Continue on a picture: back to the step, which goes on at once.
    func continueStep() {
        continuesStep = true
        path = Array(path.prefix(1))
    }
    /// The step asks once, when it is in front again.
    func takeContinue() -> Bool {
        defer { continuesStep = false }
        return continuesStep
    }

    func goHome() {
        continuesStep = false
        path = []
    }

    func introductionFinished() { phase = .onboarding }

    func setupFinished() {
        path = []
        phase = .main
    }
}
