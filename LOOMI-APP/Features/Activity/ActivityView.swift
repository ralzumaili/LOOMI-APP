import SwiftUI

/// ACT-01 to ACT-11. One screen that changes its step. There is no system back gesture, only the Back button.
struct ActivityView: View {
    @State var model: ActivityViewModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.clear        // there from the start, so that onAppear runs before the first step is loaded
            if model.isCompleted, let completion = model.content?.completion {
                CompletionView(content: completion, showsConfetti: model.showsConfetti, savingFailed: model.savingFailed, home: model.home)
                    .transition(.opacity)
            } else if model.step != nil {
                StepView(model: model)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.25), value: model.isCompleted)
        .loomiCanvas()
        .navigationBarBackButtonHidden()
        .toolbarVisibility(.hidden, for: .navigationBar)
        .onAppear { model.appear() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { model.interrupt() }
            if phase == .active { model.comeBack() }
        }
        .task(id: model.isCounting) {
            // The screen stays on while the person brushes and does not touch it.
            UIApplication.shared.isIdleTimerDisabled = model.isCounting
            while model.isCounting, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                model.tick()
            }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }
}

/// Sizes for iPhone, iPad upright and iPad wide, from the V4.2 frames.
struct StepLayout {
    let size: CGSize
    let isRegular: Bool
    var isWide: Bool { isRegular && size.width > size.height }

    var margin: CGFloat { isWide ? 40 : isRegular ? 48 : 20 }
    var headerMargin: CGFloat { isRegular ? 32 : 20 }
    var headerButton: CGFloat { isRegular ? 56 : 48 }
    var pictureHeight: CGFloat { isRegular ? 720 : 432 }        // the most, when it is not wide
    var pictureRadius: CGFloat { isRegular ? LoomiRadius.tilePad : LoomiRadius.tile }
    var pictureInset: CGFloat { isRegular ? 23 : 16 }
    var control: CGFloat { isRegular ? 84 : 60 }
    var doneHeight: CGFloat { isRegular ? 104 : 76 }
    var doneFont: Font { isRegular ? .title.bold() : .title2.bold() }
    var loomiButton: CGSize { isRegular ? CGSize(width: 156, height: 104) : CGSize(width: 92, height: 72) }
    var buttonRadius: CGFloat { isRegular ? LoomiRadius.tile : LoomiRadius.large }
    var controlsWidth: CGFloat { min(448, size.width * 0.38) }
}

private struct StepView: View {
    let model: ActivityViewModel
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var textSize
    @ScaledMetric(relativeTo: .largeTitle) private var padSentence: CGFloat = 40
    @AccessibilityFocusState private var sentenceIsFocused: Bool

    var body: some View {
        GeometryReader { space in
            let layout = StepLayout(size: space.size, isRegular: width == .regular)
            VStack(spacing: 0) {
                header(layout)
                if layout.isWide { wide(layout) } else { upright(layout) }
            }
            .accessibilityElement(children: .contain)      // one group, so that the reading order below counts for the whole screen
        }
        .onChange(of: model.index) { sentenceIsFocused = true }
    }

    // MARK: Layouts

