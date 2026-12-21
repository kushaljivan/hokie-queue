import SwiftUI
import HokieQueueCore

struct HallView: View {
    @Environment(AppModel.self) private var model
    let hall: Spot
    let onSelect: (Spot) -> Void

    var body: some View {
        ScreenBackground {
            ScrollView {
                if let engine = model.engine {
                    VStack(alignment: .leading, spacing: 8) {
                        if let sub = CardInfo.make(hall, engine: engine, now: model.now).subtitle {
                            Text(sub)
                                .font(.subheadline)
                                .foregroundStyle(Theme.cream.opacity(0.75))
                                .padding(.horizontal, 4).padding(.bottom, 6)
                        }
                        ForEach(NowView.sorted(engine.venues(of: hall.id), engine: engine, now: model.now), id: \.0.id) { spot, info in
                            Button { onSelect(spot) } label: { SpotCard(info: info) }
                                .buttonStyle(.plain)
                                .favoriteContextMenu(spot)
                        }
                    }
                    .padding(.horizontal, 16).padding(.top, 8)
                }
            }
            .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
            #if DEBUG
            .defaultScrollAnchor(ProcessInfo.processInfo.environment["HQ_SCROLL_BOTTOM"] == "1" ? .bottom : .top)
            #endif
            .refreshable { await model.onForeground() }
        }
        .navigationTitle(hall.name)
        .navigationBarTitleDisplayMode(.large)
        .toolbar { ToolbarItem(placement: .topBarTrailing) { FavoriteButton(spot: hall) } }
    }
}

#if DEBUG
#Preview("Hall") {
    NavigationStack {
        HallView(hall: Snapshot.preview.spots[0], onSelect: { _ in })
    }
    .environment(AppModel.preview)
    .preferredColorScheme(.dark)
}
#endif
