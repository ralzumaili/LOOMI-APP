import SwiftUI

/// The picture with pause, timer and replay on it. The controls keep their physical place in both languages.
struct StepMediaCard: View {
    let model: ActivityViewModel
    let layout: StepLayout

    var body: some View {
        ZStack(alignment: .bottom) {
            if let step = model.step {
                StepPicture(step: step, layout: layout, clip: model.clip, isMoving: model.clipIsMoving, round: model.clipRound)
                    .opacity(model.isPaused ? 0.4 : 1)
                    .id(step.stepID)
                    .transition(.opacity)
            }
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.easeInOut(duration: 0.25), value: model.index)
        .loomiCard(LoomiColor.surface, radius: layout.pictureRadius, outline: .clear)
        .clipShape(.rect(cornerRadius: layout.pictureRadius, style: .continuous))
    }

    private var controls: some View {
        HStack(spacing: 8) {
            MediaControlButton(systemImage: model.isPaused ? "play.fill" : "pause.fill", label: model.isPaused ? "a11y.resume" : "a11y.pause",
                               size: layout.control, isMain: model.isPaused) { model.isPaused ? model.resume() : model.pause() }
                .accessibilitySortPriority(5)
                .accessibilityIdentifier("step.pause")
            Spacer(minLength: 0)
            if model.showsTimer {
                TimerPill(model: model, height: layout.control)
                    .accessibilitySortPriority(4)
                Spacer(minLength: 0)
            }
            MediaControlButton(systemImage: "speaker.wave.2.fill", label: "a11y.replay", size: layout.control, action: model.replay)
                .accessibilitySortPriority(3)
                .accessibilityIdentifier("step.replay")
        }
        .environment(\.layoutDirection, .leftToRight)
        .padding(layout.pictureInset)
    }
}

/// Shows the clip of the step, or the still picture if there is none, if movement is not wanted, or if the clip cannot play.
/// Places a picture as in the design: whole above the controls, a close-up that runs out at the bottom, or from edge to edge.
private struct StepPicture: View {
    let step: ActivityStep
    let layout: StepLayout
    let clip: String?
    let isMoving: Bool
    let round: Int
    @State private var clipFailed = false
    private var showsClip: Bool { clip != nil && !clipFailed }

    var body: some View {
        GeometryReader { card in
            let top: CGFloat = layout.isRegular ? 18 : 13
            let free = max(0, card.size.height - layout.pictureInset - layout.control - 5)      // above the controls
            if let clip, !clipFailed {
                clipView(clip, card: card.size, free: free)
            } else { switch step.imagePlacement ?? .whole {
            case .whole:
                image.frame(width: max(0, card.size.width - 2 * layout.pictureInset), height: max(0, free - top))
                    .padding(.top, top).frame(maxWidth: .infinity)
            case .edgeToEdge:
                image.frame(width: card.size.width, height: free * 0.86)
            case .closeUp:
                image.frame(width: card.size.width * 0.96, height: card.size.height * 1.24)
                    .padding(.top, card.size.height * 0.05).frame(maxWidth: .infinity)
            } }
        }
        .clipped()
        .contentShape(.accessibility, .rect)       // a close-up is larger than the card
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(Text(verbatim: (showsClip ? step.videoDescription ?? step.imageDescription : step.imageDescription).text))
        .accessibilitySortPriority(8)
        .accessibilityIdentifier("step.picture")
    }
    /// The clips are square. LOOMI stands whole above the controls. A close-up shows only head and chest and ends at the lower edge of the card.
    private func clipView(_ name: String, card: CGSize, free: CGFloat) -> some View {
        let endsBelow = step.videoPlacement == .closeUp
        let side = endsBelow ? min(card.width * 1.2, card.height * 1.1) : min(card.width, free)
        return StepClipView(name: name, isMoving: isMoving, round: round, failed: { clipFailed = true })
            .frame(width: side, height: side)
            .offset(y: endsBelow ? card.height - side * 0.955 : max(0, (free - side) / 2))
            .frame(width: card.width)      // in the middle, also if the clip is wider than the card
    }
    private var image: some View { Image(step.imageAsset).resizable().scaledToFit() }
}

private struct MediaControlButton: View {
    let systemImage: String
    let label: LocalizedStringKey
    let size: CGFloat
    var isMain = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage).font(.system(size: size * 0.4, weight: .semibold)).frame(width: size, height: size)
        }
        .buttonStyle(ControlStyle(shape: Circle(), isMain: isMain))
        .accessibilityLabel(Text(label))
    }
}

/// The time that is left. A tap hides or shows it. Hidden, it still counts.
private struct TimerPill: View {
    let model: ActivityViewModel
    let height: CGFloat
    @ScaledMetric(relativeTo: .title3) private var scale: CGFloat = 1
    private var isFinished: Bool { model.secondsLeft == 0 }
    private var time: Duration { .seconds(model.secondsLeft) }

    var body: some View {
        Button(action: model.toggleTimer) {
            if model.isTimerHidden {
                Image(systemName: "timer").font(.system(size: height * 0.4, weight: .semibold))
                    .foregroundStyle(LoomiColor.textSecondary).frame(width: height, height: height)
            } else {
                HStack(spacing: height * 0.18) {
                    ring.frame(width: height * 0.57, height: height * 0.57)
                    Text(time.formatted(.time(pattern: .minuteSecond)))
                        .font(.system(size: height * 0.34 * min(scale, 1.25), weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(model.isPaused ? LoomiColor.textSecondary : LoomiColor.textPrimary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                }
                .padding(.leading, height * 0.17).padding(.trailing, height * 0.2)
                .frame(width: height * 2.3, height: height)
            }
        }
        .buttonStyle(ControlStyle(shape: Capsule(), isMain: false))
        .accessibilityLabel(Text(model.isTimerHidden ? "a11y.timer.show" : "a11y.timer.hide"))
        .accessibilityValue(isFinished ? model.timerFinishedText
                            : time.formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
        .accessibilityIdentifier("step.timer")
    }

    @ViewBuilder private var ring: some View {
        if isFinished {
            Image(systemName: "checkmark").font(.system(size: height * 0.26, weight: .bold)).foregroundStyle(LoomiColor.surface)
                .frame(maxWidth: .infinity, maxHeight: .infinity).background(LoomiColor.accent, in: .circle)
        } else {
            let line = height * 0.075
            ZStack {
                Circle().stroke(LoomiColor.border.opacity(0.4), lineWidth: line)
                Circle().trim(from: 0, to: model.timerShare)
                    .stroke(model.isPaused ? LoomiColor.textSecondary : LoomiColor.accent, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .padding(line / 2)
        }
    }
}

private struct ControlStyle<S: InsettableShape>: ButtonStyle {
    @Environment(\.colorSchemeContrast) private var contrast
    let shape: S
    let isMain: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(isMain ? LoomiColor.onAction : LoomiColor.textPrimary)
            .background(fill(configuration.isPressed), in: shape)
            .overlay { if contrast == .increased { shape.strokeBorder(LoomiColor.border, lineWidth: 2) } }
            .contentShape(shape)
    }
    private func fill(_ isPressed: Bool) -> Color {
        if isMain { return isPressed ? LoomiColor.actionPressed : LoomiColor.action }
        return isPressed ? LoomiColor.surfacePressed : LoomiColor.surfaceRaised
    }
}
