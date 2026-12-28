import SwiftUI

/// One LOOMI voice, in setup and in Profile & Voice. Choosing it plays its sample at once.
/// The round button plays the sample again, or lets someone listen before choosing.
struct VoiceChoiceRow: View {
    let voice: VoiceOption
    let isChosen: Bool
    let choose: () -> Void
    let listen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            RoundIconButton(systemImage: "play.fill", label: "", size: 44, fill: LoomiColor.surfaceRaised, action: listen)
                .environment(\.layoutDirection, .leftToRight)       // a play sign points to the right in every language
                .accessibilityLabel(L10n.string("a11y.voice.preview", L10n.string(voice.nameKey)))
                .accessibilityIdentifier("\(voice.nameKey).listen")
            ChoiceRow(title: voice.nameKey, isChosen: isChosen, minHeight: 64, choose: choose)
        }
        .padding(.leading, 12)
    }
}

extension VoiceOption {
    /// Also the identifier of its row.
    var nameKey: String { self == .voice1 ? "voice.one" : "voice.two" }
}

/// LOOMI speaks Arabic only. In another app language the steps have no voice, and the pages about the voice say so.
struct SpokenLanguageNote: View {
    var body: some View {
        if !L10n.isArabic { SectionNote("voice.arabic_only.note") }
    }
}
