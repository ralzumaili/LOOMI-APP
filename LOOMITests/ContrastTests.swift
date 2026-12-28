import Testing
import UIKit

/// The words on every surface, measured from the colour assets. 4.5 to 1 is the WCAG AA value for normal text.
@Suite struct ContrastTests {
    private func light(_ name: String, _ style: UIUserInterfaceStyle) throws -> Double {
        let color = try #require(UIColor(named: name)).resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let part = { (c: CGFloat) -> Double in c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * part(r) + 0.7152 * part(g) + 0.0722 * part(b)
    }
    @Test(arguments: [UIUserInterfaceStyle.dark, .light]) func wordsCanBeRead(style: UIUserInterfaceStyle) throws {
        var pairs = [("textPrimary", "canvas"), ("textPrimary", "surface"), ("textPrimary", "surfaceRaised"), ("textPrimary", "surfacePressed"),
                     ("textSecondary", "canvas"), ("textSecondary", "surface"), ("onAction", "action"), ("attention", "canvas"), ("attention", "surface")]
        pairs.append(("brandWhite", style == .dark ? "surfacePressed" : "brandCharcoal"))       // Get someone on the Home board
        for (text, ground) in pairs {
            let a = try light(text, style), b = try light(ground, style)
            let ratio = (max(a, b) + 0.05) / (min(a, b) + 0.05)
            #expect(ratio >= 4.5, "\(text) on \(ground): \(ratio)")
        }
    }
}
