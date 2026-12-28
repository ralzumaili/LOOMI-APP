import PDFKit
import SwiftUI

/// CAR-09.
struct ReportPreviewView: View {
    @Bindable var history: HistoryViewModel
    @State var model: ReportViewModel
    let back: () -> Void
    @State private var place = PagePlace()
    @State private var panel = PanelAnchor()
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        VStack(spacing: 14) {
            PeriodPicker(model: history).frame(maxWidth: 620)
            preview.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .safeAreaInset(edge: .bottom, spacing: 0) { if case .ready(let url) = model.state { buttons(url) } }
        .loomiCanvas()
        .navigationTitle(L10n.string("report.preview.title"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.opened() }
        .task(id: history.period) { await model.create(history.summary()) }
        .onDisappear { model.close() }
        .alert("report.error.title", isPresented: $model.failed) {
            Button("common.cancel", role: .cancel, action: back)
            Button("common.try_again") { Task { await model.create(history.summary()) } }
        } message: { Text("report.error.note") }
    }

    @ViewBuilder private var preview: some View {
        switch model.state {
        case .creating: ProgressView().tint(LoomiColor.accent)
        case .empty: ScrollView { EmptyHistory() }
        case .ready(let url):
            VStack(spacing: 8) {
                ReportPages(url: url, showsTwo: width == .regular, place: $place).id(history.period)
                    .accessibilityIdentifier("report.pages")
                if place.count > (width == .regular ? 2 : 0) {
                    Text(L10n.string("report.page", place.page, place.count))
                        .font(.footnote).foregroundStyle(LoomiColor.textSecondary).accessibilityIdentifier("report.page")
                }
            }
        }
    }

    private func buttons(_ url: URL) -> some View {
        let stack = width == .regular ? AnyLayout(HStackLayout(spacing: 20)) : AnyLayout(VStackLayout(spacing: 6))
        return stack {
            Button("report.share") { model.panelOpened(); panel.share(url, closed: model.panelClosed) }
                .buttonStyle(LoomiPrimaryButtonStyle())
                .accessibilityIdentifier("report.share")
            Group {
                if width == .regular {
                    Button("report.print") { printReport(url) }.buttonStyle(LoomiPlainButtonStyle())
                } else {
                    Button { printReport(url) } label: {
                        Text("report.print").font(.headline).foregroundStyle(LoomiColor.accent).frame(maxWidth: .infinity, minHeight: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
            }
            .accessibilityIdentifier("report.print")
        }
        .background { PanelAnchorView(anchor: panel) }
        .frame(maxWidth: 620)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(LoomiColor.canvas)
    }
    private func printReport(_ url: URL) { model.panelOpened(); panel.print(url, closed: model.panelClosed) }
}

struct PagePlace: Equatable { var page = 1, count = 0 }

/// The real PDF. One page on iPhone, two beside each other on iPad.
private struct ReportPages: UIViewRepresentable {
    let url: URL
    let showsTwo: Bool
    @Binding var place: PagePlace

    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.backgroundColor = .clear
        view.pageShadowsEnabled = false
        view.pageBreakMargins = UIEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
        view.displaysRTL = L10n.isArabic
        view.displayMode = showsTwo ? .twoUpContinuous : .singlePage
        view.displayDirection = showsTwo ? .vertical : .horizontal
        if !showsTwo { view.usePageViewController(true) }
        view.document = PDFDocument(url: url)
        view.autoScales = true
        context.coordinator.watch(view) { place = $0 }
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator() }
    static func dismantleUIView(_ view: PDFView, coordinator: Coordinator) { coordinator.stop() }

    @MainActor final class Coordinator {
        private var observer: (any NSObjectProtocol)?
        func watch(_ view: PDFView, changed: @escaping @MainActor (PagePlace) -> Void) {
            let tell: @MainActor @Sendable () -> Void = { [weak view] in
                guard let view, let document = view.document else { return }
                changed(PagePlace(page: view.currentPage.map { document.index(for: $0) + 1 } ?? 1, count: document.pageCount))
            }
            observer = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: view, queue: .main) { _ in MainActor.assumeIsolated(tell) }
            Task { tell() }
        }
        func stop() { observer.map(NotificationCenter.default.removeObserver) }
    }
}

/// Opens the system panels for sharing and printing. On iPad they point at the buttons.
@MainActor final class PanelAnchor {
    fileprivate let view = UIView()

    func share(_ url: URL, closed: @escaping () -> Void) {
        guard let front = view.window?.rootViewController.map(Self.front) else { return closed() }
        let panel = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        panel.completionWithItemsHandler = { _, _, _, _ in closed() }
        panel.popoverPresentationController?.sourceView = view
        panel.popoverPresentationController?.sourceRect = view.bounds
        front.present(panel, animated: true)
    }
    func print(_ url: URL, closed: @escaping () -> Void) {
        let controller = UIPrintInteractionController.shared
        let info = UIPrintInfo.printInfo()
        info.outputType = .general
        info.jobName = url.deletingPathExtension().lastPathComponent
        controller.printInfo = info
        controller.printingItem = url
        let done: UIPrintInteractionController.CompletionHandler = { _, _, _ in closed() }
        let opened = UIDevice.current.userInterfaceIdiom == .pad
            ? controller.present(from: view.bounds, in: view, animated: true, completionHandler: done)
            : controller.present(animated: true, completionHandler: done)
        if !opened { closed() }
    }
    private static func front(_ start: UIViewController) -> UIViewController { start.presentedViewController.map(front) ?? start }
}
private struct PanelAnchorView: UIViewRepresentable {
    let anchor: PanelAnchor
    func makeUIView(context: Context) -> UIView {
        anchor.view.isUserInteractionEnabled = false
        return anchor.view
    }
    func updateUIView(_ view: UIView, context: Context) {}
}
