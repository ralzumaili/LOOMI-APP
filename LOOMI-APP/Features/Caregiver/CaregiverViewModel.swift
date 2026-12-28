import Foundation
import Observation

/// SEC-01 to SEC-07. No value means that the caregiver is in the settings.
enum PINScreen: Equatable {
    case enter              // SEC-01, SEC-02
    case locked             // SEC-03
    case forgot             // SEC-04
    case unavailable        // SEC-05
    case new                // SEC-06
    case confirm            // SEC-07
}

enum CaregiverRoute: Hashable {
    case profile, activities, activity(String), reviewSteps(String), sensory, history, session(UUID), report
}

/// The caregiver area from the gear to the way out: the PIN, the place in the settings, and the lock.
@Observable @MainActor final class CaregiverViewModel {
    static let idleLimit: TimeInterval = 5 * 60

    private(set) var screen: PINScreen? = .enter
    private(set) var attemptsLeft: Int?
    private(set) var pinsDiffer = false
    private(set) var isBusy = false
    private(set) var secondsLeft = 0
    /// The Keychain did not answer. Nothing was changed.
    var failed = false
    private(set) var pin = ""
    /// The first place is one of the four sections. On iPad it is chosen in the sidebar.
    var path: [CaregiverRoute] = []

    @ObservationIgnored private let auth: any CaregiverAuthService
    @ObservationIgnored private let haptics: LoomiHaptics?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let close: () -> Void
    @ObservationIgnored private var firstPIN = ""
    @ObservationIgnored private var lastTouch: Date
    @ObservationIgnored private var hasStarted = false
    /// Nothing of the settings may be seen from now on, also while the cover is still going away.
    private(set) var isClosed = false

    init(auth: any CaregiverAuthService, haptics: LoomiHaptics? = nil, now: @escaping () -> Date = { .now }, close: @escaping () -> Void) {
        self.auth = auth
        self.haptics = haptics
        self.now = now
        self.close = close
        lastTouch = now()
    }

    /// Once, when the area opens. Not in `init`: SwiftUI may create a model again and throw it away, and that must not change who is signed in.
    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        auth.signOut()
        showStart()
    }

    // MARK: The PIN

    /// SEC-01, or SEC-03 while the waiting time runs.
    func showStart() {
        clear()
        screen = .enter
        refreshWait()
    }

    /// Called every second while SEC-03 is open.
    func refreshWait() {
        guard screen == .enter || screen == .locked else { return }
        if let until = auth.lockedUntil {
            secondsLeft = max(1, Int(until.timeIntervalSince(now()).rounded(.up)))
            screen = .locked
        } else {
            secondsLeft = 0
            screen = .enter
        }
    }

    /// A key of the PIN pages. It counts only for the page in front, so a double tap on the fourth digit does not begin the next page.
    func press(_ key: PINKey, on shown: PINScreen) {
        guard screen == shown, !isBusy else { return }
        pin = PINInput.apply(key, to: pin)
    }

    /// Call after every change of the digits.
    func pinChanged() async {
        if !pin.isEmpty { attemptsLeft = nil; pinsDiffer = false }
        guard pin.count == PINInput.length, !isBusy else { return }
        switch screen {
        case .enter:
            await run { try await self.check() }
        case .new:
            firstPIN = pin
            pin = ""
            screen = .confirm
        case .confirm:
            guard pin == firstPIN else {
                pin = ""
                pinsDiffer = true
                return
            }
            await run { try await self.saveNewPIN() }
        default: break
        }
    }

    private func check() async throws {
        let result = try await auth.check(pin)
        guard !isClosed else { return auth.signOut() }       // closed while the PIN was checked
        switch result {
        case .correct: showSettings()
        case .incorrect(let left):
            attemptsLeft = left
            haptics?.play(.gentleError)
        case .locked:       // the fifth wrong PIN
            showStart()
            haptics?.play(.gentleError)
        }
    }

    /// Only the PIN is replaced. After the recovery the caregiver is signed in with it.
    private func saveNewPIN() async throws {
        try await auth.setPIN(firstPIN)
        if !auth.isSignedIn { _ = try await auth.check(firstPIN) }
        guard !isClosed else { return auth.signOut() }
        showSettings()
    }

    private func run(_ work: () async throws -> Void) async {
        isBusy = true
        defer { isBusy = false; pin = "" }
        do { try await work() } catch { failed = true }
    }

    func forgotPIN() { clear(); screen = .forgot }

    /// Face ID, Touch ID or the device passcode. Cancelled: stays here.
    func confirmDevice() async {
        guard screen == .forgot, !isBusy else { return }
        isBusy = true
        let result = await auth.confirmWithDeviceLock()
        isBusy = false
        guard !isClosed, screen == .forgot else { return }
        switch result {
        case .confirmed: screen = .new
        case .notSetUp: screen = .unavailable
        case .cancelled: break
        }
    }

    /// From the settings. The caregiver has just signed in, so the old PIN is not asked for.
    func changePIN() {
        guard auth.isSignedIn else { return }
        clear()
        screen = .new
    }

    func back() {
        guard !isBusy else { return }
        clear()
        switch screen {
        case .confirm: screen = .new
        case .new: screen = auth.isSignedIn ? nil : .forgot
        case .unavailable: screen = .forgot
        case .forgot: showStart()
        case .enter, .locked: leave()
        case nil: break
        }
    }

    private func showSettings() {
        clear()
        screen = nil
        touched()
    }
    private func clear() {
        pin = ""
        attemptsLeft = nil
        pinsDiffer = false
    }

    // MARK: The lock

    /// Any touch, typed letter or VoiceOver move.
    func touched() { lastTouch = now() }

    /// Called every few seconds.
    func checkIdle() {
        if auth.isSignedIn, now().timeIntervalSince(lastTouch) >= Self.idleLimit { leave() }
    }

    /// Settings and a confirmed recovery end here. The other PIN screens stay, so that a caregiver can turn on a device passcode and come back.
    func wentToBackground() {
        if auth.isSignedIn || screen == .new || screen == .confirm { leave() } else { pin = "" }
    }

    /// Home, and the PIN is asked for again.
    func leave() {
        guard !isClosed else { return }
        isClosed = true
        pin = ""
        firstPIN = ""
        auth.signOut()
        close()
    }
}
