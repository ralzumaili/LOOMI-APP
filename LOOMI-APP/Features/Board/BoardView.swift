import SwiftUI
import Combine

/// AAC-01 and AAC-02. Talk to LOOMI is shown in its place, locked, see FeatureAvailability.
struct BoardView: View {
    @State var model: BoardViewModel
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        GeometryReader { space in
            let layout = BoardLayout(size: space.size, isRegular: width == .regular)
            VStack(spacing: 0) {
                BoardHeader(waitingStep: model.waitingStep, showsHome: !model.isHome, layout: layout, back: model.back, home: model.home)
                if model.isHome { HomeFeelings(model: model, layout: layout) } else { ActivityBoard(model: model, layout: layout) }
            }
            .accessibilityElement(children: .contain)
        }
        .loomiCanvas()
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear { model.appear() }
        .task { await model.prepareSpeech() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }
            if phase == .background { model.quiet() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in model.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSSystemTimeZoneDidChange).receive(on: RunLoop.main)) { _ in model.refresh() }
    }
}

/// Sizes for iPhone, iPad upright and iPad wide, from the V4.2 frames.
struct BoardLayout {
    let size: CGSize
    let isRegular: Bool
    var isWide: Bool { isRegular && size.width > size.height }

    var margin: CGFloat { isWide ? 40 : isRegular ? 48 : 20 }
    var headerMargin: CGFloat { isRegular ? 32 : 20 }
    var headerButton: CGFloat { isRegular ? 56 : 48 }
    var columns: Int { isWide ? 3 : 2 }
    var gap: CGFloat { isRegular ? 16 : 12 }
    var tileRadius: CGFloat { isRegular ? LoomiRadius.tile : LoomiRadius.large }
    var bottom: CGFloat { isRegular ? 28 : 12 }
}

/// Back and Home, and which step waits.
struct BoardHeader: View {
    var waitingStep: Int?
    var showsHome = true
    let layout: BoardLayout
    let back: () -> Void, home: () -> Void
    var body: some View {
        HStack {
            RoundIconButton(systemImage: "chevron.backward", label: "a11y.back", size: layout.headerButton, action: back)
                .accessibilitySortPriority(waitingStep == nil ? 20 : 2)
                .accessibilityIdentifier("board.back")
            Spacer()
            if let waitingStep {
                Text(L10n.string("aac.waiting", waitingStep))
                    .font(layout.isRegular ? .title3 : .callout)
                    .foregroundStyle(LoomiColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .accessibilitySortPriority(20)
                    .accessibilityIdentifier("board.waiting")
                Spacer()
            }
            if showsHome {
                RoundIconButton(systemImage: "house.fill", label: "common.home", size: layout.headerButton, action: home)
                    .accessibilitySortPriority(1)
                    .accessibilityIdentifier("board.home")
            }
        }
        .padding(.horizontal, layout.headerMargin)
        .padding(.top, layout.isRegular ? 10 : 6)
    }
}

/// Six pictures. Lower screens get lower tiles. If the text is too large for that, the pictures scroll.
/// At accessibility sizes there is one column.
private struct PictureGrid: View {
    let model: BoardViewModel
    let layout: BoardLayout
    let maxTile: CGFloat
    let maxPicture: CGFloat
    @Environment(\.dynamicTypeSize) private var textSize

    private var columns: Int { textSize.isAccessibilitySize ? (layout.isRegular ? 2 : 1) : layout.columns }
    private var rows: [[AACItem]] {
        let all = model.pictures
        return stride(from: 0, to: all.count, by: columns).map { Array(all[$0..<min($0 + columns, all.count)]) }
    }

