import SwiftUI
import HokieQueueCore

/// Dark text on the orange accent (matches the line timer buttons).
private let onOrange = Color(hex: 0x2A0A18)
private let cardText = Color(hex: 0x2B2420)

/// "See what's near you first": asks for When-In-Use location only after the user taps "Turn on".
struct LocationPermissionCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: "location.fill").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(Theme.orange)
                Text("See what's near you first")
                    .font(Theme.display(18, relativeTo: .headline))
                    .foregroundStyle(cardText)
            }
            Text("Hokie Queue uses your location only while the app is open, to put nearby spots first. It's never saved or sent.")
                .font(.system(size: 13.5))
                .foregroundStyle(Theme.cardSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button { model.location.requestPermission() } label: {
                    Text("Turn on")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(onOrange)
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(Capsule().fill(Theme.orange))
                }
                .buttonStyle(.plain)
                Button { withAnimation(.easeInOut(duration: 0.25)) { model.snoozeLocationCard() } } label: {
                    Text("Not now")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Theme.cardSecondary)
                        .padding(.horizontal, 12).padding(.vertical, 9)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 2)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
        .padding(.top, 12)
    }
}

/// "You're at Squires Food Court" with one-tap chips that start the line timer.
struct NearbyShortcutCard: View {
    @Environment(AppModel.self) private var model
    let shortcut: Shortcut
    /// Opens a spot ("+N more" opens the nearest hall).
    let onOpen: (Spot) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Text(shortcut.title)
                    .font(Theme.display(19, relativeTo: .headline))
                    .foregroundStyle(cardText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button {
                    withAnimation(.easeInOut(duration: 0.25)) { model.dismissShortcut(shortcut) }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Theme.cardSecondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color(hex: 0xEFE7DC)))
                }
                .buttonStyle(.plain)
                .padding(.top, -2).padding(.trailing, -4)
                .accessibilityLabel("Hide")
            }
            if shortcut.isSingleStandalone, let only = shortcut.options.first {
                Button { start(only.spot) } label: {
                    Label("In line at \(only.spot.name)? Start timer", systemImage: "stopwatch")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(onOrange)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.orange))
                }
                .buttonStyle(.plain)
            } else {
                Text("In line? Tap it to time your wait.")
                    .font(.system(size: 12.5))
                    .foregroundStyle(Theme.cardSecondary)
                    .padding(.top, -6)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                          alignment: .leading, spacing: 8) {
                    ForEach(shortcut.options, id: \.spot.id) { option in
                        Button { start(option.spot) } label: { chip(option) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Starts a timer for your wait at \(option.spot.name)")
                    }
                }
                if shortcut.moreCount > 0, let hall = shortcut.moreHall {
                    Button { onOpen(hall) } label: {
                        HStack(spacing: 3) {
                            Text("+\(shortcut.moreCount) more at \(hall.name)")
                            Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold))
                        }
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(Theme.maroon)
                        .padding(.vertical, 2)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.cream))
        .padding(.top, 12)
        .transition(.opacity.combined(with: .move(edge: .top)))
    }

    /// Two-line chip ("Burger '37" / "~15 min") so two fit side by side.
    private func chip(_ o: Shortcut.Option) -> some View {
        let wait: String? = o.minutes.map { $0 == 0 ? "No line" : "~\($0) min" }
        return HStack(spacing: 7) {
            Image(systemName: "stopwatch").font(.system(size: 15, weight: .bold))
            VStack(alignment: .leading, spacing: 0) {
                Text(o.spot.name).font(.system(size: 14.5, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.8)
                Text(wait ?? "Start timer").font(.system(size: 12, weight: .semibold)).opacity(0.8)
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(onOrange)
        .padding(.horizontal, 11).padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.orange))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wait.map { "\(o.spot.name) · \($0)" } ?? o.spot.name)
    }

    private func start(_ spot: Spot) {
        withAnimation(.easeInOut(duration: 0.25)) { model.startTimer(spot: spot) }
    }
}
