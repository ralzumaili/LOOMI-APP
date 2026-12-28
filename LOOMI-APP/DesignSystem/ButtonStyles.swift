import SwiftUI

/// The one main action on a screen. Setup uses 54 points, Done uses 76, and 104 on iPad.
struct LoomiPrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    var height: CGFloat = 54
    var font: Font = .headline
    var radius: CGFloat = LoomiRadius.button

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(font)
            .multilineTextAlignment(.center)
            .foregroundStyle(isEnabled ? LoomiColor.onAction : LoomiColor.textSecondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: height)
            .background(fill(configuration.isPressed), in: .rect(cornerRadius: radius, style: .continuous))
            .contentShape(.rect(cornerRadius: radius, style: .continuous))
    }
    private func fill(_ isPressed: Bool) -> Color {
        guard isEnabled else { return LoomiColor.surfaceRaised }
        return isPressed ? LoomiColor.actionPressed : LoomiColor.action
    }
}

/// The second action beside a main one, in the caregiver area.
struct LoomiPlainButtonStyle: ButtonStyle {
    @Environment(\.colorSchemeContrast) private var contrast
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: LoomiRadius.button, style: .continuous)
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(LoomiColor.textPrimary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(configuration.isPressed ? LoomiColor.surfacePressed : LoomiColor.surfaceRaised, in: shape)
            .overlay { if contrast == .increased { shape.strokeBorder(LoomiColor.border, lineWidth: 2) } }
            .contentShape(shape)
    }
}

/// A large picture button, such as the Daily Activities card and the LOOMI button.
struct LoomiTileButtonStyle: ButtonStyle {
    let radius: CGFloat
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .loomiCard(configuration.isPressed ? LoomiColor.surfaceRaised : LoomiColor.surface, radius: radius,
                       outline: configuration.isPressed ? LoomiColor.border : LoomiColor.separator)
    }
}

/// Settings, back, close. 44 points for the caregiver, 48 on the person's screens, more on iPad.
struct RoundIconButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    var size: CGFloat = 48
    var fill: Color = LoomiColor.surface
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.4, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(RoundStyle(fill: fill))
        .accessibilityLabel(Text(label))
    }

    private struct RoundStyle: ButtonStyle {
        @Environment(\.colorSchemeContrast) private var contrast
        let fill: Color
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .foregroundStyle(LoomiColor.textPrimary)
                .background(configuration.isPressed ? LoomiColor.surfacePressed : fill, in: .circle)
                .overlay { if contrast == .increased { Circle().strokeBorder(LoomiColor.border, lineWidth: 2) } }
                .contentShape(.circle)
        }
    }
}
