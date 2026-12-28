import UIKit

protocol ReportRenderer: Sendable {
    /// Writes the PDF on the device and returns the file.
    func render(_ summary: ReportSummary) async throws -> URL
}

/// The files of the report. They are temporary, and their names have dates only.
enum ReportFiles {
    static let folder = FileManager.default.temporaryDirectory.appending(path: "LOOMI-Reports", directoryHint: .isDirectory)
    static func name(_ summary: ReportSummary, dates: LoomiDates) -> String {
        "LOOMI-Report-\(dates.fileDay(summary.from))-to-\(dates.fileDay(summary.to)).pdf"
    }
    static func write(_ data: Data, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.complete])
        let url = folder.appending(path: name)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        return url
    }
    /// At launch, and when a preview closes.
    static func deleteAll() { try? FileManager.default.removeItem(at: folder) }
}

/// RPT-01 and RPT-02: A4, white, real text. Positions are those of the V4.2 layout, mirrored in Arabic.
struct PDFReportRenderer: ReportRenderer {
    var isArabic = L10n.isArabic
    var timeZone: TimeZone = .autoupdatingCurrent
    static let page = CGRect(x: 0, y: 0, width: 595, height: 842)

    private var dates: LoomiDates { .report(isArabic: isArabic, timeZone: timeZone) }

    func render(_ summary: ReportSummary) async throws -> URL {
        let url = try await Task.detached(priority: .userInitiated) {
            try ReportFiles.write(data(summary), name: ReportFiles.name(summary, dates: dates))
        }.value
        return url
    }

    func data(_ summary: ReportSummary) -> Data {
        let title = text("report.title")
        let format = UIGraphicsPDFRendererFormat()
        format.documentInfo = [kCGPDFContextTitle as String: title, kCGPDFContextCreator as String: "LOOMI"]
        return UIGraphicsPDFRenderer(bounds: Self.page, format: format).pdfData { context in
            context.cgContext.addDocumentMetadata(metadata(title: title))
            draw(summary, in: context)
        }
    }

    /// Title and language, so that a reader speaks the right language.
    private func metadata(title: String) -> CFData {
        let language = isArabic ? "ar" : "en"
        return Data("""
        <?xpacket begin="\u{FEFF}" id="W5M0MpCehiHzreSzNTczkc9d"?><x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">\
        <rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title><rdf:Alt><rdf:li xml:lang="x-default">\(title)</rdf:li></rdf:Alt></dc:title>\
        <dc:language><rdf:Bag><rdf:li>\(language)</rdf:li></rdf:Bag></dc:language></rdf:Description></rdf:RDF></x:xmpmeta><?xpacket end="w"?>
        """.utf8) as CFData
    }

    private func text(_ key: String, _ values: any CVarArg...) -> String { L10n.string(key, locale: dates.locale, values: values) }
    private func number(_ value: Int) -> String { value.formatted(.number.locale(dates.locale)) }

    // MARK: Pages

    private static let bottom: CGFloat = 788
    private static let logRow: CGFloat = 27

    private func draw(_ summary: ReportSummary, in context: UIGraphicsPDFRendererContext) {
        // A long name, or a period in two months, takes more lines. Everything below moves down.
        let extra = max(0, facts(summary).map { height(of: $0.value, width: $0.width, style: .strong) }.max() ?? 13) - 13
        // How many rows of the log fit on each page.
        let firstRows = max(0, Int((Self.bottom - 598 - extra) / Self.logRow))
        let line = [summary.beneficiaryName, summary.activityName, dates.period(summary.from, summary.to)].joined(separator: " · ")
        let lineExtra = max(0, height(of: line, width: 511, style: .plain) - 13)
        let nextRows = max(1, Int((Self.bottom - 170 - lineExtra) / Self.logRow))
        var rest = summary.sessions
        var log = [Array(rest.prefix(firstRows))]
        rest.removeFirst(log[0].count)
        while !rest.isEmpty { log.append(Array(rest.prefix(nextRows))); rest.removeFirst(log[log.count - 1].count) }
        let pages = log.count + 1

        for (index, rows) in log.enumerated() {
            context.beginPage()
            frame(page: index + 1, of: pages)
            var y: CGFloat
            if index == 0 {
                firstPage(summary, extra: extra)
                y = 548 + extra
            } else {
                heading(line, extra: lineExtra)
                y = 118 + lineExtra
            }
            string(text("report.log.title"), 42, y, 511, .heading)
            y = logTable(rows, of: summary, y: y + (index == 0 ? 24 : 26))
            if index == log.count - 1, y + 34 <= Self.bottom { string(text("report.continues"), 42, max(y + 21, 0), 511, .plain) }
        }
        context.beginPage()
        frame(page: pages, of: pages)
        heading(line, extra: lineExtra)
        stepPage(summary, y: 118 + lineExtra)
    }

