import CoreText
import UIKit

/// The system font builds Arabic letters from separate dots, and a PDF keeps those parts as its text: search, copy and VoiceOver read nonsense.
/// So the letters are drawn as shapes, which look exactly the same, and the real words lie invisibly on top in a font that keeps them whole.
enum ReadableArabic {
    static func isNeeded(for text: String) -> Bool { text.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) } }

    static func draw(_ text: NSAttributedString, in rect: CGRect, context: CGContext) {
        let area = CGPath(rect: CGRect(origin: .zero, size: rect.size), transform: nil)
        let frame = CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(text), CFRange(), area, nil)
        guard let lines = CTFrameGetLines(frame) as? [CTLine] else { return }
        var origins = [CGPoint](repeating: .zero, count: lines.count)
        CTFrameGetLineOrigins(frame, CFRange(), &origins)

        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)      // Core Text counts from the bottom
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        for (line, origin) in zip(lines, origins) {
            drawShapes(of: line, at: origin, context: context)
            drawWords(of: line, in: text, at: origin, context: context)
        }
        context.restoreGState()
    }

    private static func drawShapes(of line: CTLine, at origin: CGPoint, context: CGContext) {
        for run in CTLineGetGlyphRuns(line) as? [CTRun] ?? [] {
            let count = CTRunGetGlyphCount(run), attributes = CTRunGetAttributes(run) as NSDictionary
            guard let font = attributes[NSAttributedString.Key.font] as? UIFont, let color = attributes[NSAttributedString.Key.foregroundColor] as? UIColor else { continue }
            var glyphs = [CGGlyph](repeating: 0, count: count), places = [CGPoint](repeating: .zero, count: count)
            CTRunGetGlyphs(run, CFRange(), &glyphs)
            CTRunGetPositions(run, CFRange(), &places)
            for (glyph, place) in zip(glyphs, places) {
                var move = CGAffineTransform(translationX: origin.x + place.x, y: origin.y + place.y)
                if let shape = CTFontCreatePathForGlyph(font, glyph, &move) { context.addPath(shape) }
            }
            context.setFillColor(color.cgColor)
            context.fillPath()
        }
    }

    /// As wide as the visible line, so that a selection covers it.
    private static func drawWords(of line: CTLine, in text: NSAttributedString, at origin: CGPoint, context: CGContext) {
        let range = CTLineGetStringRange(line), width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let words = NSMutableAttributedString(attributedString: text.attributedSubstring(from: NSRange(location: range.location, length: range.length)))
        let whole = NSRange(location: 0, length: words.length)
        func fitted(_ size: CGFloat) -> CTLine {
            words.addAttribute(.font, value: UIFont(name: "GeezaPro", size: size) ?? .systemFont(ofSize: size), range: whole)
            return CTLineCreateWithAttributedString(words)
        }
        let used = CTLineGetTypographicBounds(fitted(10), nil, nil, nil)
        guard used > 0, width > 0 else { return }
        context.setTextDrawingMode(.invisible)
        context.textPosition = origin
        CTLineDraw(fitted(10 * width / used), context)
        context.setTextDrawingMode(.fill)
    }
}
