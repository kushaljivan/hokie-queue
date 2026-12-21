import SwiftUI
import HokieQueueCore

/// Orange "was that right?" prompt at the top of the Now tab. One tap answers; the card then
/// says "Thanks!" for 1.5 s and calls `onFinished` so the parent can animate it away.
struct FeedbackCard: View {
    let feedback: LastView
    /// Parent dining hall of the venue, if any ("Burger '37 (Squires Food Court)").
    let hallName: String?
    let onAnswer: (FeedbackAnswer?) -> Void
    let onFinished: () -> Void

    @State private var thanked = false

    private var question: String { FeedbackPolicy.question(for: feedback, hallName: hallName) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if thanked {
                Text("Thanks!")
                    .font(.system(size: 13, weight: .semibold))
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 8)
                    .accessibilityAddTraits(.updatesFrequently)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    Text(question).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    Button { onAnswer(nil); onFinished() } label: {
                        Image(systemName: "xmark").font(.system(size: 12, weight: .bold))
                            .frame(width: 32, height: 32).contentShape(Rectangle())
                    }
                    .padding(.top, -8).padding(.trailing, -8)
                    .accessibilityLabel("Dismiss")
                }
                HStack(spacing: 6) {
                    ForEach(FeedbackPolicy.buttonTitles(for: feedback.display), id: \.0) { answer, title in
                        Button { tap(answer) } label: {
                            Text(title).font(.system(size: 12, weight: .bold))
                                .frame(maxWidth: .infinity).padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 10).fill(Color.white.opacity(0.22)))
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.orange))
        .padding(.top, 12)
        #if DEBUG
        .task {
            guard let raw = ProcessInfo.processInfo.environment["HQ_AUTO_ANSWER"],
                  let a = FeedbackAnswer(rawValue: raw) else { return }
            try? await Task.sleep(for: .seconds(1))
            if !thanked { tap(a) }
        }
        #endif
    }

    private func tap(_ answer: FeedbackAnswer) {
        guard !thanked else { return }
        onAnswer(answer)
        withAnimation { thanked = true }
        Task {
            try? await Task.sleep(for: .milliseconds(1500))
            onFinished()
        }
    }
}
