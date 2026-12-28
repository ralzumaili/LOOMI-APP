import SwiftUI

extension View {
    /// Tells about every touch in the window, and about VoiceOver moving on. No tap or scroll is changed by it.
    func onAnyTouch(_ action: @escaping () -> Void) -> some View {
        background { TouchWatcher(action: action).accessibilityHidden(true) }
            .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.elementFocusedNotification)) { _ in action() }
    }
}

private struct TouchWatcher: UIViewRepresentable {
    let action: () -> Void
    func makeUIView(context: Context) -> WatchingView { WatchingView() }
    func updateUIView(_ view: WatchingView, context: Context) { view.recognizer.action = action }

    final class WatchingView: UIView {
        let recognizer = AnyTouchRecognizer()
        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            recognizer.view?.removeGestureRecognizer(recognizer)
            newWindow?.addGestureRecognizer(recognizer)
        }
    }
    /// Never recognises anything. It only sees that a finger came down.
    final class AnyTouchRecognizer: UIGestureRecognizer {
        var action: () -> Void = {}
        init() {
            super.init(target: nil, action: nil)
            cancelsTouchesInView = false
            delaysTouchesEnded = false
        }
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            action()
            state = .failed
        }
    }
}
