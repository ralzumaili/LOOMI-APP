import SwiftUI

/// A calm page with one picture, one title, one text and one button: welcome, introduction and the start of setup.
/// On a wide iPad the words are on the leading side and the picture on the other.
struct PicturePage: View {
    let imageAsset: String
    /// Without a label the picture is decoration, and VoiceOver goes to the words.
    var imageLabel: LocalizedStringKey?
    let title: String
    let text: String
    var note: String?
    let button: LocalizedStringKey
    let buttonID: String
    let action: () -> Void
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        GeometryReader { space in
            if width == .regular && space.size.width > space.size.height {
                HStack(spacing: 70) {
                    VStack(alignment: .leading, spacing: 24) {
                        words(.leading)
                        mainButton.frame(maxWidth: 361)
                        noteText
                    }
                    .frame(maxWidth: 500, alignment: .leading)
                    picture.frame(maxHeight: 572)
                }
                .padding(.horizontal, 48)
                .frame(width: space.size.width, height: space.size.height)
            } else {
                ScrollView {
                    VStack(spacing: textSize.isAccessibilitySize ? 24 : 40) {
                        picture.frame(height: pictureHeight(in: space.size))
                        words(.center)
                        if textSize.isAccessibilitySize { noteText }        // it would cover the text above the button
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    VStack(spacing: 24) { if !textSize.isAccessibilitySize { noteText }; mainButton }
                        .frame(maxWidth: 560)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(LoomiColor.canvas)
                }
            }
        }
    }

    /// Large texts need the room more than the picture.
    private func pictureHeight(in size: CGSize) -> CGFloat {
        if textSize.isAccessibilitySize { return max(140, size.height * 0.24) }
        return max(200, min(size.height * (width == .regular ? 0.5 : 0.47), 560))
    }
    private var picture: some View {
        Image(imageAsset).resizable().scaledToFit()
            .accessibilityLabel(Text(imageLabel ?? ""))
            .accessibilityHidden(imageLabel == nil)
    }
    private func words(_ side: HorizontalAlignment) -> some View {
        VStack(alignment: side, spacing: 10) {
            Text(L10n.string(title)).font(.largeTitle.bold()).foregroundStyle(LoomiColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("page.title")
            Text(L10n.string(text)).font(.title3).foregroundStyle(LoomiColor.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .multilineTextAlignment(side == .center ? .center : .leading)
        .frame(maxWidth: 560, alignment: side == .center ? .center : .leading)
    }
    @ViewBuilder private var noteText: some View {
        if let note {
            Text(L10n.string(note)).font(.subheadline).foregroundStyle(LoomiColor.textSecondary).multilineTextAlignment(.center)
        }
    }
    private var mainButton: some View {
        Button(button, action: action).buttonStyle(LoomiPrimaryButtonStyle()).accessibilityIdentifier(buttonID)
    }
}
