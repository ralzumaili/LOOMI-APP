import Foundation
import SwiftData
import Testing
import UIKit
@testable import LOOMI

@MainActor @Suite struct IntroductionTests {
    private final class Flag { var count = 0 }
    private let finished = Flag(), defaults = TestDefaults.fresh()
    private func model() -> IntroductionViewModel {
        IntroductionViewModel(record: IntroductionRecord(defaults: defaults), finished: { [finished] in finished.count += 1 })
    }

    @Test func welcomeThenFourPagesThenSetup() {
        let model = model()
        #expect(model.page == nil && model.pages.count == 4)
        var seen: [String] = []
        for _ in 0..<4 { model.next(); seen.append(model.page?.id ?? "") }
        #expect(seen == ["companion", "steps", "express", "progress"])
        #expect(finished.count == 0 && !IntroductionRecord(defaults: defaults).isCompleted, "reading is not finishing")
        model.next()
        #expect(finished.count == 1 && IntroductionRecord(defaults: defaults).isCompleted)
    }
    @Test func backGoesToTheWelcomePageAndNoFurther() {
        let model = model()
        model.next(); model.next(); model.back()
        #expect(model.index == 0)
        model.back(); model.back()
        #expect(model.index == nil && finished.count == 0)
    }
    @Test func skipFinishesFromAnyPage() {
        let model = model()
        model.next(); model.skip()
        #expect(finished.count == 1 && IntroductionRecord(defaults: defaults).isCompleted)
    }
    @Test func everyPictureExists() {
        for page in IntroductionPage.all { #expect(UIImage(named: page.imageAsset) != nil, "\(page.imageAsset)") }
    }
    /// First launch, after the introduction, and after setup. Somebody who used an earlier version never sees the introduction.
    @Test func theAppStartsAtTheRightPlace() async throws {
        await ReportFolder.take(); defer { ReportFolder.giveBack() }
        let container = try LoomiStore.inMemory()
        func start(_ defaults: UserDefaults) throws -> AppPhase {
            try AppDependencies(container: container, secrets: FakeSecrets(), defaults: defaults).router.phase
        }
        #expect(try start(defaults) == .introduction)
        IntroductionRecord(defaults: defaults).complete()
        #expect(try start(defaults) == .onboarding)
        try SwiftDataProfileRepository(context: container.mainContext).create(name: "Test", addressForm: .masculine, voice: .voice1)
        let preferences = SwiftDataPreferencesRepository(context: container.mainContext)
        try preferences.load().setupCompleted = true
        try preferences.save()
        #expect(try start(defaults) == .main)
        #expect(try start(TestDefaults.fresh()) == .main, "an upgrade from 1.0 (3) goes straight to Home")
    }
}
