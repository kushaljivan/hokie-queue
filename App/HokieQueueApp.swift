import SwiftUI
import Combine
import HokieQueueCore

@main
struct HokieQueueApp: App {
    @State private var model = AppModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var wasBackgrounded = false
    @State private var showSplash = true
    @State private var showApp = false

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
            ZStack {
                // The app is mounted once the logo starts shrinking, so the floating tab bar
                // never shows through the splash.
                if showApp {
                    RootView()
                        .environment(model)
                        .transition(.opacity)
                }
                if showSplash {
                    LaunchSplash(isReady: model.snapshot != nil,
                                 onShrink: { withAnimation(.easeOut(duration: 0.3)) { showApp = true } },
                                 onFinished: { showSplash = false })
                        .zIndex(1)
                }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.orange)
            .task { await model.onForeground() }
            // A widget / Live Activity tap can arrive while the splash is still up (RootView not mounted yet).
            .onOpenURL { url in
                if !showApp, let id = DeepLink.spotId(from: url) { model.openSpotRequest = id }
            }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            // Location only while the app is open: start when active, stop when backgrounded.
            if phase == .active { model.location.start() } else if phase == .background { model.location.stop() }
            if phase == .background {
                wasBackgrounded = true
                model.markBackgrounded()
            } else if phase == .active {
                model.refreshTimer()   // a Live Activity button may have finished/cancelled it
                if wasBackgrounded {
                    wasBackgrounded = false
                    Task { await model.onForeground() }
                }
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
        #if DEBUG
        if let page = ProcessInfo.processInfo.environment["HQ_WIDGET_GALLERY"] {
            WidgetGalleryView(page: Int(page) ?? 1)
        } else {
            tabs
        }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            NowView().tabItem { Label("Now", systemImage: "clock") }.tag(0)
            MapTabView().tabItem { Label("Map", systemImage: "map") }.tag(1)
            LaterTodayView().tabItem { Label("Later today", systemImage: "calendar") }.tag(2)
        }
        .tint(Theme.orange)
        .onReceive(timer) { _ in if scenePhase == .active { model.tick() } }
        .sensoryFeedback(.success, trigger: model.timingsLogged)
        .onOpenURL(perform: open)
        #if DEBUG
        .task {
            // HQ_DEEPLINK=hokiequeue://spot/<id>: same path as a widget tap (screenshots / checks).
            if let s = ProcessInfo.processInfo.environment["HQ_DEEPLINK"], let url = URL(string: s) { open(url) }
        }
        #endif
    }

    /// hokiequeue://spot/<id> from a widget or the Live Activity: Now tab, then that spot.
    private func open(_ url: URL) {
        guard let id = DeepLink.spotId(from: url) else { return }
        tab = 0
        model.openSpotRequest = id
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
