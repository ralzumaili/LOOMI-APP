import SwiftUI

/// HOM-01. The gear stays at the physical top right in both languages.
struct HomeView: View {
    @State var model: HomeViewModel
    /// The caregiver area is open. When it closes, everything is read again.
    let isCovered: Bool
    let open: (BeneficiaryRoute) -> Void
    let openCaregiver: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var width

    var body: some View {
        GeometryReader { space in
            let layout = HomeLayout(size: space.size, isRegular: width == .regular)
            ScrollView {
                VStack(spacing: 0) {
                    if !layout.isWide { gear(layout) }
                    VStack(spacing: 0) {
                        Greeting(name: model.name, layout: layout)
                        card(layout).padding(.top, 16)
                        if model.savingFailed { SavingFailedNote().multilineTextAlignment(.center).padding(.top, 12) }
                    }
                    .frame(maxWidth: layout.cardWidth)
                    Spacer(minLength: 24).frame(maxHeight: layout.gapAboveLoomi)
                    CommunicationButton(size: layout.loomiButton, radius: layout.radius) { leave(to: .homeFeelings) }
                        .accessibilityIdentifier("home.loomi")
                    if !layout.isWide { Spacer(minLength: 0) }
                }
                .padding(.horizontal, 20)
                .padding(.top, layout.isWide ? 14 : 6)
                .padding(.bottom, 12)
                .frame(maxWidth: .infinity, minHeight: space.size.height)
                .overlay(alignment: .top) { if layout.isWide { gear(layout).padding(.top, 6) } }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .loomiCanvas()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear { model.load() }
        .task(id: isCovered) {
            guard !isCovered else { return }
            model.load()
            await model.speak()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.load() }
            if phase == .background { model.leave() }
        }
    }

    /// Home is quiet before the next screen speaks. The screen itself disappears only after the transition.
    private func leave(to route: BeneficiaryRoute) {
        model.leave()
        open(route)
    }

    private func startOrContinue() {
        if let session = model.sessionForCard() { leave(to: .activity(sessionID: session)) }
    }

    private func gear(_ layout: HomeLayout) -> some View {
        HStack {
            Spacer()
            RoundIconButton(systemImage: "gearshape", label: "a11y.settings", size: layout.isRegular ? 56 : 48) {
                model.leave()
                openCaregiver()
            }
                .accessibilityHint(Text("a11y.settings.hint"))
                .accessibilityIdentifier("home.settings")
        }
        .padding(.trailing, layout.isRegular ? 12 : 0)
        .environment(\.layoutDirection, .leftToRight)
    }

    @ViewBuilder private func card(_ layout: HomeLayout) -> some View {
        switch model.card {
        case .empty:
            if model.isLoaded { EmptyActivitiesCard(layout: layout) }
        case .start:
            DailyActivitiesCard(layout: layout, resumeStep: nil, open: startOrContinue)
        case .resume(_, let step):
            DailyActivitiesCard(layout: layout, resumeStep: step, open: startOrContinue)
        }
    }
}

/// Sizes for iPhone, iPad upright and iPad wide.
struct HomeLayout {
    let size: CGSize
    let isRegular: Bool
    var isWide: Bool { isRegular && size.width > size.height }

    /// Card sizes in the design: 353 × 400, 700 × 470 and 674 × 640. A lower screen gets a lower card with the same proportions.
    var cardWidth: CGFloat { isWide ? 700 : isRegular ? 674 : 480 }
    var cardHeight: CGFloat { isWide ? min(470, size.height * 0.61) : isRegular ? min(640, size.height * 0.57) : min(400, size.height * 0.53) }
    var pictureTop: CGFloat { cardHeight * (isWide ? 0.1 : isRegular ? 0.12 : 0.085) }
    var pictureHeight: CGFloat { cardHeight * (isWide ? 0.6 : isRegular ? 0.553 : 0.54) }
    var gapAboveLoomi: CGFloat { isWide ? .infinity : isRegular ? 80 : 64 }
    var radius: CGFloat { isRegular ? LoomiRadius.tilePad : LoomiRadius.tile }
    var loomiButton: CGSize { isRegular ? CGSize(width: 196, height: 128) : CGSize(width: 156, height: 104) }
    var hand: CGFloat { isRegular ? 84 : 58 }
    var labelFont: Font { isRegular ? .largeTitle.bold() : .title.bold() }
}

private struct Greeting: View {
    let name: String
    let layout: HomeLayout
    @ScaledMetric(relativeTo: .largeTitle) private var phoneSize: CGFloat = 38
    @ScaledMetric(relativeTo: .largeTitle) private var padSize: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        // With the largest texts the hand goes below, so that a long name has the full width and is not broken.
        let row = textSize.isAccessibilitySize && !layout.isRegular
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        row {
            Text(L10n.string("home.greeting", L10n.isolated(name)))
                .font(.system(size: layout.isRegular ? padSize : min(phoneSize, 54), weight: .bold))
                .foregroundStyle(LoomiColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("home.greeting")
            Image("loomi_waving_hand").resizable().scaledToFit().frame(height: layout.hand).accessibilityHidden(true)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        .padding(.top, layout.isWide ? 0 : 10)
    }
}

/// One button. It starts the first activity, or continues an open one.
private struct DailyActivitiesCard: View {
    let layout: HomeLayout
    let resumeStep: Int?
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            VStack(spacing: 0) {
                Image("home_daily_activities").resizable().scaledToFit().frame(height: layout.pictureHeight)
                    .padding(.top, layout.pictureTop).accessibilityHidden(true)
                HStack(spacing: 16) {
                    Text("home.daily_activities")
                        .font(layout.labelFont)
                        .foregroundStyle(LoomiColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.forward").font(.title2.weight(.semibold)).foregroundStyle(LoomiColor.textSecondary).accessibilityHidden(true)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, minHeight: layout.cardHeight)
        }
        .buttonStyle(LoomiTileButtonStyle(radius: layout.radius))
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(resumeStep.map { L10n.string("a11y.activities.continue", $0) } ?? "")
        .accessibilityIdentifier("home.activities")
    }
}

/// Shown when no activity is available. It is not a button.
private struct EmptyActivitiesCard: View {
    let layout: HomeLayout
    var body: some View {
        VStack(spacing: 0) {
            Image("home_daily_activities").resizable().scaledToFit().frame(height: layout.pictureHeight).opacity(0.4)
                .padding(.top, layout.pictureTop).accessibilityHidden(true)
            VStack(spacing: 14) {
                Text("home.empty.title").font(.title2.bold()).foregroundStyle(LoomiColor.textPrimary)
                Text("home.empty.message").font(.body).foregroundStyle(LoomiColor.textSecondary)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
            .frame(maxHeight: .infinity)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: layout.cardHeight)
        .loomiCard(LoomiColor.surface, radius: layout.radius)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("home.empty")
    }
}
