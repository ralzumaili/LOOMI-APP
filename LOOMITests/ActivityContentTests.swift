import Foundation
import Testing
import SwiftData
@testable import LOOMI

/// Everything that belongs to one activity comes from its JSON file, so that the next one needs no new screen.
@MainActor @Suite struct ActivityContentTests {
    private func brushing() throws -> ActivityContent {
        try #require(try BundledActivityRepository(context: LoomiStore.inMemory().mainContext).content(for: "ADL01"))
    }
    @Test func brushingTeethIsComplete() throws {
        let content = try brushing()
        #expect(content.steps.count == 10 && content.completion.audioLineID == "adl01_complete" && content.completion.messageKey == "completion.adl01.message")
        #expect(content.timer?.defaultSeconds == 120 && content.timer?.allowedSeconds == [60, 120, 180])
        #expect(content.steps.filter { $0.timerGroup != nil }.allSatisfy { $0.timerGroup == content.timer?.id })
        #expect(content.steps.filter { $0.timerGroup != nil }.map(\.number) == [4, 5, 6])
        let texts = [content.completion.messageKey, content.review.openKey, content.review.titleKey] + (content.timer.map { [$0.nameKey, $0.noteKey, $0.finishedKey] } ?? [])
        for key in texts { #expect(Bundle.main.localizedString(forKey: key, value: "MISSING", table: nil) != "MISSING", "\(key)") }
    }
    /// The same places as in the approved design. Before, they were written into the screen by picture name and step number.
    @Test func picturesAndClipsKeepTheirPlace() throws {
        let steps = try brushing().steps
        #expect(steps.filter { $0.imagePlacement == .closeUp }.map(\.number) == [4, 5, 6])
        #expect(steps.filter { $0.imagePlacement == .edgeToEdge }.map(\.number) == [9])
        #expect(steps.filter { $0.videoPlacement == .closeUp }.map(\.number) == [5, 6])
    }
    /// Another activity, only for this test: two steps, no timer, no clips. It is read by the same types.
    @Test func anActivityWithoutTimerAndClipsCanBeRead() throws {
        let keys = #"{"masculine":"m","feminine":"f"}"#, words = #"{"ar":"ا","en":"a"}"#
        func step(_ n: Int) -> String { #"{"stepID":"T\#(n)","number":\#(n),"imageAsset":"p","instructionKeys":\#(keys),"shortNameKey":"s","imageDescription":\#(words),"audioLineID":"l"}"# }
        let json = #"{"steps":[\#(step(1)),\#(step(2))],"timerGroups":[],"completion":{"messageKey":"c","imageAsset":"p","audioLineID":"e"},"review":{"openKey":"o","titleKey":"t"}}"#
        let content = try JSONDecoder().decode(ActivityContent.self, from: Data(json.utf8))
        #expect(content.steps.count == 2 && content.timer == nil && content.steps[0].videoAsset == nil && content.steps[0].timerGroup == nil)
    }
}
