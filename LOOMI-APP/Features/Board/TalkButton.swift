import SwiftUI

/// Talk to LOOMI, on both boards. While speech recognition is not ready it is dimmed, carries a small lock and cannot be pressed.
/// It never asks for the microphone. Lime means "you can press this", so only the open button is lime.
struct TalkButton: View {
    enum Shape { case wide(height: CGFloat), tile(height: CGFloat) }

    let shape: Shape
    let radius: CGFloat
    let isRegular: Bool
    /// From SpeechFeature. The lock goes away by itself.
    let isAvailable: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) { label }
            .buttonStyle(TalkStyle(radius: radius, isAvailable: isAvailable))
            .disabled(!isAvailable)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .accessibilityLabel(Text(isAvailable ? "a11y.talk" : "a11y.talk.locked"))
            .accessibilityIdentifier("board.talk")
    }

    @ViewBuilder private var label: some View {
        switch shape {
        case .wide(let height):
            HStack(spacing: 14) {
                Image(systemName: "mic.fill").font(isRegular ? .largeTitle : .title)
                Text("aac.talk.tile").font((isRegular ? Font.largeTitle : .title).bold())
                if !isAvailable { Image(systemName: "lock.fill").font(isRegular ? .title2 : .title3) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: height)
        case .tile(let height):
            VStack(spacing: 8) {
                Image(systemName: "mic.fill").font(isRegular ? .system(size: 52) : .largeTitle).frame(maxHeight: .infinity)
                Text("aac.talk.tile").font((isRegular ? Font.title3 : .callout).weight(.semibold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 4)
            .padding(.top, isRegular ? 14 : 12)
            .padding(.bottom, isRegular ? 14 : 10)
            .frame(maxWidth: .infinity, minHeight: height, maxHeight: .infinity)
            .overlay(alignment: .topTrailing) {
                if !isAvailable { Image(systemName: "lock.fill").font(isRegular ? .title3 : .footnote).padding(isRegular ? 16 : 11) }
            }
        }
    }

    private struct TalkStyle: ButtonStyle {
        @Environment(\.colorSchemeContrast) private var contrast
        let radius: CGFloat
        let isAvailable: Bool
        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .foregroundStyle(isAvailable ? LoomiColor.onAction : LoomiColor.textSecondary)
                .background(isAvailable ? (configuration.isPressed ? LoomiColor.actionPressed : LoomiColor.action) : LoomiColor.surface, in: shape)
                .overlay { if !isAvailable { shape.strokeBorder(contrast == .increased ? LoomiColor.border : LoomiColor.separator, lineWidth: 1.5) } }
                .contentShape(shape)
        }
    }
}
