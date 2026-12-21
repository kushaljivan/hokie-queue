import SwiftUI
import HokieQueueCore

enum AppLinks {
    // TODO(Kushal): real App Store link after approval
    static let appStore = URL(string: "https://apps.apple.com/app/hokie-queue")!
}

/// "Rush hour" app mark drawn in SwiftUI (same geometry as tools/make-icon.swift): four rounded orange bars
/// peaking at "now", with a cream dot above the tallest.
struct RushHourMark: View {
    var size: CGFloat = 32

    var body: some View {
        Canvas { ctx, sz in
            let k = sz.width / 100
            func rect(_ x: CGFloat, _ yUp: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
                CGRect(x: (x + 2.5) * k, y: (100 - yUp - h) * k, width: w * k, height: h * k)
            }
            for (x, h) in [(20.0, 22.0), (35, 40), (50, 54), (65, 34)] {
                let r = rect(x, 20, 10, h)
                ctx.fill(Path(roundedRect: r, cornerRadius: r.width / 2), with: .color(Theme.orange))
            }
            ctx.fill(Path(ellipseIn: rect(50, 79, 10, 10)), with: .color(Theme.cream))
        }
        .frame(width: size, height: size)
    }
}

/// The image shared from a spot's page (360 x 450 pt, rendered at 3x = 1080 x 1350 px).
struct ShareCardView: View {
    static let size = CGSize(width: 360, height: 450)

    let spotName: String
    let hallName: String?
    let reading: WaitReading
    let level: WaitLevel?
    let source: ReadingSource
    let now: Date

    private static let time: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Eastern.timeZone
        f.dateFormat = "EEE h:mm a"
        return f
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let hallName {
                Text(hallName.uppercased())
                    .font(.system(size: 13, weight: .bold)).tracking(1)
                    .foregroundStyle(Theme.cream.opacity(0.7))
                    .padding(.bottom, 4)
            }
            Text(spotName)
                .font(Theme.display(40))
                .foregroundStyle(Theme.cream)
                .lineLimit(2).minimumScaleFactor(0.6)
            Spacer(minLength: 16)
            badge
            if case .live(let ago) = source {
                HStack(spacing: 6) {
                    Circle().fill(Theme.colors(for: .short).bg).frame(width: 7, height: 7)
                    Text(ago < 1 ? "Timed by students just now" : "Timed by students \(ago) min ago")
                }
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Theme.colors(for: .short).bg)
                .padding(.top, 12)
            }
            Text("Right now · \(Self.time.string(from: now))")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.cream.opacity(0.8))
                .padding(.top, 10)
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                RushHourMark(size: 38)
                Text("Hokie Queue")
                    .font(Theme.display(22))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1).fixedSize()
            }
        }
        .padding(28)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
        .background(LinearGradient(colors: [Theme.maroon, Color(hex: 0x5A1330), Theme.deepMaroon],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .dark)
    }

    private var badge: some View {
        let c = Theme.colors(for: level)
        let isNumber = reading.unitText != nil
        return HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(reading.primaryText)
                .font(Theme.display(isNumber ? 72 : 44))
                .monospacedDigit()
            if let u = reading.unitText { Text(u).font(.system(size: 24, weight: .bold)).opacity(0.8) }
        }
        .lineLimit(1).minimumScaleFactor(0.5)
        .foregroundStyle(c.fg)
        .padding(.horizontal, 20).padding(.vertical, isNumber ? 4 : 14)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(c.bg))
    }

    /// Renders the card to a 1080 x 1350 px image.
    @MainActor func render() -> UIImage? {
        let r = ImageRenderer(content: self)
        r.scale = 3
        r.isOpaque = true
        return r.uiImage
    }
}

#if DEBUG
#Preview("Share card") {
    ShareCardView(spotName: "Burger '37", hallName: "Squires Food Court", reading: .minutes(8), level: .medium,
                  source: .live(minutesAgo: 6), now: Snapshot.previewNow)
}
#endif
