import SwiftUI
import SwiftData
import MapKit
import UniformTypeIdentifiers

/// The Map tab: every bird the person has seen, pinned where they saw it. Pins come in on their own (confirmed IDs
/// with a place, walk birds, birds found in the photo library) and by hand (press and hold anywhere, or +). A clear
/// glass search bar finds any bird they've seen; the map moves between devices and Apple Accounts as a .birdmap file.
/// Nothing here leaves the device unless the person shares the file themselves.
struct SightingsMapView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var ctx
    @Environment(\.openURL) private var openURL
    @Query(sort: \MapSighting.date, order: .reverse) private var pins: [MapSighting]
    @Query private var life: [LifeEntry]
    @Query(filter: #Predicate<Walk> { $0.end != nil }) private var walks: [Walk]
    @AppStorage("ba_map_look") private var look = MapLook.explore.rawValue
    @AppStorage("ba_map_routes") private var showRoutes = true
    @AppStorage("ba_map_hideLocationHint") private var hideLocationHint = false
    @AppStorage("ba_map_intro") private var introSeen = false

    // the map
    @State private var camera: MapCameraPosition = .region(SightingsMapView.usa)
    @State private var span = SightingsMapView.usa.span
    @State private var center = SightingsMapView.usa.center
    @State private var mapSize: CGSize = .zero
    @State private var placedCamera = false
    @State private var lastPinTap = Date.distantPast
    @State private var moved = MoveClock()                // when the map last moved (not drawn, so it costs nothing per frame)
    @State private var dropped: Set<UUID> = []           // just added: these drop in
    @Namespace private var mapScope                      // the compass sits with our buttons, not under the search bar

    // what's on top of it
    @State private var selected: MapSighting?
    @State private var stack: [MapSighting] = []         // pins on one spot: the card pages through them
    @State private var query = ""
    @FocusState private var searching: Bool
    @State private var focus: String?                    // a bird picked in search: only its pins
    @State private var placing: Placing?
    @State private var moving = false
    @State private var adding: AddTarget?
    @State private var editing: MapSighting?
    @State private var deleting: MapSighting?
    @State private var sharing = false
    @State private var importing = false
    @State private var preview: MapFile.Preview?
    @State private var showList = false
    @State private var toast: String?
    @State private var problem: String?
    @State private var askSettings = false

    static let usa = MKCoordinateRegion(center: .init(latitude: 39.5, longitude: -98.35), span: .init(latitudeDelta: 34, longitudeDelta: 46))

    enum Placing: Equatable {
        case new(slug: String?)
        case move(MapSighting)
        static func == (a: Placing, b: Placing) -> Bool {
            switch (a, b) {
            case let (.new(x), .new(y)): x == y
            case let (.move(x), .move(y)): x.id == y.id
            default: false
            }
        }
    }
    struct AddTarget: Identifiable { let id = UUID(); let coordinate: CLLocationCoordinate2D; var slug: String? }

    private var loc: Location { Location.shared }
    private var locationOn: Bool { loc.setting == .on && !loc.denied }
    private var mapLook: MapLook { MapLook(rawValue: look) ?? .explore }

    var body: some View {
        ZStack {
            map
            overlays
        }
        .mapScope(mapScope)
        .ignoresSafeArea(.keyboard)
        .background(Color.baBg)
        .onAppear {
            SightingsMap.syncWalks(ctx)
            if !placedCamera { placedCamera = true; placeCamera() }
            recluster()
        }
        .onChange(of: pinKey) { _, _ in recluster() }
        .onChange(of: focus) { _, _ in recluster() }
        .onChange(of: query) { _, q in
            if let f = focus, Catalog.shared[f]?.common != q { focus = nil }   // typing again: back to all your birds
            recluster()
        }
        .onChange(of: app.mapImport) { _, url in if let url { app.mapImport = nil; read(url) } }
        .task { if let url = app.mapImport { app.mapImport = nil; read(url) } }
        .sheet(item: $adding) { t in
            AddSightingSheet(coordinate: t.coordinate, slug: t.slug) { s in landed(s) }
        }
        .sheet(item: $editing) { s in AddSightingSheet(editing: s) { _ in recluster() } }
        .sheet(isPresented: $sharing) { MapShareSheet(all: pins, focus: focus) }
        .sheet(item: $preview) { p in MapImportSheet(preview: p) { added, message in imported(added, message) } }
        .sheet(isPresented: $showList) {
            MapListSheet { s in
                showList = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { select(s, fly: true) }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.birdMap, .geoJSON, .json]) { result in
            if case .success(let url) = result { read(url) }
        }
        .confirmationDialog("Delete this sighting?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete Sighting", role: .destructive) { if let s = deleting { delete(s) } }
        } message: { Text("It comes off your map. Your life list keeps the bird.") }
        .alert(problem ?? "", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} }
        .alert("Location is off for Bird Assist", isPresented: $askSettings) {
            Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { openURL(u) } }
            Button("Not Now", role: .cancel) {}
        } message: { Text("Turn on location in Settings to see where you are on the map. It never leaves your \(Device.name).") }
    }

    // MARK: the map

    private var map: some View {
        MapReader { proxy in
            Map(position: $camera, scope: mapScope) {
                if locationOn { UserAnnotation() }
                if showRoutes && focus == nil && query.isEmpty {
                    ForEach(walks) { w in
                        let route = w.route.map(\.coordinate)
                        if route.count > 1 {
                            MapPolyline(coordinates: route).stroke(Color.gold.opacity(0.5), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                        }
                    }
                }
                ForEach(clusters) { c in
                    if let s = c.single {
                        Annotation(s.species?.common ?? "", coordinate: c.coordinate, anchor: .bottom) {
                            MapPin(sighting: s, selected: selected?.id == s.id, dropIn: dropped.contains(s.id))
                                .onTapGesture { lastPinTap = .now; select(s) }
                        }
                        .annotationTitles(.hidden)
                    } else {
                        Annotation("", coordinate: c.coordinate, anchor: .center) {
                            ClusterPin(cluster: c).onTapGesture { lastPinTap = .now; open(c) }
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            .mapStyle(mapLook.style)
            .mapControls { MapCompass().mapControlVisibility(.hidden) }   // ours is with the buttons below
            .onMapCameraChange(frequency: .continuous) { _ in
                moved.at = .now
                if placing != nil && !moving { moving = true }
            }
            .onMapCameraChange(frequency: .onEnd) { c in
                span = c.region.span; center = c.region.center
                moving = false
                recluster()
            }
            .onTapGesture {
                // a tap on the map itself (not on a pin) puts the card and the keyboard away
                // a drag that ends as a "tap" isn't one: the map moved
                guard Date.now.timeIntervalSince(lastPinTap) > 0.35, Date.now.timeIntervalSince(moved.at) > 0.3 else { return }
                if searching { searching = false } else if selected != nil { deselect() }
            }
            .simultaneousGesture(
                LongPressGesture(minimumDuration: 0.45).sequenced(before: DragGesture(minimumDistance: 0)).onEnded { v in
                    guard placing == nil, case .second(true, let drag?) = v, let c = proxy.convert(drag.location, from: .local) else { return }
                    Haptics.heavy()
                    searching = false
                    adding = AddTarget(coordinate: c, slug: focus)
                }
            )
            .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0; recluster() }
            .ignoresSafeArea()
        }
    }

    // MARK: everything over the map

    private var overlays: some View {
        VStack(spacing: 10) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    searchBar
                    menu
                }
                if searching { suggestions.transition(.move(edge: .top).combined(with: .opacity)) }
                else if let toast { ToastPill(text: toast).transition(.move(edge: .top).combined(with: .opacity)) }
                else if showLocationHint && placing == nil { locationHint.transition(.move(edge: .top).combined(with: .opacity)) }
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16).padding(.top, 8)

            Spacer(minLength: 0)

            if placing != nil {
                placingBar.transition(.move(edge: .bottom).combined(with: .opacity))
            } else if cardShown {
                SightingCard(stack: stack.filter { !$0.isDeleted && $0.modelContext != nil }, selected: $selected, all: pins,
                             onSpecies: { if let sp = $0.species { app.species = sp } },
                             onEdit: { editing = $0 },
                             onMove: { s in deselect(); startPlacing(.move(s)) },
                             onDelete: { deleting = $0 },
                             onClose: { deselect() })
                    .frame(maxWidth: 520)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.bottom, 8)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else {
                bottomBar.transition(.opacity)
            }
        }
        .overlay { if placing != nil { PlacingTarget(moving: moving).transition(.scale.combined(with: .opacity)) } }
        .overlay { if pins.isEmpty && placing == nil && !searching && introSeen { emptyState.transition(.opacity) } }
        .overlay { if !introSeen { MapIntro { withAnimation(.spring(response: 0.45, dampingFraction: 0.85)) { introSeen = true } }.transition(.opacity) } }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: searching)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: selected?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: placing)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: toast)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: pins.isEmpty)
    }

    // MARK: search

    /// The clear glass search bar: only birds you've seen.
    private var searchBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk.opacity(0.75))
            TextField("", text: $query, prompt: Text("Search birds you’ve seen").foregroundStyle(Color.baInk.opacity(0.6)))
                .font(.system(size: 17)).foregroundStyle(Color.baInk)
                .focused($searching)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .onSubmit { if let first = matches.first { pick(first) } }
            if !query.isEmpty || focus != nil {
                Button { Haptics.tap(); clearSearch() } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 17)).foregroundStyle(Color.baInk.opacity(0.6))
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 50)
        .glassEffect(.clear.tint(.black.opacity(0.22)).interactive(), in: Capsule())
        .contentShape(Capsule())
        .onTapGesture { searching = true }
    }

    private var menu: some View {
        Menu {
            Picker("Map", selection: $look) {
                ForEach(MapLook.allCases) { l in Label(l.name, systemImage: l.symbol).tag(l.rawValue) }
            }
            Toggle(isOn: $showRoutes) { Label("Walk Routes", systemImage: "point.topleft.down.to.point.bottomright.curvepath") }
            Divider()
            Button { showList = true } label: { Label("All Sightings", systemImage: "list.bullet") }.disabled(pins.isEmpty)
            Button { Haptics.tap(); sharing = true } label: { Label("Export Map…", systemImage: "square.and.arrow.up") }.disabled(pins.isEmpty)
            Button { importing = true } label: { Label("Import Map…", systemImage: "square.and.arrow.down") }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 18, weight: .bold)).foregroundStyle(Color.baInk)
                .frame(width: 50, height: 50)
                .glassEffect(.clear.tint(.black.opacity(0.22)).interactive(), in: Circle())
        }
        .accessibilityLabel("Map options")
    }

    /// Birds you've seen: on your map or on your life list.
    private var seen: [SeenBird] {
        var count: [String: Int] = [:], last: [String: Date] = [:]
        for p in pins { count[p.slug, default: 0] += 1; if last[p.slug].map({ $0 < p.date }) ?? true { last[p.slug] = p.date } }
        let slugs = Set(life.map(\.slug)).union(count.keys)
        return slugs.compactMap { s in Catalog.shared[s].map { SeenBird(species: $0, count: count[s] ?? 0, last: last[s]) } }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.species.common < $1.species.common }
    }

    private var matches: [SeenBird] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return seen }
        return seen.filter { $0.species.common.localizedStandardContains(q) || $0.species.scientific.localizedStandardContains(q) }
            .sorted { a, b in   // names that start with what was typed first
                let x = a.species.common.lowercased().hasPrefix(q.lowercased()), y = b.species.common.lowercased().hasPrefix(q.lowercased())
                return x != y ? x : a.count > b.count
            }
    }

    private var suggestions: some View {
        let list = matches
        return VStack(alignment: .leading, spacing: 0) {
            if seen.isEmpty {
                SearchNote(symbol: "binoculars", title: "No birds yet", text: "Birds you identify or add show up here, ready to find on your map.")
            } else if list.isEmpty {
                SearchNote(symbol: "magnifyingglass", title: "Not one you’ve seen", text: "Search looks only at birds on your life list or your map.")
            } else {
                HStack {
                    Eyebrow(query.isEmpty ? "Your birds" : "\(list.count) match\(list.count == 1 ? "" : "es")")
                    Spacer()
                }
                .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 6)
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(list.prefix(60)) { row in
                            Button { pick(row) } label: { SeenRow(species: row.species, count: row.count, last: row.last, query: query) }
                                .buttonStyle(.pressable)
                        }
                    }
                    .padding(.bottom, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .frame(maxHeight: 330)
            }
        }
        .glassEffect(.regular.tint(.black.opacity(0.25)), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    private func pick(_ row: SeenBird) {
        Haptics.select()
        searching = false
        if row.count > 0 {
            query = row.species.common
            focus = row.species.slug
            deselect()
            fly(to: pins.filter { $0.slug == row.species.slug }.map(\.coordinate))
        } else {
            // on the life list but not on the map yet: straight to placing it
            query = ""; focus = nil
            startPlacing(.new(slug: row.species.slug))
        }
    }

    private func clearSearch() { query = ""; focus = nil; recluster() }

    // MARK: location

    private var showLocationHint: Bool { !locationOn && !hideLocationHint && introSeen }

    private var locationHint: some View {
        HStack(spacing: 12) {
            Image(systemName: "location.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.goldInk)
                .frame(width: 34, height: 34).background(LinearGradient.gold, in: Circle())
            Text(loc.denied ? "Location is off in Settings. Turn it on to see where you are."
                            : "See where you are, and pin birds right where you find them.")
                .font(.system(size: 14, weight: .medium)).foregroundStyle(Color.baInk).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(loc.denied ? "Settings" : "Turn On") { locate() }
                .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.goldInk)
                .padding(.horizontal, 12).padding(.vertical, 7).background(LinearGradient.gold, in: Capsule())
            Button { Haptics.tap(); hideLocationHint = true } label: {
                Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.baMuted).frame(width: 24, height: 24)
            }
            .accessibilityLabel("Dismiss")
        }
        .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 10)
        .glassEffect(.regular.tint(.black.opacity(0.25)), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func locate() {
        Haptics.tap()
        if loc.denied { askSettings = true; return }
        loc.turnOn { ok in
            if ok { withAnimation(.smooth(duration: 0.9)) { camera = .userLocation(fallback: camera) } }
            else if loc.denied { askSettings = true }
        }
    }

    // MARK: bottom

    private var bottomBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            if !pins.isEmpty {
                Button { Haptics.tap(); if focus != nil { fly(to: shown.map(\.coordinate)) } else { showList = true } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: focus == nil ? "mappin.and.ellipse" : "scope").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.gold)
                        Text(statsLine).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .padding(.horizontal, 14).frame(height: 44)
                    .glassEffect(.regular.tint(.black.opacity(0.2)).interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityHint(focus == nil ? "Shows every sighting" : "Shows them all on the map")
            }
            Spacer()
            VStack(spacing: 10) {
                MapCompass(scope: mapScope).mapControlVisibility(.automatic)   // only once the map is turned
                Button { locate() } label: {
                    Image(systemName: locationOn ? "location.fill" : "location").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.baInk)
                        .frame(width: 50, height: 50)
                        .glassEffect(.regular.tint(.black.opacity(0.2)).interactive(), in: Circle())
                }
                .accessibilityLabel("Show my location")
                Button { Haptics.firm(); deselect(); startPlacing(.new(slug: focus)) } label: {
                    Image(systemName: "plus").font(.system(size: 24, weight: .bold)).foregroundStyle(Color.goldInk)
                        .frame(width: 60, height: 60)
                        .background(LinearGradient.gold, in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
                        .shadow(color: .gold.opacity(0.35), radius: 14, y: 6)
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Add a sighting")
            }
        }
        .padding(.horizontal, 16).padding(.bottom, 12)
    }

    private var statsLine: String {
        if let f = focus, let sp = Catalog.shared[f] {
            let n = shown.count
            return "\(sp.common) · \(n) sighting\(n == 1 ? "" : "s")"
        }
        let n = pins.count, k = Set(pins.map(\.slug)).count
        return "\(n) sighting\(n == 1 ? "" : "s") · \(k) species"
    }

    // MARK: placing a sighting

    private var placingBar: some View {
        let name: String? = switch placing {
        case .new(let slug?): Catalog.shared[slug]?.common
        case .move(let s): s.species?.common
        default: nil
        }
        return VStack(spacing: 14) {
            VStack(spacing: 4) {
                Text(isMove ? "Move \(name ?? "sighting")" : name.map { "Place your \($0)" } ?? "Place your sighting")
                    .font(.serif(21)).foregroundStyle(Color.baInk).multilineTextAlignment(.center)
                Text(moving ? "Release to set the spot" : Places.shared.name(near: .init(lat: center.latitude, lon: center.longitude)) ?? "Move the map to set the spot")
                    .font(.system(size: 14)).foregroundStyle(Color.baMuted).contentTransition(.opacity)
            }
            HStack(spacing: 10) {
                Button("Cancel") { Haptics.tap(); placing = nil }
                    .buttonStyle(.glassCapsule).frame(maxWidth: 120)
                Button { locate() } label: { Image(systemName: "location.fill") }
                    .buttonStyle(.glassCapsule).frame(width: 64)
                    .accessibilityLabel("Go to my location")
                Button { place() } label: { Text(isMove ? "Move Here" : "Place Here") }
                    .buttonStyle(.gold)
                    .disabled(moving)
            }
        }
        .padding(18)
        .glassEffect(.regular.tint(.black.opacity(0.25)), in: RoundedRectangle(cornerRadius: 32, style: .continuous))
        .frame(maxWidth: 520)
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    private var isMove: Bool { if case .move = placing { return true }; return false }

    private func startPlacing(_ p: Placing) {
        searching = false
        withAnimation { placing = p }
        if case .move(let s) = p {
            withAnimation(.smooth(duration: 0.7)) {
                camera = .region(MKCoordinateRegion(center: s.coordinate, span: .init(latitudeDelta: min(span.latitudeDelta, 0.02), longitudeDelta: min(span.longitudeDelta, 0.02))))
            }
        }
    }

    private func place() {
        guard let p = placing else { return }
        switch p {
        case .new(let slug):
            Haptics.firm()
            adding = AddTarget(coordinate: center, slug: slug)
            placing = nil
        case .move(let s):
            s.coordinate = center
            try? ctx.save()
            Haptics.success()
            placing = nil
            dropped.insert(s.id)
            recluster()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { select(s) }
        }
    }

    // MARK: empty

    private var emptyState: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.gold.opacity(0.14)).frame(width: 92, height: 92)
                Image(systemName: "map.fill").font(.system(size: 36, weight: .semibold)).foregroundStyle(LinearGradient.gold)
            }
            Text("Your bird map").font(.serif(26)).foregroundStyle(Color.baInk)
            Text("Every bird you confirm with location on lands here, right where you saw it. Or press and hold anywhere on the map to add one.")
                .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 10) {
                Button { Haptics.firm(); startPlacing(.new(slug: nil)) } label: { Label("Add a Sighting", systemImage: "plus") }.buttonStyle(.gold)
                Button { importing = true } label: { Label("Import a Map", systemImage: "square.and.arrow.down") }.buttonStyle(.glassCapsule)
            }
            .padding(.top, 4)
        }
        .padding(24)
        .frame(maxWidth: 380)
        .glassEffect(.regular.tint(.black.opacity(0.3)), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
        .padding(.horizontal, 24)
    }

    // MARK: pins

    /// The pins drawn now: one bird picked in search, the birds matching what's typed, or all of them.
    private var shown: [MapSighting] {
        if let f = focus { return pins.filter { $0.slug == f } }
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return pins }
        let slugs = Set(matches.map(\.species.slug))
        return pins.filter { slugs.contains($0.slug) }
    }

    /// Changes whenever a pin is added, removed, moved or changed bird (never reads the photos: they stay on disk).
    private var pinKey: Int {
        var h = Hasher()
        for p in pins { h.combine(p.id); h.combine(p.lat); h.combine(p.lon); h.combine(p.slug) }
        return h.finalize()
    }

    /// Pins near each other on screen, as stacks. Worked out from the live query every time, so a pin deleted
    /// anywhere (the list, another sheet) is never drawn after it's gone.
    private var clusters: [PinCluster] { PinCluster.make(shown, span: span, size: mapSize) }

    /// After pins change: a card for a pin that's gone goes away.
    private func recluster() {
        stack.removeAll { $0.isDeleted || $0.modelContext == nil }
        if let s = selected, s.isDeleted || s.modelContext == nil || !pins.contains(where: { $0.id == s.id }) {
            if let next = stack.first { selected = next } else { deselect() }
        }
    }

    private var cardShown: Bool { selected.map { !$0.isDeleted && $0.modelContext != nil } ?? false }

    private func select(_ s: MapSighting, fly: Bool = false) {
        Haptics.select()
        searching = false
        stack = [s]
        selected = s
        let lat = fly ? min(span.latitudeDelta, 0.05) : span.latitudeDelta, lon = fly ? min(span.longitudeDelta, 0.05) : span.longitudeDelta
        // the pin a little above the middle, clear of the card
        withAnimation(.smooth(duration: 0.6)) {
            camera = .region(MKCoordinateRegion(center: .init(latitude: s.lat - lat * 0.16, longitude: s.lon), span: .init(latitudeDelta: lat, longitudeDelta: lon)))
        }
    }

    private func deselect() { selected = nil; stack = [] }

    private func open(_ c: PinCluster) {
        Haptics.tap()
        searching = false
        if c.stacked || span.latitudeDelta < 0.0008 {
            stack = c.members
            selected = c.members.first
        } else {
            deselect()
            fly(to: c.members.map(\.coordinate), minMeters: 200)
        }
    }

    private func fly(to coords: [CLLocationCoordinate2D], minMeters: Double = 1500) {
        guard let r = SightingsMap.rect(coords, minMeters: minMeters) else { return }
        withAnimation(.smooth(duration: 0.9)) { camera = .rect(r) }
    }

    /// First visit: all your pins, else around you, else the whole country.
    private func placeCamera() {
        if !pins.isEmpty, let r = SightingsMap.rect(pins.prefix(400).map(\.coordinate), minMeters: 3000) { camera = .rect(r); return }
        if let here = loc.here {
            camera = .region(MKCoordinateRegion(center: .init(latitude: here.lat, longitude: here.lon), latitudinalMeters: 8000, longitudinalMeters: 8000))
        }
    }

    private func landed(_ s: MapSighting) {
        dropped.insert(s.id)
        if focus != nil && focus != s.slug { clearSearch() }
        recluster()
        Haptics.success()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { select(s) }
    }

    private func delete(_ s: MapSighting) {
        Haptics.firm()
        stack.removeAll { $0.id == s.id }
        if selected?.id == s.id { selected = stack.first }
        if stack.isEmpty { deselect() }
        dropped.remove(s.id)
        SightingsMap.remove(s, in: ctx)
        deleting = nil
        show("Sighting deleted")
    }

    // MARK: import

    private func read(_ url: URL) {
        let ok = url.startAccessingSecurityScopedResource()
        defer { if ok { url.stopAccessingSecurityScopedResource() } }
        do {
            let p = try MapFile.read(Data(contentsOf: url), against: pins)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { preview = p }   // after the file picker has gone
        } catch {
            problem = (error as? LocalizedError)?.errorDescription ?? "That file couldn’t be opened."
        }
    }

    private func imported(_ added: [MapSighting], _ message: String) {
        preview = nil
        for a in added { dropped.insert(a.id) }
        clearSearch()
        recluster()
        if !added.isEmpty { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { fly(to: added.map(\.coordinate)) } }
        show(message)
    }

    private func show(_ message: String) {
        toast = message
        let now = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { if toast == now { toast = nil } }
    }
}

/// The last time the map moved. A class, so updating it while the map pans doesn't redraw the screen.
final class MoveClock { var at = Date.distantPast }

/// A bird you've seen, for search: how many times it is on the map and when it was last seen there.
struct SeenBird: Identifiable {
    let species: Species
    let count: Int
    let last: Date?
    var id: String { species.slug }
}

/// Map, Satellite or Hybrid, kept between visits.
enum MapLook: String, CaseIterable, Identifiable {
    case explore, satellite, hybrid
    var id: String { rawValue }
    var name: String { switch self { case .explore: "Explore"; case .satellite: "Satellite"; case .hybrid: "Hybrid" } }
    var symbol: String { switch self { case .explore: "map"; case .satellite: "globe.americas"; case .hybrid: "square.2.layers.3d" } }
    var style: MapStyle {
        let places = PointOfInterestCategories.including([.park, .nationalPark, .beach, .campground, .zoo])
        return switch self {
        case .explore: .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: places)
        case .satellite: .imagery(elevation: .realistic)
        case .hybrid: .hybrid(elevation: .realistic, pointsOfInterest: places)
        }
    }
}
