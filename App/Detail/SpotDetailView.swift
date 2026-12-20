import SwiftUI
import HokieQueueCore

/// Placeholder; Task 10 replaces the body.
struct SpotDetailView: View {
    @Environment(AppModel.self) private var model
    let spot: Spot

    var body: some View {
        ScreenBackground {
            VStack(spacing: 8) {
                Text(spot.name).font(.title.bold()).foregroundStyle(Theme.cream)
                if let engine = model.engine {
                    let r = engine.reading(for: spot.id, at: model.now)
                    Text(r.primaryText + (r.unitText.map { " \($0)" } ?? ""))
                        .font(.title3).foregroundStyle(Theme.cream.opacity(0.8))
                }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}
