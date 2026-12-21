import AppIntents
import Foundation

// Live Activity buttons. Declared in both targets so the widget can show them; as `LiveActivityIntent`s
// they run in the app's process, where `LineTimerIntentHandler` does the real work. The widget
// extension has a no-op `LineTimerIntentHandler` of its own.

struct FinishLineTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "I'm at the front"
    static let description = IntentDescription("Stops the line timer and logs your wait.")
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await LineTimerIntentHandler.finish()
        return .result()
    }
}

struct CancelLineTimerIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Cancel line timer"
    static let description = IntentDescription("Stops the line timer without logging.")
    static let isDiscoverable = false

    init() {}

    func perform() async throws -> some IntentResult {
        await LineTimerIntentHandler.cancel()
        return .result()
    }
}