    private func frame(page: Int, of pages: Int) {
        fill(rect(0, 0, 595, 8), .lime)
        UIBezierPath(roundedRect: rect(42, 30, 34, 34), cornerRadius: 8).fill(with: .ink)
        UIImage(named: "loomi_face_happy").map { image in
            let box = rect(46, 37, 26, 19), scale = min(box.width / image.size.width, box.height / image.size.height)
            let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            image.draw(in: CGRect(x: box.midX - size.width / 2, y: box.midY - size.height / 2, width: size.width, height: size.height))
        }
        string(text("common.loomi"), 86, 36, 120, .brand)
        string(text("report.audience"), 353, 41, 200, .plain, .end)
        fill(rect(42, 796, 511, 1), .rule)
        string(text("report.limited"), 42, 806, 380, .plain)
        string(text("report.page", page, pages), 443, 806, 110, .plain, .end)
    }

    private func heading(_ line: String, extra: CGFloat) {
        string(line, 42, 80, 511, .plain)
        fill(rect(42, 102 + extra, 511, 1), .rule)
    }

    private func facts(_ summary: ReportSummary) -> [(key: String, value: String, x: CGFloat, width: CGFloat)] {
        [("report.beneficiary", summary.beneficiaryName, 42, 92), ("report.activity", summary.activityName, 138, 118),
         ("report.period", dates.period(summary.from, summary.to), 260, 156), ("report.generated", dates.fullDay(summary.generatedAt), 420, 131)]
    }

    private func firstPage(_ summary: ReportSummary, extra: CGFloat) {
        string(text("report.title"), 42, 81, 511, .title)
        for (key, value, x, width) in facts(summary) {
            string(text(key), x, 118, width, .plain)
            string(value, x, 135, width, .strong)
        }
        let y = extra
        fill(rect(42, 160 + y, 511, 1), .rule)
        UIBezierPath(roundedRect: rect(42, 174 + y, 511, 46), cornerRadius: 10).fill(with: .fill)
        let disclaimer = text("report.disclaimer"), used = height(of: disclaimer, width: 487, style: .plain)
        string(disclaimer, 54, 197 + y - used / 2, 487, .plain)

        let totals = [("report.completed_sessions", text("report.completed_value", summary.completedCount, summary.sessions.count), "report.completed_note"),
                      ("history.help", number(summary.helpCount), "report.help_note"),
                      ("report.replays_total", number(summary.replayCount), "report.replays_note")]
        for (index, total) in totals.enumerated() {
            let x = 42 + CGFloat(index) * 174
            let card = UIBezierPath(roundedRect: rect(x + 0.5, 234.5 + y, 162, 81), cornerRadius: 10)
            ReportColor.rule.color.setStroke()
            card.lineWidth = 1
            card.stroke()
            string(text(total.0), x + 12, 245 + y, 139, .label)
            string(total.1, x + 12, 262 + y, 139, .number)
            string(text(total.2), x + 12, 295 + y, 139, .plain)
        }
        chart(summary, y: y)
    }

    private func chart(_ summary: ReportSummary, y: CGFloat) {
        let most = summary.steps.count
        string(text("report.chart.title", most), 42, 334 + y, 350, .heading)
        for (x, key, color) in [(CGFloat(407), "history.status.completed", ReportColor.lime), (485, "history.status.stopped", .stopped)] {
            UIBezierPath(roundedRect: rect(x, 337 + y, 10, 10), cornerRadius: 3).fill(with: color)
            string(text(key), x + 15, 336 + y, 58, .plain)
        }
        for (value, lineY) in [(0, CGFloat(486)), (most / 2, 430), (most, 374)] {
            fill(rect(66, lineY + y, 487, 1), .rule)
            string(number(value), 42, lineY - 6 + y, 22, .plain)
        }
        let shown = Array(summary.sessions.prefix(10).reversed())       // the oldest at the start
        let slot = 487 / CGFloat(max(shown.count, 1))
        for (index, session) in shown.enumerated() {
            let x = 66 + CGFloat(index) * slot, marked = min(session.marked.count, most)
            let barHeight = most == 0 ? 0 : 112 * CGFloat(marked) / CGFloat(most)
            if barHeight > 0 {
                let bar = rect(x + slot / 2 - 17, 486 - barHeight + y, 34, barHeight)
                UIBezierPath(roundedRect: bar, byRoundingCorners: [.topLeft, .topRight], cornerRadii: CGSize(width: 4, height: 4)).fill(with: session.isCompleted ? .lime : .stopped)
            }
            string(number(marked), x, 486 - barHeight - 15 + y, slot, .strong, .center)
            string(shown.count > 5 ? dates.shortDay(session.startedAt) : dates.day(session.startedAt), x, 492 + y, slot, .plain, .center)
        }
        var note = text("report.chart.summary", summary.completedCount, summary.sessions.count - summary.completedCount)
        if summary.sessions.count > shown.count { note += " " + text("report.chart.limited", summary.sessions.count) }
        string(note, 42, 514 + y, 511, .plain)
    }

    private typealias Column = (x: CGFloat, width: CGFloat)

    private func tableHead(_ keys: [String], _ columns: [Column], y: CGFloat) {
        UIBezierPath(roundedRect: rect(42, y, 511, 26), cornerRadius: 6).fill(with: .fill)
        for (key, column) in zip(keys, columns) { string(text(key), column.x, y + 7, column.width, .strong) }
    }

