import SwiftUI

/// SEC-01 to SEC-07.
struct PINGateView: View {
    @Bindable var model: CaregiverViewModel
    let screen: PINScreen
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: 450)
                .padding(.horizontal, 24)
                .padding(.top, 12)
                .padding(.bottom, 16)
                .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .top, spacing: 0) { header }
        .safeAreaInset(edge: .bottom, spacing: 0) { buttons }
        .background { LoomiColor.canvas.ignoresSafeArea() }
        .task(id: model.pin) { await model.pinChanged() }
        .alert("report.error.note", isPresented: $model.failed) { Button("common.try_again") {} }
    }

    private var isStart: Bool { screen == .enter || screen == .locked }

    private var header: some View {
        HStack {
            RoundIconButton(systemImage: isStart ? "xmark" : "chevron.backward", label: isStart ? "a11y.close" : "a11y.back",
                            size: isPad ? 48 : 44, action: model.back)
                .accessibilitySortPriority(-1)
                .accessibilityIdentifier("pin.back")
            Spacer()
        }
        .padding(.horizontal, isPad ? 32 : 16)
        .padding(.vertical, 4)
        .background(LoomiColor.canvas)
        .accessibilityElement(children: .contain)      // the button keeps its own size, not that of the whole bar
        .accessibilitySortPriority(-1)
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .enter:
            VStack(spacing: isPad ? 24 : 12) {
                PINEntryView(title: model.attemptsLeft == nil ? "pin.enter.title" : "pin.incorrect.title",
                             message: model.attemptsLeft.map { L10n.string("pin.attempts_left", $0) },
                             isError: model.attemptsLeft != nil, isBusy: model.isBusy, count: model.pin.count) { model.press($0, on: screen) }
                Button("pin.forgot", action: model.forgotPIN)
                    .font(.headline)
                    .foregroundStyle(LoomiColor.accent)
                    .frame(minWidth: 200, minHeight: 48)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("pin.forgot")
            }
        case .locked:
            VStack(spacing: 28) {
                PINMessage(symbol: "clock", title: "pin.locked.title", note: "pin.locked.note")
                Text(Duration.seconds(model.secondsLeft).formatted(.time(pattern: .minuteSecond)))
                    .font(.largeTitle.bold().monospacedDigit())
                    .foregroundStyle(LoomiColor.textPrimary)
                    .accessibilityLabel(Duration.seconds(model.secondsLeft).formatted(.units(allowed: [.minutes, .seconds], width: .wide)))
                    .accessibilityIdentifier("pin.wait")
            }
            .task {
                while !Task.isCancelled {
                    model.refreshWait()
                    try? await Task.sleep(for: .seconds(0.5))
                }
            }
        case .forgot:
            PINMessage(symbol: "faceid", title: "pin.recovery.title", note: "pin.recovery.note")
        case .unavailable:
            PINMessage(symbol: "exclamationmark.triangle.fill", title: "pin.unavailable.title", note: "pin.unavailable.note")
        case .new:
            PINEntryView(title: "pin.new.title", message: L10n.string("pin.new.note"), count: model.pin.count) { model.press($0, on: screen) }
                .id(PINScreen.new)
        case .confirm:
            PINEntryView(title: "pin.new.confirm.title", message: model.pinsDiffer ? L10n.string("pin.mismatch") : nil,
                         isError: model.pinsDiffer, isBusy: model.isBusy, count: model.pin.count) { model.press($0, on: screen) }
                .id(PINScreen.confirm)
        }
    }

    @ViewBuilder private var buttons: some View {
        VStack(spacing: 12) {
            switch screen {
            case .locked:
                Button("pin.forgot", action: model.forgotPIN).buttonStyle(LoomiPrimaryButtonStyle()).accessibilityIdentifier("pin.forgot")
            case .forgot:
                Button("pin.recovery.continue") { Task { await model.confirmDevice() } }
                    .buttonStyle(LoomiPrimaryButtonStyle())
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("pin.device")
            case .unavailable:
                Button("pin.unavailable.back", action: model.showStart).buttonStyle(LoomiPlainButtonStyle()).accessibilityIdentifier("pin.start")
                Button("pin.unavailable.retry", action: model.forgotPIN).buttonStyle(LoomiPrimaryButtonStyle()).accessibilityIdentifier("pin.retry")
            case .enter, .new, .confirm:
                EmptyView()
            }
        }
        .frame(maxWidth: isPad ? 420 : 560)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, isPad ? 120 : 12)
        .frame(maxWidth: .infinity)
    }
}

/// Symbol, title and explanation of the PIN screens without digits.
private struct PINMessage: View {
    let symbol: String, title: LocalizedStringKey, note: LocalizedStringKey
    @ScaledMetric(relativeTo: .title2) private var symbolSize: CGFloat = 36

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: symbol)
                .font(.system(size: symbolSize))
                .foregroundStyle(LoomiColor.accent)
                .frame(minHeight: 44)
                .accessibilityHidden(true)
            Text(title).font(.title2.bold()).foregroundStyle(LoomiColor.textPrimary).padding(.top, 20).accessibilityAddTraits(.isHeader)
            Text(note).font(.subheadline).foregroundStyle(LoomiColor.textSecondary).padding(.top, 6)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }
}
