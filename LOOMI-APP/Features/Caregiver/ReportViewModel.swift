import Foundation
import Observation

/// CAR-09: create, show, share, print and delete.
@Observable @MainActor final class ReportViewModel {
    enum State: Equatable { case creating, ready(URL), empty }
    private(set) var state: State = .creating
    var failed = false

    @ObservationIgnored private let renderer: any ReportRenderer
    @ObservationIgnored private let deleteFiles: () -> Void
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var panelIsOpen = false
    @ObservationIgnored private var isClosed = false

    init(renderer: any ReportRenderer, deleteFiles: @escaping () -> Void = ReportFiles.deleteAll) {
        self.renderer = renderer
        self.deleteFiles = deleteFiles
    }

    /// Also after a new period. Only the newest one counts.
    func create(_ summary: ReportSummary) async {
        turn += 1
        let mine = turn
        failed = false
        guard !summary.sessions.isEmpty else { state = .empty; return }
        state = .creating
        do {
            let url = try await renderer.render(summary)
            guard !isClosed else { return deleteIfPossible() }
            if mine == turn { state = .ready(url) }
        } catch {
            if mine == turn, !isClosed { failed = true }
        }
    }

    func panelOpened() { panelIsOpen = true }
    func panelClosed() {
        panelIsOpen = false
        if isClosed { deleteIfPossible() }
    }
    func opened() { isClosed = false }
    /// The preview is gone. The file goes too, unless sharing or printing still needs it.
    func close() {
        isClosed = true
        deleteIfPossible()
    }
    private func deleteIfPossible() { if !panelIsOpen { deleteFiles() } }
}
