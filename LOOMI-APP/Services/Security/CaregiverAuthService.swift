import Foundation
import LocalAuthentication
import Observation

enum PINCheck: Equatable { case correct, incorrect(attemptsLeft: Int), locked(until: Date) }
enum DeviceCheck: Equatable { case confirmed, cancelled, notSetUp }

@MainActor protocol CaregiverAuthService: AnyObject {
    var isSignedIn: Bool { get }
    var lockedUntil: Date? { get }
    func hasPIN() -> Bool
    func check(_ pin: String) async throws -> PINCheck
    func setPIN(_ pin: String) async throws
    func confirmWithDeviceLock() async -> DeviceCheck
    func signOut()
    /// Removes the PIN and the tries. Only for a setup that was never finished.
    func deleteAll() throws
}

enum PINError: Error { case notFourDigits, noPIN, busy }

/// The only type that touches the Keychain and LocalAuthentication. Signed in is kept in memory only.
@Observable @MainActor final class LocalCaregiverAuthService: CaregiverAuthService {
    static let freeTries = 5
    static let wait: TimeInterval = 30

    private struct Tries: Codable { var wrong = 0; var lockedUntil: Date? }
    private enum Account { static let pin = "caregiver.pin", tries = "caregiver.tries" }

    private(set) var isSignedIn = false
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let rounds: UInt32
    @ObservationIgnored private let deviceLock: () async -> DeviceCheck
    @ObservationIgnored private var isBusy = false

    init(secrets: any SecretStore, rounds: UInt32 = PINHash.currentRounds, now: @escaping () -> Date = { .now },
         deviceLock: @escaping () async -> DeviceCheck = LocalCaregiverAuthService.askDevice) {
        self.secrets = secrets
        self.deviceLock = deviceLock
        self.rounds = rounds
        self.now = now
    }

    var lockedUntil: Date? { (try? currentTries())?.lockedUntil }

    func hasPIN() -> Bool { (try? secrets.read(Account.pin)) != nil }

    func check(_ pin: String) async throws -> PINCheck {
        guard !isBusy else { throw PINError.busy }
        isBusy = true
        defer { isBusy = false }

        var tries = try currentTries()
        if let until = tries.lockedUntil { return .locked(until: until) }
        guard let data = try secrets.read(Account.pin) else { throw PINError.noPIN }
        let saved = try JSONDecoder().decode(PINHash.self, from: data)

        // The try is written before the answer is known, so closing the app does not help.
        tries.wrong += 1
        if tries.wrong >= Self.freeTries { tries.lockedUntil = now().addingTimeInterval(Self.wait) }
        try save(tries)

        if try await Task.detached(priority: .userInitiated, operation: { try saved.matches(pin) }).value {
            try save(Tries())
            isSignedIn = true
            return .correct
        }
        if let until = tries.lockedUntil { return .locked(until: until) }
        return .incorrect(attemptsLeft: Self.freeTries - tries.wrong)
    }

    func setPIN(_ pin: String) async throws {
        guard pin.count == PINInput.length, PINInput.digits(in: pin) == pin else { throw PINError.notFourDigits }
        let rounds = rounds
        try install(await Task.detached(priority: .userInitiated) { try PINHash(pin: pin, rounds: rounds) }.value)
    }
    func install(_ new: PINHash) throws {
        try save(Tries())       // first: if one of the two fails, the old PIN still counts, as the screen says
        try secrets.write(JSONEncoder().encode(new), to: Account.pin)
    }

    func confirmWithDeviceLock() async -> DeviceCheck { await deviceLock() }

    static func askDevice() async -> DeviceCheck {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return error?.code == LAError.passcodeNotSet.rawValue ? .notSetUp : .cancelled
        }
        let reason = String(localized: "pin.recovery.reason")
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true ? .confirmed : .cancelled
    }

    func signOut() { isSignedIn = false }

    func deleteAll() throws {
        try secrets.delete(Account.pin)
        try secrets.delete(Account.tries)
        isSignedIn = false
    }

    /// Ends a wait that is over. If the device clock was moved back, the wait starts again with 30 seconds.
    private func currentTries() throws -> Tries {
        guard let data = try secrets.read(Account.tries) else { return Tries() }
        var tries = try JSONDecoder().decode(Tries.self, from: data)
        guard let until = tries.lockedUntil else { return tries }
        let left = until.timeIntervalSince(now())
        if left <= 0 {
            tries.lockedUntil = nil
            try save(tries)
        } else if left > Self.wait {
            tries.lockedUntil = now().addingTimeInterval(Self.wait)
            try save(tries)
        }
        return tries
    }
    private func save(_ tries: Tries) throws { try secrets.write(JSONEncoder().encode(tries), to: Account.tries) }
}
