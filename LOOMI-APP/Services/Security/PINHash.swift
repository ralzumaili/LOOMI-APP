import CommonCrypto
import Foundation

/// The saved form of the PIN: a random salt and a slow PBKDF2 result. The PIN itself is never saved.
struct PINHash: Codable, Equatable, Sendable {
    /// Kept with the hash, so a later version can raise it. Measure the time of one check on the oldest supported device.
    static let currentRounds: UInt32 = 600_000

    let salt: Data
    let rounds: UInt32
    let hash: Data

    init(pin: String, rounds: UInt32 = PINHash.currentRounds) throws {
        var bytes = [UInt8](repeating: 0, count: 16)
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        guard status == errSecSuccess else { throw KeychainError(status: status) }
        salt = Data(bytes)
        self.rounds = rounds
        hash = try Self.derive(pin, salt: salt, rounds: rounds)
    }

    func matches(_ pin: String) throws -> Bool {
        let other = try Self.derive(pin, salt: salt, rounds: rounds)
        guard other.count == hash.count else { return false }
        return zip(other, hash).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0   // always looks at every byte
    }

    private static func derive(_ pin: String, salt: Data, rounds: UInt32) throws -> Data {
        var result = [UInt8](repeating: 0, count: Int(CC_SHA256_DIGEST_LENGTH))
        let saltBytes = [UInt8](salt)
        let status = CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), pin, pin.utf8.count, saltBytes, saltBytes.count,
                                          CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &result, result.count)
        guard status == kCCSuccess else { throw KeychainError(status: status) }
        return Data(result)
    }
}

/// One press on the keypad or on a hardware keyboard.
enum PINKey: Equatable { case digit(Int), delete }

/// The rules of typing a PIN, the same for creating, repeating and checking it.
enum PINInput {
    static let length = 4
    /// Never more than four digits. Delete takes the last one away.
    static func apply(_ key: PINKey, to pin: String) -> String {
        switch key {
        case .digit(let digit): digits(in: pin + String(digit))
        case .delete: String(pin.dropLast())
        }
    }
    /// Four digits at most, always 0 to 9. An Arabic keyboard types ٠ to ٩, which must be the same PIN.
    static func digits(in text: String) -> String {
        String(text.compactMap { $0.wholeNumberValue }.filter { (0...9).contains($0) }.prefix(length).map { Character(String($0)) })
    }
}
