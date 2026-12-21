import SwiftUI
import Combine
import HokieQueueCore

@main
struct HokieQueueApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasBackgrounded = false

    init() {
        let bar = UITabBarAppearance()
        bar.configureWithOpaqueBackground()
        bar.backgroundColor = UIColor(red: 0x3D / 255, green: 0x0D / 255, blue: 0x22 / 255, alpha: 1)
        UITabBar.appearance().standardAppearance = bar
        UITabBar.appearance().scrollEdgeAppearance = bar

        // Fraunces for navigation titles (hall pages, Later today, About).
        let nav = UINavigationBar.appearance()
        if let large = UIFont(name: "FrauncesHQ-ExtraBold", size: 34) {
            nav.largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large), .foregroundColor: UIColor.white]
        }
        if let small = UIFont(name: "FrauncesHQ-SemiBold", size: 18) {
            nav.titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: small), .foregroundColor: UIColor.white]
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .preferredColorScheme(.dark)
                .tint(Theme.orange)
                .task { await model.onForeground() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                wasBackgrounded = true
                model.markBackgrounded()
            } else if phase == .active, wasBackgrounded {
                wasBackgrounded = false
                Task { await model.onForeground() }
            }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    private let timer = Timer.publish(every: 60, on: .main, in: .common).autoconnect()
    @State private var tab: Int = {
        #if DEBUG
        switch ProcessInfo.processInfo.environment["HQ_TAB"] {
        case "map": return 1
        case "later": return 2
        default: break
        }
        #endif
        return 0
    }()

    var body: some View {
        TabView(selection: $tab) {
            NowView().tabItem { Label("Now", systemImage: "clock") }.tag(0)
            MapTabView().tabItem { Label("Map", systemImage: "map") }.tag(1)
            LaterTodayView().tabItem { Label("Later today", systemImage: "calendar") }.tag(2)
        }
        .tint(Theme.orange)
        .onReceive(timer) { _ in if scenePhase == .active { model.tick() } }
        .sensoryFeedback(.success, trigger: model.timingsLogged)
    }
}

struct ScreenBackground<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ZStack { Theme.background.ignoresSafeArea(); content }
    }
}

struct OfflineLabel: View {
    let fetchedAt: Date
    let now: Date
    var body: some View {
        let ago = RelativeDateTimeFormatter().localizedString(for: fetchedAt, relativeTo: now)
        Text("Offline · updated \(ago)")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Theme.cream.opacity(0.85))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(.black.opacity(0.25)))
    }
}
