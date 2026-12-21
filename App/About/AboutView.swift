import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    // TODO: replace with the real hosted privacy policy URL before App Store submission.
    static let privacyURL = URL(string: "https://hokiequeue.app/privacy")!

    var body: some View {
        NavigationStack {
            ScreenBackground {
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        Text("Not affiliated with Virginia Tech.")
                            .font(.headline).foregroundStyle(Theme.cream)
                        section("How the numbers are made",
                                "Dining and nightlife waits are estimates built from typical patterns for each time of day, adjusted for game days. Gym numbers are live occupancy readings, and are labeled when they are out of date. Estimates are a guide, not a guarantee.")
                        section("What a wait means",
                                "Total wait: from joining the line (or ordering at the counter) until your food is in hand. For bars, until you're inside.")
                        section("Your answers",
                                "Occasionally the app asks whether an estimate was right. Answers are sent with a random ID created on your device. There are no accounts and no personal information is collected.")
                        Link("Privacy policy", destination: Self.privacyURL)
                            .font(.headline).foregroundStyle(Theme.orange)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
            }
            .navigationTitle("About")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } } }
        }
    }

    private func section(_ title: String, _ body: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline).foregroundStyle(Theme.cream)
            Text(body).font(.subheadline).foregroundStyle(Theme.cream.opacity(0.8))
        }
    }
}
