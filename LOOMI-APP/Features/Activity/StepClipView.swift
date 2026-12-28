import AVFoundation
import OSLog
import SwiftUI

/// Plays the clip of a step: from the app bundle, without sound, again and again with a short rest on the last picture.
/// It has no controls of its own. The step decides when it moves.
@Observable @MainActor final class StepClipPlayer {
    enum State { case preparing, ready, failed }
    /// How long the last picture stays before the clip begins again.
    static let rest: Duration = .milliseconds(1500)
    /// A clip that is not ready after this time is given up, and the still picture takes its place.
    static let patience: Duration = .seconds(3)

    private(set) var state: State = .preparing
    /// Finished rounds. For tests.
    private(set) var rounds = 0
    @ObservationIgnored let player = AVPlayer()
    @ObservationIgnored private var isMoving = false
    @ObservationIgnored private var pause: Task<Void, Never>?
    @ObservationIgnored private var limit: Task<Void, Never>?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var end: (any NSObjectProtocol)?

    init(name: String, bundle: Bundle = .main) {
        player.isMuted = true
        player.actionAtItemEnd = .pause
        player.allowsExternalPlayback = false
        player.preventsDisplaySleepDuringVideoPlayback = false      // the step decides that, see ActivityView
        guard let url = bundle.url(forResource: name, withExtension: "mov") else { fail("is not in the app"); return }
        let item = AVPlayerItem(url: url)
        watch = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            let status = item.status
            Task { @MainActor in self?.changed(to: status) }
        }
        end = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.ended() }
        }
        player.replaceCurrentItem(with: item)
        limit = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            if !Task.isCancelled, self?.state == .preparing { self?.fail("was not ready in time") }
        }
    }

    func move(_ moves: Bool) {
        isMoving = moves
        guard state != .failed else { return }
        if !moves {
            pause?.cancel(); pause = nil
            player.pause()
        } else if atTheEnd {
            restart()
        } else {
            player.play()
        }
    }

    /// From the first picture. A paused step stays still.
    func restart() {
        guard isMoving, state != .failed else { return }
        pause?.cancel(); pause = nil
        player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
        player.play()
    }

    func close() {
        isMoving = false
        pause?.cancel(); limit?.cancel()
        watch = nil
        if let end { NotificationCenter.default.removeObserver(end) }
        end = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    isolated deinit { close() }

    private var atTheEnd: Bool {
        guard let item = player.currentItem, item.duration.isNumeric else { return false }
        return item.currentTime() >= item.duration
    }

    private func changed(to status: AVPlayerItem.Status) {
        switch status {
        case .readyToPlay where state == .preparing: state = .ready; limit?.cancel()
        case .failed: fail("cannot be played")
        default: break
        }
    }

    private func ended() {
        rounds += 1
        guard isMoving else { return }
        pause = Task { [weak self] in
            try? await Task.sleep(for: Self.rest)
            if !Task.isCancelled { self?.restart() }
        }
    }

    private func fail(_ problem: String) {
        guard state != .failed else { return }
        state = .failed
        limit?.cancel()
        player.pause()
        Logger(subsystem: "LOOMI", category: "clips").notice("A clip \(problem, privacy: .public). The still picture is shown.")
    }
}

struct StepClipView: View {
    let name: String
    let isMoving: Bool
    let round: Int
    let failed: () -> Void
    @State private var clip: StepClipPlayer?

    var body: some View {
        ZStack {
            if let clip {
                PlayerLayerView(player: clip.player)
                    .opacity(clip.state == .ready ? 1 : 0)
                    .animation(.easeInOut(duration: 0.2), value: clip.state == .ready)
            }
        }
        .onAppear {
            // Also after the picture board: the same clip waits on its picture.
            if clip == nil { clip = StepClipPlayer(name: name) }
            clip?.move(isMoving)
        }
        .onDisappear { clip?.move(false) }
        .onChange(of: isMoving) { _, moves in clip?.move(moves) }
        .onChange(of: round) { clip?.restart() }
        .onChange(of: clip?.state == .failed, initial: true) { _, hasFailed in if hasFailed { failed() } }
        .allowsHitTesting(false)
    }
}

private struct PlayerLayerView: UIViewRepresentable {
    final class LayerView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
    let player: AVPlayer

    func makeUIView(context: Context) -> LayerView {
        let view = LayerView()
        view.backgroundColor = .clear
        view.playerLayer.backgroundColor = nil
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.pixelBufferAttributes = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]      // keeps the transparent background
        view.playerLayer.player = player
        return view
    }
    func updateUIView(_ view: LayerView, context: Context) { view.playerLayer.player = player }
    static func dismantleUIView(_ view: LayerView, coordinator: ()) { view.playerLayer.player = nil }
}
