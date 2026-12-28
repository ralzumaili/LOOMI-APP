import SwiftUI

/// The first launch: welcome (ONB-01), then four pages about LOOMI for the adult who prepares the app. Setup follows.
struct IntroductionView: View {
    @State var model: IntroductionViewModel

    var body: some View {
        Group {
            if let page = model.page, let index = model.index {
                PicturePage(imageAsset: page.imageAsset, title: page.titleKey, text: page.textKey, note: page.noteKey,
                            button: "common.next", buttonID: "introduction.next", action: model.next)
                    .safeAreaInset(edge: .top, spacing: 0) { header(index) }
                    .id(page.id)
            } else {
                PicturePage(imageAsset: "loomi_waving", imageLabel: "a11y.loomi.waving", title: "onboarding.welcome.title",
                            text: "onboarding.welcome.tagline", note: "onboarding.welcome.note",
                            button: "onboarding.welcome.start", buttonID: "introduction.start", action: model.next)
            }
        }
        .loomiCanvas()
        .onChange(of: model.index) { AccessibilityNotification.ScreenChanged().post() }     // VoiceOver begins at the top of the new page
    }

    private func header(_ index: Int) -> some View {
        HStack {
            RoundIconButton(systemImage: "chevron.backward", label: "a11y.back", action: model.back)
                .accessibilityIdentifier("introduction.back")
            Spacer()
            Button("introduction.skip", action: model.skip)
                .font(.headline)
                .foregroundStyle(LoomiColor.accent)
                .buttonStyle(.plain)
                .padding(.horizontal, 12)
                .frame(minHeight: 48)
                .contentShape(.rect)
                .accessibilityIdentifier("introduction.skip")
        }
        .overlay { progress(index) }
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(LoomiColor.canvas)
    }

    /// The page that is open is longer, not only another colour.
    private func progress(_ index: Int) -> some View {
        HStack(spacing: 8) {
            ForEach(model.pages.indices, id: \.self) { place in
                Capsule().fill(place == index ? LoomiColor.accent : LoomiColor.border).frame(width: place == index ? 28 : 10, height: 10)
            }
        }
        .frame(minHeight: 44)
        .contentShape(.accessibility, .rect)        // not only as high as the marks
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.string("introduction.progress", index + 1, model.pages.count))
        .accessibilityIdentifier("introduction.progress")
    }
}
