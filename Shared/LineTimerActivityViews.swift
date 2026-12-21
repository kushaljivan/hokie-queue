import SwiftUI
import AppIntents
import HokieQueueCore

// Live Activity views for the line timer. Compiled into the widget extension and the app (the app uses
// the Lock Screen view only for the DEBUG widget gallery).

enum ActivityStyle {
    static let background = LinearGradient(colors: [Color(hex: 0x5A1330), Color(hex: 0x2A0A18)],
                                           startPoint: .topLeading, endPoint: .bottomTrailing)
    static let onOrange = Color(hex: 0x2A0A18)
}

/// Count-up from `startedAt`, rendered by the system every second (no app updates needed).
struct ElapsedText: View {
    let startedAt: Date
    var body: some View {
        Text(timerInterval: startedAt...Date.distantFuture, countsDown: false)
            .monospacedDigit()
    }
}

struct LineTimerLockScreenView: View {
    let attributes: LineTimerAttributes
    let state: LineTimerAttributes.ContentState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label("\(attributes.isBar ? "In line" : "Waiting") at \(attributes.spotName)", systemImage: "stopwatch")
                    .font(WidgetFonts.semibold(16))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if let shown = attributes.shownValue, state.loggedMinutes == nil, !isStale {
                    Text("We showed ~\(shown) min")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Theme.cream.opacity(0.7))
                        .lineLimit(1)
                }
            }
            if let logged = state.loggedMinutes {
                Label("Logged \(logged) min", systemImage: "checkmark.circle.fill")
                    .font(WidgetFonts.display(28))
                    .foregroundStyle(Theme.orange)
                Text("Thanks for making Hokie Queue more accurate.")
                    .font(.system(size: 13)).foregroundStyle(Theme.cream.opacity(0.75))
            } else if isStale {
                Text("Timer expired")
                    .font(WidgetFonts.display(28))
                    .foregroundStyle(Theme.cream)
                Text("Timers stop after 3 hours. Nothing was logged.")
                    .font(.system(size: 13)).foregroundStyle(Theme.cream.opacity(0.75))
            } else {
                HStack(alignment: .center, spacing: 12) {
                    ElapsedText(startedAt: state.startedAt)
                        .font(WidgetFonts.display(40))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 2) {
                        Button(intent: FinishLineTimerIntent()) {
                            Text(attributes.isBar ? "I'm inside" : "I have my food")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(ActivityStyle.onOrange)
                                .padding(.horizontal, 14).padding(.vertical, 10)
                                .background(Capsule().fill(Theme.orange))
                        }
                        .buttonStyle(.plain)
                        Button(intent: CancelLineTimerIntent()) {
                            Text("Cancel")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(Theme.cream.opacity(0.75))
                                .padding(.vertical, 4).padding(.horizontal, 12)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Cancel timer")
                    }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
    }
}