    var body: some View {
        if textSize.isAccessibilitySize {
            grid(scrolls: true)
        } else {
            ViewThatFits(in: .vertical) {
                grid(scrolls: false)
                ScrollView { grid(scrolls: true) }.scrollIndicatorsFlash(onAppear: true).scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func grid(scrolls: Bool) -> some View {
        VStack(spacing: layout.gap) {
            ForEach(rows, id: \.first?.id) { row in
                HStack(spacing: layout.gap + 1) {
                    ForEach(row) { item in
                        PictureTile(image: item.imageAsset, title: item.tile(model.form), isMarked: model.markedID == item.id,
                                    pictureHeight: maxPicture, smallestPicture: scrolls ? maxPicture : maxPicture * 0.6,
                                    inset: layout.isRegular ? EdgeInsets(top: 20, leading: 12, bottom: 12, trailing: 12) : EdgeInsets(top: 11, leading: 8, bottom: 8, trailing: 8),
                                    spacing: layout.isRegular ? 10 : 6, radius: layout.tileRadius,
                                    font: layout.isRegular ? .title2 : .title3) { model.choose(item) }
                            .accessibilityIdentifier("board." + item.id)
                    }
                }
                .frame(maxHeight: scrolls ? nil : maxTile)
            }
        }
        .fixedSize(horizontal: false, vertical: scrolls)
    }
}

// MARK: From Home

/// "How do you feel today?" No needs, no Stop, no tabs. "I feel" is a heading.
private struct HomeFeelings: View {
    let model: BoardViewModel
    let layout: BoardLayout
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Group {
            if textSize.isAccessibilitySize {
                VStack(spacing: 12) {
                    ScrollView { VStack(spacing: 0) { content } }.scrollIndicatorsFlash(onAppear: true)
                    bottomButtons
                }
                .padding(.bottom, layout.bottom)
            } else {
                VStack(spacing: 0) { content; Spacer(minLength: 12).frame(maxHeight: 24); bottomButtons; Spacer(minLength: 0) }.padding(.bottom, layout.bottom)
            
            }
        }
        .padding(.horizontal, layout.margin)
    }
    private var bottomButtons: some View {
        let height: CGFloat = layout.isWide ? 100 : layout.isRegular ? 110 : 84
        return VStack(spacing: 10) {
            Button(action: model.home) {
                HStack(spacing: 14) {
                    Image(systemName: "house.fill")
                    Text("common.home")
                }
            }
            .buttonStyle(LoomiPrimaryButtonStyle(height: height,
                                                 font: (layout.isRegular ? Font.largeTitle : .title).bold(),
                                                 radius: LoomiRadius.tile))
            .accessibilityIdentifier("board.home")

            talk
        }
    }
    @ViewBuilder private var content: some View {
        if layout.isWide {
            ZStack {
                HStack { heading; Spacer(); getSomeone }
                question
            }
            .padding(.top, 16)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { heading; Spacer(minLength: 0); getSomeone }
                VStack(alignment: .leading, spacing: 12) { heading; getSomeone }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, layout.isRegular ? 28 : 8)
            question.frame(maxWidth: .infinity, alignment: .leading).padding(.top, layout.isRegular ? 20 : 12)
        }
        if model.savingFailed { SavingFailedNote().frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8).accessibilitySortPriority(6) }
        PictureGrid(model: model, layout: layout, maxTile: layout.isRegular ? 236 : 150, maxPicture: layout.isRegular ? 160 : 98)
            .padding(.top, layout.isRegular ? 16 : 10)
            .layoutPriority(1)
            .accessibilitySortPriority(7)
    }

    private var heading: some View {
        HStack(spacing: 10) {
            Image("loomi_face_happy").resizable().scaledToFit().frame(width: layout.isRegular ? 92 : 72).accessibilityHidden(true)
            Text("aac.group.feel").font(layout.isRegular ? .largeTitle.bold() : .title.bold()).foregroundStyle(LoomiColor.textPrimary)
                .fixedSize()
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("board.heading")
        }
        .accessibilitySortPriority(9)
    }

    private var question: some View {
        Text(LocalizedStringKey("aac.home.question." + model.form.rawValue))
            .font(layout.isRegular ? .title.bold() : .title3.weight(.semibold))
            .foregroundStyle(LoomiColor.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilitySortPriority(8)
            .accessibilityIdentifier("board.question")
    }

    private var talk: some View {
        TalkButton(shape: .wide(height: layout.isWide ? 100 : layout.isRegular ? 110 : 84), radius: LoomiRadius.tile, isRegular: layout.isRegular, isAvailable: model.canTalk, open: model.talk)
            .accessibilitySortPriority(4)
    }

    private var getSomeone: some View {
        Button(action: model.getSomeone) {
            HStack(spacing: 10) {
                Image(systemName: "person.fill").imageScale(.large).accessibilityHidden(true)
                Text("aac.help.tile").multilineTextAlignment(.leading)
            }
            .font(layout.isRegular ? .title3.weight(.semibold) : .headline)
        }
        .buttonStyle(GetSomeoneStyle(isRegular: layout.isRegular))
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .accessibilitySortPriority(5)
        .accessibilityIdentifier("board.get_someone")
    }

    /// Never lime, so it cannot be mistaken for Talk.
    private struct GetSomeoneStyle: ButtonStyle {
        @Environment(\.colorScheme) private var scheme
        let isRegular: Bool
        func makeBody(configuration: Configuration) -> some View {
            let shape = RoundedRectangle(cornerRadius: isRegular ? 24 : 18, style: .continuous)
            configuration.label
                .foregroundStyle(LoomiColor.brandWhite)
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .frame(minWidth: isRegular ? 224 : 142, minHeight: isRegular ? 72 : 56)
                .background(scheme == .dark ? LoomiColor.surfacePressed : LoomiColor.brandCharcoal, in: shape)
                .overlay { if scheme == .dark { shape.strokeBorder(LoomiColor.border, lineWidth: 1.5) } }
                .opacity(configuration.isPressed ? 0.75 : 1)
                .contentShape(shape)
        }
    }
}

// MARK: From a step

/// Needs first, feelings one tap away. Get someone and Stop are always in view.
private struct ActivityBoard: View {
    let model: BoardViewModel
    let layout: BoardLayout
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        if layout.isWide {
            HStack(alignment: .top, spacing: 16) {
                VStack(spacing: 14) {
                    ForEach(fixedItems) { fixed($0, height: 208, picture: 140).frame(maxHeight: 208) }
                    talk(height: 208).frame(maxHeight: 208)
                }
                .frame(width: 248)
                VStack(spacing: 20) {
                    groups
                    pictures(maxTile: 280, maxPicture: 180)
                    Spacer(minLength: 0)
                }
            }
            .padding(.horizontal, layout.margin)
            .padding(.top, 28)
            .padding(.bottom, layout.bottom)
        } else {
            VStack(spacing: 0) {
                groups.padding(.top, layout.isRegular ? 28 : 14)
                pictures(maxTile: layout.isRegular ? 236 : 150, maxPicture: layout.isRegular ? 160 : 98)
                    .padding(.top, layout.isRegular ? 20 : 14)
                    .layoutPriority(1)
                Spacer(minLength: 12).frame(maxHeight: textSize.isAccessibilitySize ? 12 : layout.isRegular ? 32 : 30)
                fixedRow
                Spacer(minLength: 0)
            }
            .padding(.horizontal, layout.margin)
            .padding(.bottom, layout.bottom)
        }
    }

