import SwiftUI
import WidgetKit

@main
struct HokieQueueWidgetsBundle: WidgetBundle {
    var body: some Widget {
        WaitsWidget()
        LineTimerLiveActivity()
    }
}

/// In the extension the Live Activity buttons do nothing: as `LiveActivityIntent`s they are performed in
/// the app's process, which has the real `LineTimerIntentHandler` (App/LineTimerController.swift).
enum LineTimerIntentHandler {
    static func finish() async {}
    static func cancel() async {}
}
