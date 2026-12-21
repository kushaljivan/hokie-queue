import SwiftUI
import HokieQueueCore

/// Dark text on the orange accent.
private let onOrange = Color(hex: 0x2A0A18)

enum TimerFormat {
    /// "06:12", or "1:02:05" past an hour.
    static func clock(_ elapsed: TimeInterval) -> String {
        let s = max(0, Int(elapsed))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%02d:%02d", m, sec)
    }

    /// "6 minutes 12 seconds waiting" ("in line" for bars).
    static func spoken(_ elapsed: TimeInterval, isBar: Bool = false) -> String {
        let s = max(0, Int(elapsed))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        func unit(_ n: Int, _ w: String) -> String { "\(n) \(w)\(n == 1 ? "" : "s")" }
        var parts: [String] = []
        if h > 0 { parts.append(unit(h, "hour")) }
        if h > 0 || m > 0 { parts.append(unit(m, "minute")) }
        parts.append(unit(sec, "second"))
        return parts.joined(separator: " ") + (isBar ? " in line" : " waiting")
    }
}

/// Spot detail: "Start timer" button, the running timer card, or the brief thanks.
struct LineTimerSection: View {
    @Environment(AppModel.self) private var model
    let spot: Spot
    @State private var confirmReplace = false

    var body: some View {
        if let t = model.activeTimer, t.spotId == spot.id {
            runningCard(t)
                .transition(.opacity)
        } else if let thanks = model.timerThanks, model.activeTimer == nil {
            ThanksPill(text: thanks)
        } else if model.canTime(spot) {
            startButton
        }
    }

    private var startButton: some View {
        VStack(spacing: 6) {
            Button {
                if model.activeTimer != nil { confirmReplace = true } else { start() }
            } label: {
                Label("Start timer", systemImage: "stopwatch")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(onOrange)
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.orange))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Starts a timer for your wait at \(spot.name)")
            Text(spot.category == .nightlife ? "Start when you join the line, stop when you're inside." : "Start when you join the line, stop when you have your food.")
                .font(.system(size: 12.5))
                .foregroundStyle(Theme.cream.opacity(0.7))
                .frame(maxWidth: .infinity)
        }
        .confirmationDialog(replaceTitle, isPresented: $confirmReplace, titleVisibility: .visible) {
            Button("Stop and time \(spot.name)", role: .destructive) { start() }
            Button("Keep timing", role: .cancel) {}
        }
    }

    private var replaceTitle: String {
        let name = model.activeTimer.flatMap { model.spot(id: $0.spotId)?.name } ?? "the other spot"
        return "Stop timing \(name)?"
    }

    private func start() {
        withAnimation(.easeInOut(duration: 0.25)) { model.startTimer(spot: spot) }
    }

    private func runningCard(_ t: LineTimer) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(spot.category == .nightlife ? "In line" : "Waiting", systemImage: "stopwatch")
                    .font(.system(size: 12, weight: .bold)).textCase(.uppercase).tracking(0.8)
                    .foregroundStyle(Theme.cardSecondary)
                Spacer()
                if let shown = t.shownValue {
                    Text("We showed ~\(shown) min")
                        .font(.system(size: 12.5)).foregroundStyle(Theme.cardSecondary)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let e = t.elapsed(at: model.liveNow(ctx.date))
                Text(TimerFormat.clock(e))
                    .font(Theme.display(40, relativeTo: .largeTitle).monospacedDigit())
                    .foregroundStyle(Color(hex: 0x2B2420))
                    .accessibilityLabel(TimerFormat.spoken(e))
            }
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { model.finishTimer() }
            } label: {
                Text(spot.category == .nightlife ? "I'm inside" : "I have my food")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(onOrange)
                    .frame(maxWidth: .infinity).padding(.vertical, 13)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.orange))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Stops the timer and logs your wait")
            Button {
                withAnimation(.easeInOut(duration: 0.25)) { model.cancelTimer() }
            } label: {
                Text("Cancel")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Theme.cardSecondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Cancel timer")
            .accessibilityHint("Stops the timer without logging")
        }
        .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
    }
}

/// Compact bar pinned above the Now tab while a timer runs. Tap opens the spot; Done finishes.
struct TimerBanner: View {
    @Environment(AppModel.self) private var model
    let onOpen: (Spot) -> Void

    var body: some View {
        if let t = model.activeTimer {
            let name = model.spot(id: t.spotId)?.name ?? "line"
            let isBar = model.spot(id: t.spotId)?.category == .nightlife
            let lead = isBar ? "In line" : "Waiting"
            HStack(spacing: 10) {
                Button { if let s = model.spot(id: t.spotId) { onOpen(s) } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "stopwatch").font(.system(size: 15, weight: .bold))
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let e = t.elapsed(at: model.liveNow(ctx.date))
                            Text("\(lead) at \(name) · \(TimerFormat.clock(e))")
                                .font(.system(size: 14, weight: .semibold).monospacedDigit())
                                .lineLimit(1).minimumScaleFactor(0.8)
                                .accessibilityLabel("\(lead) at \(name), \(TimerFormat.spoken(e, isBar: isBar))")
                        }
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens \(name)")
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { model.finishTimer() }
                } label: {
                    Text("Done")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(Theme.cream)
                        .padding(.horizontal, 14).padding(.vertical, 7)
                        .background(Capsule().fill(onOrange))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(isBar ? "I'm inside" : "I have my food")
            }
            .foregroundStyle(onOrange)
            .padding(.leading, 14).padding(.trailing, 8).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.orange))
            .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
            .transition(.opacity.combined(with: .move(edge: .top)))
        } else if let thanks = model.timerThanks {
            ThanksPill(text: thanks)
                .padding(.horizontal, 16).padding(.top, 4).padding(.bottom, 4)
                .transition(.opacity)
        }
    }
}

private struct ThanksPill: View {
    let text: String
    var body: some View {
        Label(text, systemImage: "checkmark.circle.fill")
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(onOrange)
            .frame(maxWidth: .infinity).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.orange))
            .accessibilityAddTraits(.updatesFrequently)
    }
}
