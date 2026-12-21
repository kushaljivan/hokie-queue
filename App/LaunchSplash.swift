import SwiftUI

/// Continues the static launch screen (LaunchBackground + LaunchMark, centered at its natural size)
/// so the hand-off is seamless, then animates: a quick pop, a shrink, and a fade into the app.
struct LaunchSplash: View {
    var onFinished: () -> Void

    @State private var scale: CGFloat = 1
    @State private var markOpacity: Double = 1
    @State private var backgroundOpacity: Double = 1
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Color("LaunchBackground").ignoresSafeArea().opacity(backgroundOpacity)
            Image("LaunchMark")
                .scaleEffect(scale)
                .opacity(markOpacity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            if reduceMotion {
                withAnimation(.easeOut(duration: 0.25)) { markOpacity = 0; backgroundOpacity = 0 }
                try? await Task.sleep(for: .milliseconds(250))
                onFinished()
                return
            }
            // 1. small pop
            withAnimation(.spring(duration: 0.22, bounce: 0.35)) { scale = 1.08 }
            try? await Task.sleep(for: .milliseconds(200))
            // 2. shrink away while the app fades in behind it
            withAnimation(.easeIn(duration: 0.32)) { scale = 0.35; markOpacity = 0 }
            withAnimation(.easeInOut(duration: 0.38).delay(0.08)) { backgroundOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(480))
            onFinished()
        }
    }
}
