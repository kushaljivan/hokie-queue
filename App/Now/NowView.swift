import SwiftUI
import HokieQueueCore

// HokieQueueCore.Category collides with another module's Category inside @State macros.
typealias SpotCategory = HokieQueueCore.Category

struct NowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var chip: SpotCategory = .dining
    @State private var path: [Spot] = []
    @State private var showAbout = false
    @State private var feedbackCard: LastView?

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Eastern.timeZone
        f.dateFormat = "EEEE · h:mm a"
        return f
    }()

    /// Open before closed; with a location, each group is nearest first (spots without coordinates keep
    /// their order, after the rest) and each card gets a walk caption.
    static func sorted(_ spots: [Spot], engine: EstimateEngine, now: Date,
                       location: GeoPoint? = nil, all: [Spot] = []) -> [(Spot, CardInfo)] {
        if let location {
            let open = Set(spots.filter { !CardInfo.make($0, engine: engine, now: now).isClosed }.map(\.id))
            return Nearby.sortedOpenFirst(spots, from: location, spots: all) { open.contains($0.id) }.map { spot in
                var info = CardInfo.make(spot, engine: engine, now: now)
                info.walk = Nearby.distance(from: location, to: spot, spots: all).flatMap(Nearby.walkCaption(meters:))
                return (spot, info)
            }
        }
        let items = spots.map { ($0, CardInfo.make($0, engine: engine, now: now)) }
        return items.filter { !$0.1.isClosed } + items.filter { $0.1.isClosed }   // stable partition
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScreenBackground {
                if let snap = model.snapshot, let engine = model.engine {
                    content(snap, engine)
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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Spot.self) { spot in
                if spot.isHall {
                    HallView(hall: spot, onSelect: select)
                } else {
                    SpotDetailView(spot: spot)
                }
            }
            .sheet(isPresented: $showAbout) { AboutView() }
            #if DEBUG
            .task(id: model.snapshot != nil) { applyDebugLaunchOverrides() }
            #endif
            .onChange(of: model.openSpotRequest, initial: true) { openRequestedSpot() }
            .onChange(of: model.snapshot != nil) { openRequestedSpot() }
        }
    }

    /// A widget / Live Activity link asked for a spot: open it the way HQ_SPOT does (replace the path).
    private func openRequestedSpot() {
        guard let id = model.openSpotRequest, let spot = model.spot(id: id) else { return }
        model.openSpotRequest = nil
        path = []
        select(spot)
    }

    #if DEBUG
    /// Screenshot helpers: HQ_CHIP=gym|nightlife, HQ_HALL=<spot id>.
    private func applyDebugLaunchOverrides() {
        let env = ProcessInfo.processInfo.environment
        switch env["HQ_CHIP"] {
        case "gym": chip = .gym
        case "nightlife": chip = .nightlife
        default: break
        }
        if let id = env["HQ_HALL"], path.isEmpty, let hall = model.snapshot?.spots.first(where: { $0.id == id }) {
            path = [hall]
        }
        if let id = env["HQ_SPOT"], path.isEmpty, let spot = model.snapshot?.spots.first(where: { $0.id == id }) {
            path = [spot]
        }
    }
    #endif

    private func select(_ spot: Spot) {
        if !spot.isHall { model.recordView(of: spot) }
        path.append(spot)
    }

    private func content(_ snap: Snapshot, _ engine: EstimateEngine) -> some View {
        let top = snap.spots.filter { $0.active && $0.parentId == nil }
        let hasNightlife = top.contains { $0.category == .nightlife }
        let selected = (chip == .nightlife && !hasNightlife) ? SpotCategory.dining : chip
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header(snap, hasNightlife: hasNightlife, selected: selected)
                promptCard
                favoritesSection(engine)
                switch selected {
                case .dining:
                    section("Grab & go", top.filter { $0.category == .dining && ($0.isHall || $0.display == .minutes) }, engine)
                    section("All-you-can-eat", top.filter { $0.category == .dining && !$0.isHall && $0.display == .busyness }, engine)
                case .gym:
                    section("Gyms · live", top.filter { $0.category == .gym }, engine)
                case .nightlife:
                    section("Main St tonight", top.filter { $0.category == .nightlife }, engine)
                }
                if model.showLocationOffHint {
                    LocationOffHint().transition(.opacity)
                }
            }
            .padding(.horizontal, 16)
            .animation(.easeInOut(duration: 0.25), value: model.prompt)
        }
        .contentMargins(.bottom, Theme.tabBarClearance, for: .scrollContent)
        .safeAreaInset(edge: .top, spacing: 0) {
            TimerBanner { spot in path.append(spot) }
                .animation(.easeInOut(duration: 0.25), value: model.activeTimer)
        }
        #if DEBUG
        .defaultScrollAnchor(ProcessInfo.processInfo.environment["HQ_SCROLL_BOTTOM"] == "1" ? .bottom : .top)
        #endif
        .refreshable { await model.onForeground() }
        // Feedback waits its turn: it is marked prompted only when its card is actually shown.
        .onChange(of: model.prompt == .feedback ? model.pendingFeedback : nil, initial: true) { _, new in
            if let new, feedbackCard == nil {
                withAnimation { feedbackCard = new }
                model.markFeedbackShown(new)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // An ignored card goes away when the app leaves; it was marked prompted, so it won't return.
            if phase == .background { feedbackCard = nil }
        }
    }

    /// Exactly one prompt card (PromptPicker). A feedback card already on screen stays until it is answered
    /// or dismissed, so its "Thanks!" can finish.
    @ViewBuilder
    private var promptCard: some View {
        if let fb = feedbackCard {
            FeedbackCard(
                feedback: fb,
                hallName: model.hallName(forSpot: fb.spotId),
                onAnswer: { a in Task { await model.answerFeedback(a) } },
                onFinished: { withAnimation(.easeInOut(duration: 0.3)) { feedbackCard = nil } })
                .transition(.opacity.combined(with: .move(edge: .top)))
        } else {
            switch model.prompt {
            case .locationPermission?:
                LocationPermissionCard().transition(.opacity)
            case .shortcut?:
                if let s = model.shortcut { NearbyShortcutCard(shortcut: s, onOpen: select) }
            case .feedback?, nil:
                EmptyView()
            }
        }
    }

    private func header(_ snap: Snapshot, hasNightlife: Bool, selected: SpotCategory) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.timeFormatter.string(from: model.now).uppercased())
                        .font(.system(size: 12, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Theme.cream.opacity(0.75))
                    Text("Hokie Queue")
                        .font(Theme.display(32, relativeTo: .largeTitle))
                        .foregroundStyle(.white)
                }
                Spacer()
                Button { showAbout = true } label: {
                    Image(systemName: "info.circle").font(.system(size: 20))
                        .foregroundStyle(Theme.cream.opacity(0.85))
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("About")
            }
            .padding(.top, 8)
            if model.isOffline { OfflineLabel(fetchedAt: snap.fetchedAt, now: model.now).padding(.top, 4) }
            HStack(spacing: 6) {
                chipButton("Dining", .dining, selected)
                chipButton("Gyms", .gym, selected)
                if hasNightlife { chipButton("Nightlife", .nightlife, selected) }
            }
            .padding(.top, 12).padding(.bottom, 4)
        }
    }

    private func chipButton(_ title: String, _ cat: SpotCategory, _ selected: SpotCategory) -> some View {
        Button { chip = cat } label: {
            Text(title)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 14).padding(.vertical, 7)
                .background(Capsule().fill(selected == cat ? Theme.orange : Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected == cat ? .isSelected : [])
    }

    @ViewBuilder
    private func section(_ title: String, _ spots: [Spot], _ engine: EstimateEngine) -> some View {
        if !spots.isEmpty {
            Text(title.uppercased())
                .font(.system(size: 11.5, weight: .bold)).tracking(0.7)
                .foregroundStyle(Theme.cream.opacity(0.8))
                .padding(.horizontal, 4).padding(.top, 16).padding(.bottom, 7)
            VStack(spacing: 8) {
                ForEach(Self.sorted(spots, engine: engine, now: model.now, location: model.userLocation,
                                    all: model.snapshot?.spots ?? []), id: \.0.id) { spot, info in
                    Button { select(spot) } label: { SpotCard(info: info) }
                        .buttonStyle(.plain)
                        .favoriteContextMenu(spot)
                }
            }
        }
    }

    /// Favorites across all categories, in the user's order (venues show their hall as context).
    @ViewBuilder
    private func favoritesSection(_ engine: EstimateEngine) -> some View {
        let favorites = model.favoriteSpots
        if !favorites.isEmpty {
            Text("FAVORITES")
                .font(.system(size: 11.5, weight: .bold)).tracking(0.7)
                .foregroundStyle(Theme.cream.opacity(0.8))
                .padding(.horizontal, 4).padding(.top, 16).padding(.bottom, 7)
            VStack(spacing: 8) {
                ForEach(favorites) { spot in
                    Button { select(spot) } label: { SpotCard(info: favoriteInfo(spot, engine)) }
                        .buttonStyle(.plain)
                        .favoriteContextMenu(spot)
                }
            }
        }
    }

    private func favoriteInfo(_ spot: Spot, _ engine: EstimateEngine) -> CardInfo {
        var info = CardInfo.make(spot, engine: engine, now: model.now)
        if let hall = model.hallName(forSpot: spot.id) { info.subtitle = hall }
        info.walk = model.walkCaption(for: spot)
        return info
    }
}

#if DEBUG
extension AppModel {
    /// Model backed by `Snapshot.preview` at its Tuesday-lunchtime moment.
    static var preview: AppModel {
        let m = AppModel()
        m.snapshot = .preview
        m.engine = EstimateEngine(snapshot: .preview)
        m.now = Snapshot.previewNow
        return m
    }
}

#Preview("Now") {
    NowView().environment(AppModel.preview).preferredColorScheme(.dark)
}
#endif
