import SwiftUI

/// The entry of the caregiver PIN: symbol, title, message, four dots and a keypad. The same view creates, repeats and checks a PIN.
/// It never opens the system keyboard, so it works the same on every device and with every keyboard language.
/// The digits are never shown or spoken. The view only shows how many there are and passes on every key. The view model does the rest.
struct PINEntryView: View {
    /// A key from the String Catalog.
    let title: String
    /// The finished text, because it can have a number in it.
    let message: String?
    /// A key from the String Catalog. Explains what the PIN is for, below the keypad. Only the first screen of a new PIN in setup has it.
    var helper: String?
    var isError = false
    var isBusy = false
    /// How many digits are entered.
    let count: Int
    let press: (PINKey) -> Void

    @FocusState private var isFocused: Bool
    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = 36
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "lock.fill")
                .font(.system(size: symbolSize))
                .foregroundStyle(isError ? LoomiColor.attention : LoomiColor.accent)
                .frame(minHeight: 44)
                .accessibilityHidden(true)
            Text(L10n.string(title))
                .font(.title2.bold())
                .foregroundStyle(LoomiColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, width == .regular ? 20 : 12)
            if let message {
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(isError ? LoomiColor.attention : LoomiColor.textSecondary)
                    .padding(.top, 6)
                    .accessibilityIdentifier("pin.message")
            }
            dots.padding(.top, width == .regular ? 40 : 20)
            PINPad(press: press, keySize: width == .regular ? 80 : 72).padding(.top, width == .regular ? 32 : 16).disabled(isBusy)
            if let helper {
                // Room above the text: less on the smallest iPhone, so that the whole text is seen without scrolling.
                Color.clear
                    .containerRelativeFrame(.vertical) { height, _ in width == .regular ? 32 : height < 640 ? 8 : 24 }
                    .accessibilityHidden(true)
                Text(L10n.string(helper))
                    .font(.footnote)
                    .foregroundStyle(LoomiColor.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)       // never cut off, the page scrolls instead
                    .padding(.horizontal, 16)
                    .accessibilityIdentifier("pin.helper")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        // A hardware keyboard may be used, but nobody needs one.
        .focusable()
        .focusEffectDisabled()
        .focused($isFocused)
        .onKeyPress(phases: .down, action: hardwareKey)
        .onAppear { isFocused = true }
        .onChange(of: isError) { if isError, let message { AccessibilityNotification.Announcement(message).post() } }
    }

    private var dots: some View {
        HStack(spacing: 16) {
            ForEach(0..<PINInput.length, id: \.self) { place in
                let showsError = isError && count == 0
                Circle()
                    .strokeBorder(showsError ? LoomiColor.attention : place < count ? LoomiColor.textPrimary : LoomiColor.border, lineWidth: 1.5)
                    .background(Circle().fill(showsError ? LoomiColor.attention : place < count ? LoomiColor.textPrimary : .clear))
                    .frame(width: 20, height: 20)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .frame(minWidth: 180, minHeight: 44)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(L10n.string(title)))
        .accessibilityValue(L10n.string("a11y.pin.entered", count, PINInput.length))
        .accessibilityIdentifier("pin.dots")
    }

    private func hardwareKey(_ pressed: KeyPress) -> KeyPress.Result {
        guard !isBusy else { return .ignored }
        if pressed.key == .delete { press(.delete); return .handled }
        guard let digit = Int(PINInput.digits(in: pressed.characters)) else { return .ignored }
        press(.digit(digit))
        return .handled
    }
}

/// 1 2 3 from left to right in both languages, delete at the bottom right.
private struct PINPad: View {
    let press: (PINKey) -> Void
    let keySize: CGFloat

    var body: some View {
        Grid(horizontalSpacing: 24, verticalSpacing: keySize < 80 ? 10 : 12) {
            ForEach([[1, 2, 3], [4, 5, 6], [7, 8, 9]], id: \.self) { row in
                GridRow { ForEach(row, id: \.self) { key($0) } }
            }
            GridRow {
                Color.clear.frame(width: keySize, height: keySize).accessibilityHidden(true)
                key(0)
                Button { press(.delete) } label: {
                    Image(systemName: "delete.backward").font(.title2).frame(width: keySize, height: keySize)
                }
                .buttonStyle(KeyStyle(fill: LoomiColor.surface))
                .accessibilityLabel(Text("a11y.pin.delete"))
                .accessibilityIdentifier("pin.delete")
                .accessibilitySortPriority(0)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)     // a larger digit would not fit into its key
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .contain)
    }
    private func key(_ digit: Int) -> some View {
        Button { press(.digit(digit)) } label: {
            Text(digit, format: .number).font(.title.weight(.medium)).frame(width: keySize, height: keySize)
        }
        .buttonStyle(KeyStyle(fill: LoomiColor.surfaceRaised))
        .accessibilityIdentifier("pin.key.\(digit)")
        .accessibilitySortPriority(Double(digit == 0 ? 1 : 11 - digit))      // read 1 to 9, 0, delete in both languages
    }
    private struct KeyStyle: ButtonStyle {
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
