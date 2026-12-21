import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit
import HokieQueueCore

struct LineTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LineTimerAttributes.self) { context in
            LineTimerLockScreenView(attributes: context.attributes, state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Color(hex: 0x3D0D22))
                .activitySystemActionForegroundColor(Theme.cream)
                .widgetURL(DeepLink.url(spotId: context.attributes.spotId))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "stopwatch.fill")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(Theme.orange)
                        .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let shown = context.attributes.shownValue {
                        Text("Showed ~\(shown) min")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(Theme.cream.opacity(0.7))
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(context.attributes.spotName)
                        .font(WidgetFonts.semibold(16))
                        .foregroundStyle(Theme.cream)
                        .lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if let logged = context.state.loggedMinutes {
                        Label("Logged \(logged) min", systemImage: "checkmark.circle.fill")
                            .font(WidgetFonts.display(24))
                            .foregroundStyle(Theme.orange)
                    } else if context.isStale {
                        Text("Timer expired").font(WidgetFonts.display(24)).foregroundStyle(Theme.cream)
                    } else {
                        HStack(spacing: 12) {
                            ElapsedText(startedAt: context.state.startedAt)
                                .font(WidgetFonts.display(36))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Button(intent: FinishLineTimerIntent()) {
                                Text(context.attributes.isBar ? "I'm inside" : "I have my food")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundStyle(ActivityStyle.onOrange)
                                    .padding(.horizontal, 14).padding(.vertical, 10)
                                    .background(Capsule().fill(Theme.orange))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            } compactLeading: {
                Image(systemName: "stopwatch")
                    .foregroundStyle(Theme.orange)
            } compactTrailing: {
                if let logged = context.state.loggedMinutes {
                    Text("\(logged) min").foregroundStyle(Theme.orange)
                } else {
                    ElapsedText(startedAt: context.state.startedAt)
                        .frame(maxWidth: 52)
                        .foregroundStyle(Theme.orange)
                }
            } minimal: {
                Image(systemName: "stopwatch")
                    .foregroundStyle(Theme.orange)
            }
            .widgetURL(DeepLink.url(spotId: context.attributes.spotId))
            .keylineTint(Theme.orange)
        }
    }
}

#if DEBUG
extension LineTimerAttributes {
    static var preview: LineTimerAttributes {
        LineTimerAttributes(spotId: "burger-37", spotName: "Burger '37", hallName: "Squires Food Court", shownValue: 15)
    }
}

#Preview("Lock Screen", as: .content, using: LineTimerAttributes.preview) {
    LineTimerLiveActivity()
} contentStates: {
    LineTimerAttributes.ContentState(startedAt: .now.addingTimeInterval(-372))
    LineTimerAttributes.ContentState(startedAt: .now.addingTimeInterval(-372), loggedMinutes: 6)
}
#endif
