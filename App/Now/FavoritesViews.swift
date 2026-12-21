import SwiftUI
import HokieQueueCore

/// Star toggle (orange when on) for a spot's favorite state.
struct FavoriteButton: View {
    @Environment(AppModel.self) private var model
    let spot: Spot

    var body: some View {
        let on = model.isFavorite(spot)
        Button { withAnimation(.easeInOut(duration: 0.2)) { model.toggleFavorite(spot) } } label: {
            Image(systemName: on ? "star.fill" : "star")
                .font(.system(size: 19, weight: .semibold))
                .foregroundStyle(on ? Theme.orange : Theme.cream.opacity(0.85))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: on)
        .accessibilityLabel(on ? "Remove from Favorites" : "Add to Favorites")
    }
}

/// Long-press "Add to Favorites" / "Remove from Favorites" on a spot card.
struct FavoriteContextMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    let spot: Spot

    func body(content: Content) -> some View {
        content.contextMenu {
            Button { withAnimation(.easeInOut(duration: 0.2)) { model.toggleFavorite(spot) } } label: {
                if model.isFavorite(spot) {
                    Label("Remove from Favorites", systemImage: "star.slash")
                } else {
                    Label("Add to Favorites", systemImage: "star")
                }
            }
        }
    }
}

extension View {
    func favoriteContextMenu(_ spot: Spot) -> some View { modifier(FavoriteContextMenu(spot: spot)) }
}