    /// If the sentence is long or the text is large, the picture gets smaller first. Then the middle scrolls. Done stays in view.
    private func upright(_ layout: StepLayout) -> some View {
        VStack(spacing: 0) {
            ViewThatFits(in: .vertical) {
                VStack(spacing: 0) {
                    progress.padding(.top, layout.isRegular ? 20 : 14)
                    picture(layout).frame(idealHeight: layout.isRegular ? 420 : 220, maxHeight: layout.pictureHeight)
                        .padding(.top, layout.isRegular ? 24 : 16)
                        .layoutPriority(1)      // the sentence takes what it needs, the picture the rest
                    sentence(layout).padding(.vertical, 16).frame(maxHeight: .infinity)
                }
                ScrollView {
                    VStack(spacing: 0) {
                        progress.padding(.top, 14)
                        picture(layout).frame(height: layout.isRegular ? 420 : 220).padding(.top, 16)
                        sentence(layout).padding(.vertical, 16)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicatorsFlash(onAppear: true)      // a sign that the sentence goes on below
                .id(model.index)
            }
            .frame(maxHeight: .infinity)
            buttons(layout).padding(.bottom, layout.isRegular ? 32 : 16).padding(.top, 4)
        }
        .padding(.horizontal, layout.margin)
    }

    /// The sentence and the buttons lead: right in Arabic, left in English.
    private func wide(_ layout: StepLayout) -> some View {
        HStack(spacing: 46) {
            VStack(spacing: 0) {
                progress.padding(.top, 24)
                ViewThatFits(in: .vertical) {
                    sentence(layout)
                    ScrollView { sentence(layout) }
                }
                .frame(maxHeight: .infinity).padding(.vertical, 12)
                buttons(layout)
            }
            .frame(width: layout.controlsWidth)
            picture(layout)
        }
        .padding(.horizontal, layout.margin)
        .padding(.top, 30)
        .padding(.bottom, 28)
    }

    // MARK: Parts

    private func header(_ layout: StepLayout) -> some View {
        HStack {
            RoundIconButton(systemImage: "chevron.backward", label: "a11y.back", size: layout.headerButton, action: model.back)
                .accessibilitySortPriority(2)
                .accessibilityIdentifier("step.back")
            Spacer()
            Text(L10n.string("step.progress", model.index + 1, model.steps.count))
                .font(layout.isRegular ? .title3.weight(.semibold) : .headline)
                .foregroundStyle(LoomiColor.textPrimary)
                .dynamicTypeSize(...DynamicTypeSize.accessibility2)      // with the largest texts, the sentence needs the room
                .accessibilityLabel(Text(L10n.string("a11y.step.progress", model.index + 1, model.steps.count)))
                .accessibilityAddTraits(.isHeader)
                .accessibilitySortPriority(10)
                .accessibilityIdentifier("step.count")
            Spacer()
            RoundIconButton(systemImage: "house.fill", label: "common.home", size: layout.headerButton, action: model.home)
                .accessibilitySortPriority(1)
                .accessibilityIdentifier("step.home")
        }
        .padding(.horizontal, layout.headerMargin)
        .padding(.top, layout.isRegular ? 10 : 6)
    }

    private var progress: some View { StepProgressView(current: model.index + 1, total: model.steps.count) }

    private func picture(_ layout: StepLayout) -> some View {
        StepMediaCard(model: model, layout: layout)
    }

    private func sentence(_ layout: StepLayout) -> some View {
        VStack(spacing: 12) {
            Text(model.instructionText)
                .font(layout.isRegular ? .system(size: padSentence, weight: .bold) : .title.bold())
                .foregroundStyle(LoomiColor.textPrimary)
                .accessibilityFocused($sentenceIsFocused)
                .accessibilityIdentifier("step.sentence")
            if model.savingFailed { SavingFailedNote() }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .accessibilitySortPriority(9)
    }

    @ViewBuilder private func buttons(_ layout: StepLayout) -> some View {
        let row = textSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: layout.isRegular ? 16 : 12))
        row {
            Button(action: model.done) {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark").accessibilityHidden(true)
                    Text("common.done")
                }
            }
            .buttonStyle(LoomiPrimaryButtonStyle(height: layout.doneHeight, font: layout.doneFont, radius: layout.buttonRadius))
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            .disabled(model.isDoneWaiting)
            .accessibilitySortPriority(7)
            .accessibilityIdentifier("step.done")
            CommunicationButton(size: layout.loomiButton, radius: layout.buttonRadius, inset: 10, open: model.board)
                .accessibilitySortPriority(6)
                .accessibilityIdentifier("step.loomi")
        }
    }
}

/// A calm message. Nothing on the step changed.
struct SavingFailedNote: View {
    var body: some View {
        Label("report.error.note", systemImage: "exclamationmark.triangle.fill")
            .font(.body)
            .foregroundStyle(LoomiColor.attention)
            .accessibilityIdentifier("saving.failed")
    }
}

/// Ten marks. The current one is larger, so colour is not the only sign. VoiceOver reads the step number instead.
struct StepProgressView: View {
    let current: Int, total: Int
    var body: some View {
        HStack(spacing: 5) {
            ForEach(1...max(1, total), id: \.self) { number in
                Capsule()
                    .fill(number == current ? LoomiColor.action : number < current ? LoomiColor.toggleOn : LoomiColor.surfaceRaised)
                    .frame(height: number == current ? 12 : 6)
            }
        }
        .frame(height: 12)
        .accessibilityHidden(true)
    }
}
