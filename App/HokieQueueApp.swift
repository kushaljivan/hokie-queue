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

    var body: some View {
        TabView {
            NowTab().tabItem { Label("Now", systemImage: "clock") }
            MapTab().tabItem { Label("Map", systemImage: "map") }
            LaterTab().tabItem { Label("Later today", systemImage: "calendar") }
        }
        .tint(Theme.orange)
        .onReceive(timer) { _ in if scenePhase == .active { model.tick() } }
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

struct NowTab: View {
    @Environment(AppModel.self) private var model
    @State private var showAbout = false

    var body: some View {
        NavigationStack {
            ScreenBackground {
                if let snap = model.snapshot {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            if model.isOffline { OfflineLabel(fetchedAt: snap.fetchedAt, now: model.now) }
                            ForEach(snap.spots) { spot in
                                Text(spot.name).foregroundStyle(Theme.cream)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                    }
                } else if model.isLoading {
                    ProgressView().tint(Theme.cream)
                } else {
                    VStack(spacing: 12) {
                        Text("Can't load wait times").font(.headline).foregroundStyle(Theme.cream)
                        Text("Check your connection and try again.")
                            .font(.subheadline).foregroundStyle(Theme.cream.opacity(0.7))
                        Button("Retry") { Task { await model.onForeground() } }
                            .buttonStyle(.borderedProminent).tint(Theme.orange)
                    }
                    .padding()
                }
            }
            .navigationTitle("Now")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showAbout = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("About")
                }
            }
            .sheet(isPresented: $showAbout) { AboutView() }
        }
    }
}

struct MapTab: View {
    var body: some View {
        NavigationStack {
            ScreenBackground { Text("Map coming soon").foregroundStyle(Theme.cream) }
                .navigationTitle("Map")
        }
    }
}

struct LaterTab: View {
    var body: some View {
        NavigationStack {
            ScreenBackground { Text("Later today coming soon").foregroundStyle(Theme.cream) }
                .navigationTitle("Later today")
        }
    }
}
