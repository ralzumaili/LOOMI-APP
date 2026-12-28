import SwiftUI

/// The colour tokens of the V4.2 design system. Dark and light values are in LOOMIAssets.xcassets.
enum LoomiColor {
    static let canvas = Color("canvas")
    static let surface = Color("surface")
    static let surfaceRaised = Color("surfaceRaised")
    static let surfacePressed = Color("surfacePressed")
    static let textPrimary = Color("textPrimary")
    static let textSecondary = Color("textSecondary")
    static let separator = Color("separator")
    static let border = Color("border")
    static let action = Color("action")
    static let actionPressed = Color("actionPressed")
    static let onAction = Color("onAction")
    static let accent = Color("accent")
    static let attention = Color("attention")
    static let brandLime = Color("brandSignatureLime")
    static let brandCharcoal = Color("brandCharcoal")
    static let brandWhite = Color("brandWhite")
    static let toggleOn = Color("toggleOn")
    static let confetti = [Color("confettiLime"), Color("confettiBlue"), Color("confettiSunflower"), Color("confettiViolet"), Color("confettiPink")]
}

enum LoomiRadius {
    static let button: CGFloat = 16
    static let list: CGFloat = 20
    static let large: CGFloat = 24       // Done and the LOOMI button on a step
    static let tile: CGFloat = 32
    static let tilePad: CGFloat = 40
}

extension View {
    /// The canvas behind a whole screen, also behind the keyboard and during a push.
    func loomiCanvas() -> some View {
        background { LoomiColor.canvas.ignoresSafeArea() }
            .containerBackground(LoomiColor.canvas, for: .navigation)
    }

    /// A filled card with a thin outline. With Increase Contrast the outline is stronger.
    func loomiCard(_ fill: Color, radius: CGFloat, outline: Color = LoomiColor.separator) -> some View {
        modifier(LoomiCard(fill: fill, radius: radius, outline: outline))
    }
}

private struct LoomiCard: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let fill: Color
    let radius: CGFloat
    let outline: Color

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(fill, in: shape)
            .overlay { shape.strokeBorder(contrast == .increased ? LoomiColor.border : outline, lineWidth: contrast == .increased ? 2 : 1) }
            .contentShape(shape)
    }
}
