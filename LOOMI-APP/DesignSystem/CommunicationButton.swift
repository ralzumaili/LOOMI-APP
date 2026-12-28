import SwiftUI

/// LOOMI with a speech bubble. Opens the pictures. It never starts the microphone.
struct CommunicationButton: View {
    let size: CGSize
    let radius: CGFloat
    var inset: CGFloat = 10
    let open: () -> Void
    var body: some View {
        Button(action: open) {
            Image("aac_loomi_speaking").resizable().scaledToFit().padding(inset).frame(width: size.width, height: size.height)
        }
        .buttonStyle(LoomiTileButtonStyle(radius: radius))
        .accessibilityLabel(Text("a11y.loomi"))
        .accessibilityHint(Text("a11y.loomi.hint"))
    }
}
