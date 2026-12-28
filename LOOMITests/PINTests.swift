import Foundation
import Testing
@testable import LOOMI

@MainActor @Suite struct PINTests {
    let secrets = FakeSecrets(), clock = Clock()
    private func auth() -> LocalCaregiverAuthService { LocalCaregiverAuthService(secrets: secrets, rounds: 1_000, now: { [clock] in clock.now }) }

    @Test func correctPINSignsInAndNothingReadableIsSaved() async throws {
        let auth = auth()
        #expect(!auth.hasPIN())
        try await auth.setPIN("2580")
        #expect(auth.hasPIN() && !auth.isSignedIn)
        #expect(!String(decoding: secrets.everything, as: UTF8.self).contains("2580"))
        #expect(try await auth.check("2580") == .correct)
        #expect(auth.isSignedIn)
        #expect(!self.auth().isSignedIn)          // memory only
        auth.signOut()
        #expect(!auth.isSignedIn)
    }
    @Test func theSamePINHasANewSaltEachTime() throws {
        let one = try PINHash(pin: "1234", rounds: 1_000), two = try PINHash(pin: "1234", rounds: 1_000)
        #expect(one.salt != two.salt && one.hash != two.hash && one.salt.count == 16 && one.hash.count == 32)
    }
    /// PBKDF2-HMAC-SHA256 of "passwd" and "salt", 1 round, 32 bytes. The value was calculated with Python's hashlib.
    @Test func matchesAnIndependentResult() throws {
        let json = #"{"salt":"\#(Data("salt".utf8).base64EncodedString())","rounds":1,"hash":"VawEblbjCJ/sFpHCJUS2BflBhSFt3gRl5oudV8INrLw="}"#
        let saved = try JSONDecoder().decode(PINHash.self, from: Data(json.utf8))
        #expect(try saved.matches("passwd"))
        #expect(try !saved.matches("passwe"))
    }
    @Test func fiveWrongTriesThenAWaitThatSurvivesARestart() async throws {
        let first = auth()
        try await first.setPIN("2580")
        for left in [4, 3, 2, 1] { #expect(try await first.check("0000") == .incorrect(attemptsLeft: left)) }
        let until = clock.now + 30
        #expect(try await first.check("0000") == .locked(until: until))
        let second = auth()                        // the app was closed and opened
        #expect(second.lockedUntil == until)
        #expect(try await second.check("2580") == .locked(until: until))
        clock.now += 30
        #expect(second.lockedUntil == nil)
        #expect(try await second.check("0000") == .locked(until: clock.now + 30))      // the sixth
        clock.now += 30
        #expect(try await second.check("2580") == .correct)
        #expect(try await second.check("0000") == .incorrect(attemptsLeft: 4))
    }
    @Test func movingTheClockBackDoesNotMakeTheWaitLonger() async throws {
        let auth = auth()
        try await auth.setPIN("2580")
        for _ in 1...5 { _ = try await auth.check("0000") }
        clock.now -= 86_400
        #expect(auth.lockedUntil == clock.now + 30)
        clock.now += 30
        #expect(auth.lockedUntil == nil)
    }
    @Test func arabicDigitsAreTheSamePIN() async throws {
        #expect(PINInput.digits(in: "٢٥٨٠") == "2580" && PINInput.digits(in: "1a2½3 456") == "1234")
        await #expect(throws: PINError.self) { try await auth().setPIN("٢٥٨٠") }
        await #expect(throws: PINError.self) { try await auth().setPIN("123") }
    }
    @Test func oneCheckIsSlowButNotTooSlow() throws {
        let start = ContinuousClock.now
        _ = try PINHash(pin: "2580")
        let time = ContinuousClock.now - start
        print("PIN check time:", time)
        #expect(time > .milliseconds(20) && time < .seconds(2))
    }
}
