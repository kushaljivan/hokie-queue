#if DEBUG
import SwiftUI
import WidgetKit
import HokieQueueCore

/// HQ_WIDGET_GALLERY=1|2 (DEBUG): renders the widget and Live Activity views at their iPhone sizes for
/// screenshots, from the app's snapshot at its (possibly HQ_FAKE_NOW) time.
/// Page 1: small, medium, large. Page 2: Lock Screen accessories, Live Activity states.
struct WidgetGalleryView: View {
    @Environment(AppModel.self) private var model
    let page: Int

    var body: some View {
        ZStack {
            Color(hex: 0x1C1C22).ignoresSafeArea()
            if model.snapshot == nil {
                ProgressView()
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        if page == 2 { pageTwo } else { pageOne }
                    }
                    .padding(.vertical, 12)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }

    private var entry: WaitsEntry {
        let ids = ProcessInfo.processInfo.environment["HQ_WIDGET_SPOTS"]?.split(separator: ",").map(String.init)
        return WaitsTimeline.entry(snapshot: model.snapshot, ids: ids, at: model.now)
    }

    @ViewBuilder private var pageOne: some View {
        HStack(spacing: 22) {
            home(.systemSmall, 170, 170)
            home(.systemSmall, 170, 170, entry: WaitsTimeline.entry(snapshot: model.snapshot, ids: ["d2"], at: model.now))
        }
        home(.systemMedium, 364, 170)
        home(.systemLarge, 364, 382)
    }

    @ViewBuilder private var pageTwo: some View {
        HStack(spacing: 14) {
            accessory(.accessoryCircular, 76, 76)
            accessory(.accessoryRectangular, 172, 76)
        }
        accessory(.accessoryInline, 300, 24)
        let attrs = LineTimerAttributes(spotId: "squires-burger-37", spotName: "Burger '37",
                                        hallName: "Squires Food Court", shownValue: 15)
        let start = Date().addingTimeInterval(-372)
        activity(attrs, .init(startedAt: start), stale: false)
        activity(attrs, .init(startedAt: start, loggedMinutes: 6), stale: false)
        activity(attrs, .init(startedAt: start.addingTimeInterval(-3 * 3600)), stale: true)
    }

    private func home(_ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat, entry: WaitsEntry? = nil) -> some View {
        WaitsWidgetView(entry: entry ?? self.entry, family: family)
            .padding(16)
            .frame(width: w, height: h)
            .background(Theme.background)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .environment(\.colorScheme, .dark)
    }

    private func accessory(_ family: WidgetFamily, _ w: CGFloat, _ h: CGFloat) -> some View {
        WaitsWidgetView(entry: entry, family: family)
            .foregroundStyle(.white)
            .frame(width: w, height: h)
            .background(Color.white.opacity(0.06))
            .environment(\.colorScheme, .dark)
    }

    private func activity(_ a: LineTimerAttributes, _ s: LineTimerAttributes.ContentState, stale: Bool) -> some View {
        LineTimerLockScreenView(attributes: a, state: s, isStale: stale)
            .frame(width: 370)
            .background(Color(hex: 0x3D0D22))
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
#endif
