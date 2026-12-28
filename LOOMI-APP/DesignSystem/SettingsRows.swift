import SwiftUI

/// One page of the caregiver area: a native title and sections below each other.
struct SettingsPage<Content: View>: View {
    let title: String
    var savingFailed = false
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if savingFailed { SavingFailedNote().padding(.horizontal, 16) }
                content
            }
            .frame(maxWidth: 620, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 32)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .loomiCanvas()
        .navigationTitle(L10n.string(title))
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// A header, rows with lines between them, and a note.
struct SettingsSection<Rows: View>: View {
    var header: String?
    var note: String?
    /// Where the line between two rows starts.
    var lineInset: CGFloat = 16
    @ViewBuilder let rows: Rows

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let header {
                Text(L10n.string(header))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(LoomiColor.textSecondary)
                    .padding(.horizontal, 16)
                    .accessibilityAddTraits(.isHeader)
            }
            LazyVStack(spacing: 0) {
                Group(subviews: rows) { all in
                    ForEach(all) { row in
                        row
                        if row.id != all.last?.id { RowLine().padding(.leading, lineInset) }
                    }
                }
            }
            .loomiCard(LoomiColor.surface, radius: LoomiRadius.list, outline: .clear)
            .clipShape(.rect(cornerRadius: LoomiRadius.list, style: .continuous))
            if let note { SectionNote(LocalizedStringKey(note)) }
        }
    }
}

/// Symbol or picture, title, second line, value. With the largest texts the value goes below the title.
struct SettingsRow<Leading: View>: View {
    let title: String
    var subtitle: String?
    var value: String?
    var titleColor: Color = LoomiColor.textPrimary
    var isStrong = false
    var opens = false
    var minHeight: CGFloat = 52
    @ViewBuilder let leading: Leading
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let stack = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        HStack(spacing: 10) {
            leading
            stack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(isStrong ? .body.weight(.semibold) : .body).foregroundStyle(titleColor)
                    if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(LoomiColor.textSecondary) }
                }
                if !textSize.isAccessibilitySize { Spacer(minLength: 0) }
                if let value { Text(value).font(.body).foregroundStyle(LoomiColor.textSecondary).multilineTextAlignment(textSize.isAccessibilitySize ? .leading : .trailing) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if opens {
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(LoomiColor.textSecondary).accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: minHeight, alignment: .leading)
        .contentShape(.rect)
    }
}
extension SettingsRow where Leading == EmptyView {
    init(title: String, subtitle: String? = nil, value: String? = nil, opens: Bool = false, minHeight: CGFloat = 52) {
        self.init(title: title, subtitle: subtitle, value: value, opens: opens, minHeight: minHeight) { EmptyView() }
    }
}

/// The symbol at the start of a row, always in the same width.
struct RowSymbol: View {
    let name: String
    var color: Color = LoomiColor.accent
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 19
    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 28
    var body: some View {
        Image(systemName: name).font(.system(size: size)).foregroundStyle(color).frame(width: width).accessibilityHidden(true)
    }
}

/// A whole row that can be tapped.
struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.background(configuration.isPressed ? LoomiColor.surfaceRaised : .clear)
    }
}

struct SettingsToggle: View {
    let title: LocalizedStringKey
    var symbol: String?
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 10) {
                if let symbol { RowSymbol(name: symbol) }
                Text(title).font(.body).foregroundStyle(LoomiColor.textPrimary)
            }
        }
        .tint(LoomiColor.toggleOn)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(minHeight: 52)
    }
}

/// One choice in a list. The checkmark is on the trailing side.
struct ChoiceRow: View {
    let title: String
    var subtitle: String?
    let isChosen: Bool
    var minHeight: CGFloat = 52
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.string(title)).font(.body).foregroundStyle(LoomiColor.textPrimary)
                    if let subtitle {
                        Text(L10n.string(subtitle)).font(.footnote).foregroundStyle(LoomiColor.textSecondary)
                    }
                }
                Spacer(minLength: 0)
                if isChosen { Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(LoomiColor.accent) }
            }
            .multilineTextAlignment(.leading)
            .padding(.trailing, 16)
            .padding(.vertical, 8)
            .frame(minHeight: minHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier(title)
    }
}

struct RowLine: View {
    var body: some View { LoomiColor.separator.frame(height: 1) }
}

struct SectionNote: View {
    let key: LocalizedStringKey
    init(_ key: LocalizedStringKey) { self.key = key }
    var body: some View {
        Text(key).font(.footnote).foregroundStyle(LoomiColor.textSecondary).padding(.horizontal, 16)
    }
}
