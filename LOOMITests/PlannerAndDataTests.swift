import Foundation
import SwiftData
import Testing
import UIKit
@testable import LOOMI

@Suite struct PlannerTests {
    typealias Input = ActivityOrderInput
    let a = Input(activityID: "A", defaultOrder: 1, availability: .implemented, isEnabled: true, caregiverOrder: nil)
    let b = Input(activityID: "B", defaultOrder: 2, availability: .implemented, isEnabled: true, caregiverOrder: 0)
    let locked = Input(activityID: "C", defaultOrder: 0, availability: .comingSoon, isEnabled: true, caregiverOrder: 0)
    let hidden = Input(activityID: "D", defaultOrder: 0, availability: .implemented, isEnabled: false, caregiverOrder: nil)
    let now = Date(), id = UUID()

    @Test func caregiverOrderFirstWithoutLockedAndHidden() {
        #expect(ActivityPlanner.eligible([a, b, locked, hidden]).map(\.activityID) == ["B", "A"])
    }
    @Test func startsResumesOrDoesNothing() {
        #expect(ActivityPlanner.cardAction(activities: [locked, hidden], openSessions: [], now: now) == .nothing)
        #expect(ActivityPlanner.cardAction(activities: [a], openSessions: [], now: now) == .start(activityID: "A"))
        #expect(ActivityPlanner.cardAction(activities: [a], openSessions: [.init(id: id, activityID: "A", lastActivityAt: now - 3600)], now: now) == .resume(sessionID: id))
        #expect(ActivityPlanner.cardAction(activities: [a], openSessions: [.init(id: id, activityID: "A", lastActivityAt: now - 4 * 3600)], now: now) == .start(activityID: "A"))
        #expect(ActivityPlanner.cardAction(activities: [a, locked], openSessions: [.init(id: id, activityID: "C", lastActivityAt: now)], now: now) == .start(activityID: "A"))
    }
    @Test func aClosedSessionStaysClosed() {
        #expect(nextStatus(.stopped, .resume) == .stopped && nextStatus(.completed, .stop) == .completed)
        #expect(nextStatus(.interrupted, .continueFromBoard) == .active)
    }
}

@MainActor @Suite struct DataTests {
    let container: ModelContainer
    let clock = Clock()
    var context: ModelContext { container.mainContext }
    init() throws { container = try LoomiStore.inMemory() }

    @Test func bundledContentDecodes() throws {
        let activities = BundledActivityRepository(context: context)
        #expect(try activities.activities().count == 9)
        #expect(try activities.activities().filter { $0.availability == .implemented }.map(\.activityID) == ["ADL01"])
        #expect(try activities.steps(for: "ADL01").map(\.number) == Array(1...10))
        #expect(try activities.steps(for: "ADL08").isEmpty)
    }
    @Test func comingSoonActivitiesGetNoRecord() throws {
        _ = try BundledActivityRepository(context: context).orderInputs()
        #expect(try context.fetch(FetchDescriptor<ActivitySetting>()).map(\.activityID) == ["ADL01"])
    }
    @Test func everyPictureInTheContentExists() throws {
        for step in try BundledActivityRepository(context: context).steps(for: "ADL01") {
            #expect(UIImage(named: step.imageAsset) != nil, "\(step.imageAsset)")
        }
        for name in ["loomi_waving", "loomi_waving_hand", "home_daily_activities", "aac_loomi_speaking", "loomi_face_happy"] + (try AACBoard.load().items.map(\.imageAsset)) { #expect(UIImage(named: name) != nil, "\(name)") }
        for name in ["canvas", "surface", "surfaceRaised", "surfacePressed", "textPrimary", "textSecondary", "separator", "border", "action", "actionPressed", "onAction", "accent", "attention", "launchCanvas", "brandSignatureLime", "brandCharcoal", "brandWhite"] {
            #expect(UIColor(named: name) != nil, "\(name)")
        }
    }
    @Test func defaultsAndCalmMode() throws {
        let preferences = try SwiftDataPreferencesRepository(context: context).load()
        #expect(preferences.appearance == .dark && preferences.celebrationSound && !preferences.buttonSounds && !preferences.calmMode && !preferences.setupCompleted)
        preferences.calmMode = true
        let effective = EffectiveSettings(global: preferences, activity: ActivitySetting(activityID: "ADL01"), systemReduceMotion: false)
        #expect(effective.reducesMotion && effective.speaksInstructions)
    }
    @Test func onlyOneProfile() throws {
        let profiles = SwiftDataProfileRepository(context: context)
        try profiles.create(name: "A", addressForm: .masculine, voice: .voice1)
        try profiles.create(name: "B", addressForm: .feminine, voice: .voice2)
        #expect(try context.fetchCount(FetchDescriptor<BeneficiaryProfile>()) == 1)
        #expect(try profiles.load()?.name == "B")
    }
    @Test func sessionRules() throws {
        let sessions = SwiftDataSessionRepository(context: context, now: { [clock] in clock.now })
        let session = try sessions.start(activityID: "ADL01", firstStepID: "ADL01_S01", timerSeconds: 120)
        for _ in 1...2 { try sessions.move(session, to: "ADL01_S02", marking: "ADL01_S01", status: .active, remainingSeconds: 120) }
        #expect(session.completions.count == 1)
        let last = clock.now
        clock.now += 4 * 3600 - 1
        try sessions.closeExpired(now: clock.now)
        #expect(session.status.isOpen)
        clock.now += 1
        try sessions.closeExpired(now: clock.now)
        #expect(session.status == .stopped && session.endedAt == last)
        try sessions.update(session, status: .active, remainingSeconds: 5)
        #expect(session.status == .stopped)
        #expect(try sessions.openSessions().isEmpty)
        context.delete(session)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<StepCompletionRecord>()) == 0)
    }
    @Test func todaysFeeling() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Riyadh")!
        func at(_ day: Int, _ hour: Int, _ minute: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
        let feelings = SwiftDataTodayFeelingRepository(context: context, calendar: calendar)
        #expect(try feelings.current(now: at(22, 8, 0)) == nil)
        try feelings.choose(.happy, now: at(22, 9, 41))
        try feelings.choose(.happy, now: at(22, 10, 0))
        #expect(try feelings.current(now: at(22, 10, 1))?.chosenAt == at(22, 9, 41))
        try feelings.choose(.sad, now: at(22, 11, 0))
        #expect(try feelings.current(now: at(22, 23, 59))?.feeling == .sad)
        #expect(try context.fetchCount(FetchDescriptor<TodayFeeling>()) == 1)
        #expect(try feelings.current(now: at(23, 0, 0)) == nil)
        #expect(try context.fetchCount(FetchDescriptor<TodayFeeling>()) == 0)
    }
    @Test func storeOnDiskReopensAndIsNotBackedUp() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            let first = try LoomiStore.onDisk(folder: folder)
            try SwiftDataProfileRepository(context: first.mainContext).create(name: "Test", addressForm: .feminine, voice: .voice2)
        }
        let second = try LoomiStore.onDisk(folder: folder)      // a context does not keep its container alive
        let again = try SwiftDataProfileRepository(context: second.mainContext).load()
        #expect(again?.name == "Test" && again?.addressForm == .feminine && again?.voice == .voice2)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
