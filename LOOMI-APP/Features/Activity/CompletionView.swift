import SwiftUI

/// ACT-11. Nothing starts by itself after it.
struct CompletionView: View {
    let content: ActivityContent.Completion
    let showsConfetti: Bool
    let savingFailed: Bool
    let home: () -> Void
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo: .largeTitle) private var padMessage: CGFloat = 40
    @AccessibilityFocusState private var messageIsFocused: Bool

    var body: some View {
        GeometryReader { space in
            let isPad = width == .regular
            let picture = min(isPad ? 440 : 359, space.size.height * 0.535)
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 8).frame(maxHeight: isPad ? 40 : 70)
                    Image(content.imageAsset).resizable().scaledToFit().frame(height: picture).accessibilityHidden(true)
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(LoomiColor.onAction, LoomiColor.action)
                        .font(.system(size: isPad ? 60 : 52, weight: .semibold))
                        .padding(.top, 20)
                        .accessibilityHidden(true)
                    Text(L10n.string(content.messageKey))
                        .font(isPad ? .system(size: padMessage, weight: .bold) : .title.bold())
                        .foregroundStyle(LoomiColor.textPrimary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 20)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($messageIsFocused)
                        .accessibilityIdentifier("completion.message")
                    if savingFailed { SavingFailedNote().padding(.top, 12) }
                    Spacer(minLength: 16)
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
                .background(alignment: .top) { if showsConfetti { Confetti(size: space.size) } }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("common.home", action: home)
                .buttonStyle(LoomiPrimaryButtonStyle(height: width == .regular ? 92 : 76, font: width == .regular ? .title.bold() : .title2.bold(),
                                                     radius: width == .regular ? LoomiRadius.tile : LoomiRadius.large))
                .accessibilityIdentifier("completion.home")
                .frame(maxWidth: width == .regular ? 420 : .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity)
                .background(LoomiColor.canvas)
        }
        .onAppear { messageIsFocused = true }
    }
}

/// Falls once into place and stays still. Not shown with Calm Mode or Reduce Motion.
private struct Confetti: View {
    let size: CGSize
    @State private var hasLanded = false

    var body: some View {
        let isWide = size.width > 700
        // The design draws the pieces on 1194 × 600 on iPad and on 393 × 480 on iPhone.
        let design = isWide ? CGSize(width: 1194, height: 600) : CGSize(width: 393, height: 480)
        let height = min(design.height, size.height * (isWide ? 0.85 : 0.7))
        ZStack(alignment: .topLeading) {
            ForEach(0..<(isWide ? 46 : 28), id: \.self) { piece in
                let x = (10 + (CGFloat(piece) * 137).truncatingRemainder(dividingBy: design.width - 30)) * size.width / design.width
                let y = (10 + (CGFloat(piece) * 83).truncatingRemainder(dividingBy: design.height - 50)) * height / design.height
                let isRound = piece % 3 == 0
                RoundedRectangle(cornerRadius: isRound ? 6 : 3)
                    .fill(LoomiColor.confetti[piece % LoomiColor.confetti.count])
                    .frame(width: isRound ? 12 : 9, height: isRound ? 12 : 17)
                    .rotationEffect(.degrees(Double(piece * 40) + (hasLanded ? 0 : -180)))
                    .offset(x: x, y: hasLanded ? y : y - size.height)
                    .animation(.easeOut(duration: 1.1).delay(Double(piece % 7) * 0.06), value: hasLanded)
            }
        }
        .frame(width: size.width, height: height, alignment: .topLeading)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onAppear { hasLanded = true }
    }
}
