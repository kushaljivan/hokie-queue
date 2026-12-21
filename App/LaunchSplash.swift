import SwiftUI

/// Continues the static launch screen (LaunchBackground + LaunchMark, centered at its natural size)
/// so the hand-off is seamless. It holds until the first data is in (or 1.2 s, whichever is first),
/// then pops the logo slightly, shrinks it away and fades into the app.
struct LaunchSplash: View {
    var isReady: Bool
    var onShrink: () -> Void
    var onFinished: () -> Void

    @State private var scale: CGFloat = 1
    @State private var markOpacity: Double = 1
    @State private var backgroundOpacity: Double = 1
    @State private var started = false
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
        .onChange(of: isReady, initial: true) { _, ready in if ready { Task { await run() } } }
        .task {
            try? await Task.sleep(for: .milliseconds(1200))
            await run()
        }
    }

    @MainActor private func run() async {
        guard !started else { return }
        started = true
        if reduceMotion {
            onShrink()
            withAnimation(.easeOut(duration: 0.25)) { markOpacity = 0; backgroundOpacity = 0 }
            try? await Task.sleep(for: .milliseconds(260))
            onFinished()
            return
        }
        // 1. small pop
        withAnimation(.spring(duration: 0.24, bounce: 0.4)) { scale = 1.1 }
        try? await Task.sleep(for: .milliseconds(220))
        // 2. shrink away while the app fades in behind it
        onShrink()
        withAnimation(.easeIn(duration: 0.3)) { scale = 0.3; markOpacity = 0 }
        withAnimation(.easeInOut(duration: 0.35).delay(0.1)) { backgroundOpacity = 0 }
        try? await Task.sleep(for: .milliseconds(460))
        onFinished()
    }
}
