import SwiftUI

/// A picture with a word. The marked one has a border, a checkmark, a raised fill and heavier text, so colour is never the only sign.
struct PictureTile: View {
    let image: String
    let title: String
    var isMarked = false
    var pictureHeight: CGFloat = 98
    var smallestPicture: CGFloat = 60
    var inset = EdgeInsets(top: 11, leading: 8, bottom: 8, trailing: 8)
    var spacing: CGFloat = 6
    var radius: CGFloat = LoomiRadius.large
    var font: Font = .title3
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: spacing) {
                Image(image).resizable().scaledToFit()
                    .frame(minHeight: smallestPicture, idealHeight: smallestPicture, maxHeight: pictureHeight)
                    .accessibilityHidden(true)
                Text(title)
                    .font(font.weight(isMarked ? .heavy : .semibold))
                    .foregroundStyle(LoomiColor.textPrimary)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.8)
                    .layoutPriority(1)
            }
            .padding(inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(TileStyle(isMarked: isMarked, radius: radius, badge: pictureHeight > 100 ? 44 : 30))
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isMarked ? .isSelected : [])
    }

    private struct TileStyle: ButtonStyle {
        @Environment(\.colorSchemeContrast) private var contrast
        let isMarked: Bool
        let radius: CGFloat
        let badge: CGFloat
        @Environment(\.layoutDirection) private var direction
        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .background(configuration.isPressed ? LoomiColor.surfacePressed : isMarked ? LoomiColor.surfaceRaised : LoomiColor.surface, in: shape)
                .overlay {
                    if isMarked {
                        shape.strokeBorder(LoomiColor.brandLime, lineWidth: 5.5)
                        shape.strokeBorder(LoomiColor.action, lineWidth: 1.5)
                    } else if contrast == .increased {
                        shape.strokeBorder(LoomiColor.border, lineWidth: 2)
                    }
                }
                .overlay(alignment: direction == .rightToLeft ? .topLeading : .topTrailing) {      // top right in both languages
                    if isMarked {
                        Image(systemName: "checkmark").font(.system(size: badge * 0.47, weight: .bold)).foregroundStyle(LoomiColor.onAction)
                            .frame(width: badge, height: badge).background(LoomiColor.action, in: .circle).padding(10)
                    }
                }
                .contentShape(shape)
        }
    }
}

/// The two actions under a large picture. The symbol leads, the words are in the middle.
struct LoomiSecondaryButton: View {
    let title: LocalizedStringKey
    let systemImage: String
    var height: CGFloat = 76
    var font: Font = .title3
    var radius: CGFloat = LoomiRadius.large
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage).accessibilityHidden(true)
                Text(title).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity)
            }
            .font(font.weight(.semibold))
            .foregroundStyle(LoomiColor.textPrimary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: height)
        }
        .buttonStyle(Style(radius: radius))
    }

    private struct Style: ButtonStyle {
        @Environment(\.colorSchemeContrast) private var contrast
        let radius: CGFloat
        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            configuration.label
                .background(configuration.isPressed ? LoomiColor.surfacePressed : LoomiColor.surfaceRaised, in: shape)
                .overlay { if contrast == .increased { shape.strokeBorder(LoomiColor.border, lineWidth: 2) } }
                .contentShape(shape)
        }
    }
}
