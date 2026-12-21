import SwiftUI
import HokieQueueCore

/// A Now card that can be dragged (long-press, then move) onto another card of the same section to take its
/// place. Cards from other sections are rejected (the payload names its section). VoiceOver gets
/// "Move up" / "Move down" actions that go through the same `onMove`.
struct ReorderableCard<Content: View>: View {
    @Environment(AppModel.self) private var model
    let section: SectionKey
    let id: String
    /// Ids of the section as shown, used to reject foreign drops.
    let order: [String]
    /// Reorders the section: receives a transform of its visible ids.
    let onMove: (([String]) -> [String]) -> Void
    @ViewBuilder let content: Content

    @State private var hovering = false
    @State private var drops = 0

    /// Hovered by a card this one accepts (never by a card from another section).
    private var targeted: Bool {
        hovering && SectionOrder.acceptedId(model.draggingPayload, section: section, target: id, order: order) != nil
    }

    var body: some View {
        let payload = SectionOrder.payload(section: section, id: id)
        return content
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.orange, lineWidth: 2)
                    .opacity(targeted ? 1 : 0)
            }
            .scaleEffect(targeted ? 1.02 : 1)
            .animation(.snappy(duration: 0.2), value: targeted)
            // onDrag (not .draggable) so the payload is known when the drag starts.
            .onDrag {
                model.draggingPayload = payload
                return NSItemProvider(object: payload as NSString)
            }
            .dropDestination(for: String.self) { items, _ in
                model.draggingPayload = nil
                guard let moved = SectionOrder.acceptedId(items.first, section: section, target: id, order: order)
                else { return false }
                withAnimation(.snappy) { onMove { SectionOrder.moving(moved, onto: id, in: $0) } }
                drops += 1
                return true
            } isTargeted: { hovering = $0 }
            .sensoryFeedback(.impact(weight: .light), trigger: drops)
            .accessibilityAction(named: "Move up") {
                withAnimation(.snappy) { onMove { SectionOrder.movingUp(id, in: $0) } }
            }
            .accessibilityAction(named: "Move down") {
                withAnimation(.snappy) { onMove { SectionOrder.movingDown(id, in: $0) } }
            }
    }
}