    private var groups: some View { GroupSwitch(chosen: model.group, layout: layout, choose: model.show).accessibilitySortPriority(9) }

    @ViewBuilder private func pictures(maxTile: CGFloat, maxPicture: CGFloat) -> some View {
        let grid = PictureGrid(model: model, layout: layout, maxTile: maxTile, maxPicture: maxPicture).accessibilitySortPriority(8)
        if textSize.isAccessibilitySize {
            ScrollView { grid }.scrollIndicatorsFlash(onAppear: true).id(model.group)
        } else {
            grid
        }
    }

    private var fixedItems: [AACItem] { [model.getSomeoneItem, model.stopItem].compactMap { $0 } }

    private var fixedRow: some View {
        HStack(spacing: layout.isRegular ? 16 : 10) {
            ForEach(fixedItems) { fixed($0, height: layout.isRegular ? 150 : 104, picture: layout.isRegular ? 92 : 61) }
            talk(height: layout.isRegular ? 150 : 104)
        }
        .frame(height: textSize.isAccessibilitySize ? nil : layout.isRegular ? 150 : 104)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func talk(height: CGFloat) -> some View {
        TalkButton(shape: .tile(height: height), radius: layout.tileRadius, isRegular: layout.isRegular, isAvailable: model.canTalk, open: model.talk)
            .accessibilitySortPriority(4)
    }

    private func fixed(_ item: AACItem, height: CGFloat, picture: CGFloat) -> some View {
        PictureTile(image: item.imageAsset, title: item.tile(model.form), pictureHeight: picture, smallestPicture: picture * 0.8,
                    inset: EdgeInsets(top: layout.isRegular ? 14 : 8, leading: 4, bottom: layout.isRegular ? 12 : 8, trailing: 4),
                    spacing: 4, radius: layout.tileRadius, font: layout.isRegular ? .title3 : .callout,
                    action: item.id == AACItem.stop ? model.stopActivity : model.getSomeone)
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .frame(minHeight: height)
            .accessibilitySortPriority(item.id == AACItem.stop ? 5 : 6)
            .accessibilityIdentifier("board." + item.id)
    }
}

/// Two buttons, one of them chosen. The pictures help people who do not read.
private struct GroupSwitch: View {
    let chosen: AACGroup
    let layout: BoardLayout
    let choose: (AACGroup) -> Void

    var body: some View {
        HStack(spacing: 0) {
            half(.needs, "aac.group.need", "adl01_03_apply_toothpaste")
            half(.feelings, "aac.group.feel", "loomi_face_happy")
        }
        .padding(4)
        .frame(minHeight: 68)
        .fixedSize(horizontal: false, vertical: true)
        .background(LoomiColor.surface, in: .rect(cornerRadius: LoomiRadius.large, style: .continuous))
    }

    private func half(_ group: AACGroup, _ title: LocalizedStringKey, _ image: String) -> some View {
        let shape = RoundedRectangle(cornerRadius: LoomiRadius.list, style: .continuous)
        return Button { choose(group) } label: {
            HStack(spacing: 10) {
                Image(image).resizable().scaledToFit().frame(maxWidth: 66, maxHeight: 44).accessibilityHidden(true)
                Text(title).font(layout.isRegular ? .title3.weight(.semibold) : .headline).foregroundStyle(LoomiColor.textPrimary)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 60)
            .background(chosen == group ? LoomiColor.surfacePressed : .clear, in: shape)
            .overlay { if chosen == group { shape.strokeBorder(LoomiColor.action, lineWidth: 2.5) } }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen == group ? .isSelected : [])
        .accessibilityIdentifier("board.group." + group.rawValue)
    }
}
