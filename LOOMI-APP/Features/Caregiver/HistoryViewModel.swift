import Foundation
import Observation

/// CAR-07 to CAR-09 share the period and the sessions.
@Observable @MainActor final class HistoryViewModel {
    struct Today: Equatable { let image: String, feeling: String, time: String }

    var period: HistoryPeriod { didSet { if period != oldValue { load() } } }
    private(set) var records: [SessionRecord] = []
    private(set) var today: Today?
    private(set) var addressForm: AddressForm = .masculine
    private(set) var readingFailed = false
    @ObservationIgnored private var name = ""
    let steps: [ReportSummary.Step]
    let activityName: String

    @ObservationIgnored private let reader: HistoryReader
    @ObservationIgnored private let feelings: any TodayFeelingRepository
    @ObservationIgnored private let profiles: any ProfileRepository
    @ObservationIgnored private let board: AACBoard
    @ObservationIgnored private let dates: LoomiDates

    init(reader: HistoryReader, feelings: any TodayFeelingRepository, profiles: any ProfileRepository, board: AACBoard, dates: LoomiDates = .onScreen) {
        self.reader = reader
        self.feelings = feelings
        self.profiles = profiles
        self.board = board
        self.dates = dates
        steps = reader.steps()
        activityName = L10n.string(reader.activity()?.nameKey ?? "")
        period = HistoryPeriod(now: reader.now(), calendar: dates.calendar)
    }

    var days: (from: Date, to: Date) { period.days(now: reader.now(), calendar: dates.calendar) }
    var latestDay: Date { reader.now() }
    var completedCount: Int { records.count(where: \.isCompleted) }
    var helpCount: Int { records.reduce(0) { $0 + $1.helpCount } }
    func record(_ id: UUID) -> SessionRecord? { records.first { $0.id == id } }

    /// When a page appears, when the app comes back, and on a new day.
    func load() {
        readingFailed = false
        do {
            let profile = try profiles.load()
            addressForm = profile?.addressForm ?? .masculine
            name = profile?.name ?? ""
            today = try feelings.current(now: reader.now()).flatMap { saved in
                guard let feeling = saved.feeling, let item = board.item(feeling.itemID, in: .home) else { return nil }
                return Today(image: item.imageAsset, feeling: item.tile(addressForm), time: dates.time(saved.chosenAt))
            }
        } catch {
            today = nil
            readingFailed = true        // never "nothing chosen" when it could not be read
        }
        do {
            records = try reader.records(from: days.from, to: days.to, calendar: dates.calendar)
        } catch {
            records = []
            readingFailed = true
        }
    }

    /// What the report needs, and nothing about feelings.
    func summary() -> ReportSummary {
        ReportSummary(beneficiaryName: name, activityName: activityName, from: days.from, to: days.to,
                      generatedAt: reader.now(), steps: steps, sessions: records)
    }
}
