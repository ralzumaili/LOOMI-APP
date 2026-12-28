import SwiftUI

/// AAC-03 and AAC-04. One large picture and the person's words, to hear again or to show to someone.
struct ResponseView: View {
    @State var model: ResponseViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width
    @ScaledMetric(relativeTo: .largeTitle) private var padPhrase: CGFloat = 46

    var body: some View {
        GeometryReader { space in
            let layout = BoardLayout(size: space.size, isRegular: width == .regular)
            VStack(spacing: 0) {
                BoardHeader(layout: layout, back: model.back, home: model.home)
                if let item = model.item {
                    if layout.isWide { wide(item, layout) } else { upright(item, layout) }
                }
            }
            .accessibilityElement(children: .contain)
        }
        .loomiCanvas()
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear { model.appear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.checkSession() }
            if phase == .background { model.quiet() }
        }
    }

    /// The picture gets smaller first. Then the card scrolls. The buttons stay in view.
    private func upright(_ item: AACItem, _ layout: BoardLayout) -> some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                card(item, layout, smallest: layout.isRegular ? 240 : 130).frame(maxHeight: layout.isRegular ? 700 : 470)
                ScrollView { card(item, layout, smallest: layout.isRegular ? 240 : 150) }.scrollIndicatorsFlash(onAppear: true)
            }
            .layoutPriority(1)
            Spacer(minLength: 14).frame(maxHeight: layout.isRegular ? 44 : 34)
            buttons(layout).fixedSize(horizontal: false, vertical: true).layoutPriority(2)      // first, so they are always whole
            Spacer(minLength: 0)
        }
        .padding(.horizontal, layout.margin)
        .padding(.top, layout.isRegular ? 30 : 16)
        .padding(.bottom, layout.bottom)
    }

    /// The buttons lead: right in Arabic, left in English.
    private func wide(_ item: AACItem, _ layout: BoardLayout) -> some View {
        HStack(spacing: 40) {
            buttons(layout).frame(width: min(434, layout.size.width * 0.37))
            card(item, layout, smallest: 200).frame(maxHeight: 660)
        }
        .frame(maxHeight: .infinity)
        .padding(.horizontal, layout.margin)
        .padding(.top, 20)
        .padding(.bottom, layout.bottom)
    }

    private func card(_ item: AACItem, _ layout: BoardLayout, smallest: CGFloat) -> some View {
        VStack(spacing: 0) {
            Spacer(minLength: 12)
            Image(item.imageAsset).resizable().scaledToFit()
                .frame(minHeight: smallest, idealHeight: smallest, maxHeight: layout.isRegular ? 360 : 214)
                .layoutPriority(1)
                .accessibilityHidden(true)
            Text(item.phrase(model.form))
                .font(layout.isRegular ? .system(size: padPhrase, weight: .bold) : .largeTitle.bold())
                .foregroundStyle(LoomiColor.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, layout.isRegular ? 34 : 36)
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(10)
                .accessibilityIdentifier("response.phrase")
            RoundIconButton(systemImage: "speaker.wave.2.fill", label: "a11y.speak_again", size: layout.isRegular ? 84 : 72,
                            fill: LoomiColor.surfaceRaised, action: model.sayAgain)
                .environment(\.layoutDirection, .leftToRight)      // a speaker is never mirrored
                .padding(.top, layout.isRegular ? 37 : 36)
                .accessibilitySortPriority(9)
                .accessibilityIdentifier("response.again")
            if model.savingFailed { SavingFailedNote().multilineTextAlignment(.center).padding(.top, 12).accessibilitySortPriority(8) }
            Spacer(minLength: 16)
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity)
        .background(LoomiColor.surface, in: .rect(cornerRadius: layout.isRegular ? LoomiRadius.tilePad : LoomiRadius.tile, style: .continuous))
    }

    private func buttons(_ layout: BoardLayout) -> some View {
        let height: CGFloat = layout.isRegular ? 100 : 76, font: Font = layout.isRegular ? .title2 : .title3
        let radius = layout.isRegular ? LoomiRadius.tile : LoomiRadius.large
        return VStack(spacing: layout.isRegular ? 20 : 14) {
            if !model.isGetSomeone {
                LoomiSecondaryButton(title: "aac.help.phrase", systemImage: "person.2.fill", height: height, font: font, radius: radius, action: model.getSomeone)
                    .accessibilitySortPriority(7)
                    .accessibilityIdentifier("response.get_someone")
            }
            if model.isHome {
                LoomiSecondaryButton(title: "common.home", systemImage: "house.fill", height: height, font: font, radius: radius, action: model.home)
                    .accessibilitySortPriority(6)
                    .accessibilityIdentifier("response.home")
            } else {
                LoomiSecondaryButton(title: "aac.continue", systemImage: "play.fill", height: height, font: font, radius: radius, action: model.continueActivity)
                    .accessibilitySortPriority(6)
                    .accessibilityIdentifier("response.continue")
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