    /// Returns the end of the table.
    private func logTable(_ rows: [SessionRecord], of summary: ReportSummary, y start: CGFloat) -> CGFloat {
        let columns: [Column] = [(52, 162), (222, 74), (304, 74), (386, 82), (472, 78)]
        guard !rows.isEmpty else { return start }
        tableHead(["report.log.date", "session.status", "report.log.steps", "history.help", "session.replays"], columns, y: start)
        var y = start + 26
        for session in rows {
            let cells = [dates.dayAndTime(session.startedAt), text(session.statusKey), text("report.completed_value", session.marked.count, summary.steps.count),
                         number(session.helpCount), number(session.replayCount)]
            for (index, cell) in cells.enumerated() { string(cell, columns[index].x, y + 7, columns[index].width, index == 0 ? .strong : .dark) }
            y += Self.logRow
            fill(rect(42, y, 511, 1), .rule)
        }
        return y
    }

    private func stepPage(_ summary: ReportSummary, y start: CGFloat) {
        string(text("session.step_details"), 42, start, 511, .heading)
        let columns: [Column] = [(52, 206), (266, 102), (376, 92), (472, 78)]
        tableHead(["report.step", "report.marked", "history.help", "session.replays"], columns, y: start + 26)
        var y = start + 52
        for step in summary.steps {
            let cells = ["\(number(step.number)). \(step.name)", text("report.marked_value", summary.markedSessions(step), summary.sessions.count),
                         number(summary.help(step)), number(summary.replays(step))]
            for (index, cell) in cells.enumerated() { string(cell, columns[index].x, y + 10, columns[index].width, index == 0 ? .strong : .dark) }
            y += 32
            fill(rect(42, y, 511, 1), .rule)
        }
        string(text("report.notes"), 42, y + 26, 511, .heading)
        y += 57
        for key in ["report.note.marked", "report.note.replays", "report.note.stopped", "report.note.not_collected"] {
            UIBezierPath(ovalIn: rect(44, y + 5, 4, 4)).fill(with: .ink)
            y += max(13, string(text(key), 56, y, 497, .dark)) + 21
        }
    }

    // MARK: Drawing

    private enum Align { case start, center, end }

    fileprivate enum Style {
        case title, brand, heading, number, strong, label, plain, dark
        var font: UIFont {
            switch self {
            case .title: .systemFont(ofSize: 20, weight: .bold)
            case .brand: .systemFont(ofSize: 17, weight: .semibold)
            case .heading: .systemFont(ofSize: 12, weight: .semibold)
            case .number: .systemFont(ofSize: 22, weight: .bold)
            case .strong, .label: .systemFont(ofSize: 9.5, weight: .semibold)
            case .plain, .dark: .systemFont(ofSize: 9.5)
            }
        }
        var color: ReportColor { self == .plain || self == .label ? .secondary : .ink }
        var lineHeight: CGFloat {
            switch self {
            case .title: 26
            case .brand: 22
            case .heading: 16
            case .number: 28
            default: 13
            }
        }
    }

    /// The designed place, or its mirror in Arabic.
    private func rect(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: isArabic ? Self.page.width - x - width : x, y: y, width: width, height: height)
    }
    private func fill(_ rect: CGRect, _ color: ReportColor) {
        color.color.setFill()
        UIRectFill(rect)
    }
    private func attributed(_ string: String, _ style: Style, _ align: Align = .start) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.baseWritingDirection = isArabic ? .rightToLeft : .leftToRight
        paragraph.alignment = align == .center ? .center : (align == .start) == isArabic ? .right : .left
        paragraph.minimumLineHeight = style.lineHeight
        paragraph.maximumLineHeight = style.lineHeight
        let offset = (style.lineHeight - style.font.lineHeight) / 2
        return NSAttributedString(string: string, attributes: [.font: style.font, .foregroundColor: style.color.color, .paragraphStyle: paragraph, .baselineOffset: max(0, offset)])
    }
    private func height(of string: String, width: CGFloat, style: Style) -> CGFloat {
        ceil(attributed(string, style).boundingRect(with: CGSize(width: width, height: 10_000), options: .usesLineFragmentOrigin, context: nil).height)
    }
    /// Draws the text and returns its height. Long texts wrap and are never cut.
    @discardableResult private func string(_ string: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ style: Style, _ align: Align = .start) -> CGFloat {
        let used = height(of: string, width: width, style: style)
        let text = attributed(string, style, align), place = rect(x, y, width, used)
        if ReadableArabic.isNeeded(for: string), let context = UIGraphicsGetCurrentContext() {
            ReadableArabic.draw(text, in: place, context: context)
        } else {
            text.draw(with: place, options: .usesLineFragmentOrigin, context: nil)
        }
        return used
    }
}

/// The fixed colours of the report. They are the same in Dark and Light.
private enum ReportColor: String {
    case ink = "reportInk", secondary = "reportSecondary", rule = "reportRule", fill = "reportFill", lime = "reportLime", stopped = "reportStopped"
    var color: UIColor { UIColor(named: rawValue) ?? .black }
}
private extension UIBezierPath {
    func fill(with color: ReportColor) { color.color.setFill(); fill() }
}
