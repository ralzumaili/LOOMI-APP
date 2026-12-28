import Foundation
import Observation

/// What a page of the introduction shows. The texts are in Localizable.xcstrings.
struct IntroductionPage: Identifiable, Equatable {
    let id: String
    let imageAsset: String
    var titleKey: String { "introduction.\(id).title" }
    var textKey: String { "introduction.\(id).text" }
    /// A short fact about this version, only where the page needs one.
    var noteKey: String?

    /// For the adult who prepares the app, not for the beneficiary. Only what this version can really do.
    static let all = [
        IntroductionPage(id: "companion", imageAsset: "loomi_offering_help"),
        IntroductionPage(id: "steps", imageAsset: "adl01_01_collect_supplies", noteKey: "introduction.steps.note"),
        IntroductionPage(id: "express", imageAsset: "aac_loomi_speaking"),
        IntroductionPage(id: "progress", imageAsset: "loomi_celebrating")
    ]
}

/// Welcome and then four pages, once, before setup.
@Observable @MainActor final class IntroductionViewModel {
    let pages = IntroductionPage.all
    /// Nil on the welcome page, which comes first.
    private(set) var index: Int?

    @ObservationIgnored private let record: IntroductionRecord
    @ObservationIgnored private let finished: () -> Void

    init(record: IntroductionRecord, finished: @escaping () -> Void) {
        self.record = record
        self.finished = finished
    }

    var page: IntroductionPage? { index.map { pages[$0] } }

    func next() {
        let following = (index ?? -1) + 1
        if following < pages.count { index = following } else { complete() }
    }
    func back() {
        guard let index else { return }
        self.index = index > 0 ? index - 1 : nil
    }
    func skip() { complete() }

    private func complete() {
        record.complete()
        finished()
    }
}
