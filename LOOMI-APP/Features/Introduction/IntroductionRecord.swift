import Foundation

/// Remembers on this device that the introduction was read or skipped, so that it is shown once.
/// One plain yes or no, nothing about a person. It is not in the SwiftData store, so the stores of earlier versions stay as they are.
struct IntroductionRecord {
    private static let key = "introductionCompleted"
    let defaults: UserDefaults

    var isCompleted: Bool { defaults.bool(forKey: Self.key) }
    func complete() { defaults.set(true, forKey: Self.key) }
}
