import SwiftUI
import SwiftData
import MapKit

/// The walk sheet: the start screen, a 3-2-1 countdown, the live walk, then its trip card, in one native sheet.
/// Drag it down during a walk and the walk carries on in the bar above the tab bar.
struct WalkSheet: View {
    @Environment(\.dismiss) private var dismiss
    private var tracker: WalkTracker { .shared }
    @State private var countdown = false
    @State private var ended: Walk?

    var body: some View {
        ZStack {
            Color.baBg.ignoresSafeArea()
            if let ended {
                WalkSummaryView(walk: ended, celebrate: true) { dismiss() }
                    .transition(.asymmetric(insertion: .scale(scale: 0.92).combined(with: .opacity), removal: .opacity))
            } else if tracker.active {
                WalkLiveView { w in withAnimation(.spring(response: 0.55, dampingFraction: 0.86)) { ended = w } }
                    .transition(.asymmetric(insertion: .scale(scale: 1.06).combined(with: .opacity), removal: .scale(scale: 0.94).combined(with: .opacity)))
            } else if countdown {
                CountdownView {
                    tracker.start()
                    withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { countdown = false }
                }
                .transition(.opacity)
            } else {
                WalkStartView { withAnimation(.easeInOut(duration: 0.3)) { countdown = true } }
                    .transition(.opacity)
            }
        }
        .presentationDetents([.large])
        .presentationSizing(.page)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .interactiveDismissDisabled(countdown)
    }
}

// MARK: start

struct WalkStartView: View {
    let onStart: () -> Void
    @Environment(AppModel.self) private var app
    @State private var pro: Pro.Reason?
    @Query private var life: [LifeEntry]
    @Query(filter: #Predicate<Walk> { $0.end != nil }) private var walks: [Walk]
    private var loc: Location { .shared }
    private var month: Int { Calendar.current.component(.month, from: .now) }

    private var nearby: [Species] {
        guard let h = loc.here, let idx = RangeFilter.shared.common(lat: h.lat, lon: h.lon, month: month, n: 30) else { return Array(Catalog.shared.byCommonness.prefix(30)) }
        return Catalog.mallardNotFirst(idx.map { Catalog.shared.species[$0] })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).hour().minute()))
                    Text("Bird walk").font(.serif(36)).foregroundStyle(Color.baInk)
                    Text("Every bird you identify on the walk is kept together, with your route, time and distance. At the end you get a trip card to keep or share.")
                        .font(.system(size: 15)).foregroundStyle(Color.baMuted).fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 28)

                WalkPreviewArt(birds: Array(nearby.prefix(4)))
                    .frame(height: 220)

                VStack(spacing: 0) {
                    feature("point.topleft.down.to.point.bottomright.curvepath.fill", "Your route, in the background", loc.here != nil || loc.setting == nil ? Device.name == "iPhone" ? "Drawn as you walk, even with your phone in your pocket." : "Drawn as you walk, with every bird where you found it." : "Turn on location in Settings to record it.")
                    Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 58)
                    if Device.name == "iPhone" {   // Live Activities are iPhone only
                        feature("lock.iphone", "On your Lock Screen", "Time and species count, live, with a camera button.")
                    } else {
                        feature("binoculars.fill", "Photo ID and Sound ID on the way", "Every bird you identify joins the walk, with where you saw it.")
                    }
                    Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 58)
                    feature("square.and.arrow.up", "A trip card at the end", "Your birds, your route and your stats, ready to share.")
                }
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                if loc.here != nil {
                    let seen = Set(life.map(\.slug)), missing = nearby.filter { !seen.contains($0.slug) }.count
                    HStack(spacing: 10) {
                        Image(systemName: "mappin.and.ellipse").foregroundStyle(Color.gold)
                        Text(missing == 0 ? "You’ve found all 30 most-seen birds near \(placeShort) this month."
                             : "\(missing) of the 30 most-seen birds near \(placeShort) this month aren’t on your list yet.")
                            .font(.system(size: 14)).foregroundStyle(Color.baInk).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(14)
                    .background(Color.gold.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }

                if !walks.isEmpty {
                    Button { Haptics.tap(); app.showWalk = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.showWalks = true } } label: {
                        HStack {
                            Image(systemName: "folder.fill").foregroundStyle(Color.gold)
                            Text("Your walks").foregroundStyle(Color.baInk)
                            Spacer()
                            Text("\(walks.count)").foregroundStyle(Color.baMuted)
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted)
                        }
                        .font(.system(size: 16, weight: .semibold))
                        .padding(16)
                        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 170)
            .readable(640)
        }
        .scrollIndicators(.hidden)
        .safeAreaInset(edge: .bottom) {
            let left = Pro.shared.walksLeft(kept: walks.count)
            VStack(spacing: 10) {
                if !Pro.shared.isPro {
                    Button { Haptics.tap(); pro = .walks } label: {
                        Text(left == 0 ? "Your \(Pro.freeWalks) free walks are used. Get Pro for every walk."
                             : "\(left) of \(Pro.freeWalks) free walks left")
                            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                    }
                }
                Button {
                    if Pro.shared.canStartWalk(kept: walks.count) { Haptics.firm(); onStart() } else { Haptics.tap(); pro = .walks }
                } label: { Label("Start walk", systemImage: "figure.walk") }
                    .buttonStyle(.gold)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 20).padding(.bottom, 8).padding(.top, 12)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.baBg.opacity(0), .baBg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)))
        }
        .sheet(item: $pro) { reason in ProView(reason: reason) { if Pro.shared.isPro { onStart() } } }
    }

    private var placeShort: String { loc.placeName?.replacingOccurrences(of: "near ", with: "").components(separatedBy: ",").first ?? "you" }

    private func feature(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.gold)
                .frame(width: 30)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
                Text(detail).font(.system(size: 13)).foregroundStyle(Color.baMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 13)
    }
}

/// The start screen's picture: a path drawing itself across a dark card, with local birds popping up along it.
struct WalkPreviewArt: View {
    let birds: [Species]
    @State private var drawn: CGFloat = 0
    @State private var shown = 0
    private let stops: [CGPoint] = [.init(x: 0.2, y: 0.62), .init(x: 0.42, y: 0.36), .init(x: 0.66, y: 0.58), .init(x: 0.85, y: 0.3)]

    var body: some View {
        GeometryReader { g in
            ZStack {
                RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.baSurface)
                AreaMap(center: AreaMap.here(), meters: 1600)          // the map where you are (or a sample park)
                Color.black.opacity(0.28)                               // dimmed so the gold route and birds stand out
                RadialGradient(colors: [.gold.opacity(0.16), .clear], center: .init(x: 0.7, y: 0.2), startRadius: 0, endRadius: g.size.width * 0.7)
                artPath(g.size).trim(from: 0, to: drawn)
                    .stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .shadow(color: .gold.opacity(0.55), radius: 8)
                ForEach(Array(birds.prefix(stops.count).enumerated()), id: \.offset) { i, sp in
                    BirdImage(path: sp.thumb).frame(width: 46, height: 46).clipShape(Circle())
                        .overlay(Circle().strokeBorder(Color.gold, lineWidth: 2))
                        .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
                        .scaleEffect(shown > i ? 1 : 0.2).opacity(shown > i ? 1 : 0)
                        .position(x: stops[i].x * g.size.width, y: stops[i].y * g.size.height - 30)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        }
        .task {
            withAnimation(.timingCurve(0.45, 0, 0.25, 1, duration: 2.2)) { drawn = 1 }
            for i in 0..<min(stops.count, birds.count) {
                try? await Task.sleep(for: .milliseconds(i == 0 ? 380 : 470))
                withAnimation(.spring(response: 0.42, dampingFraction: 0.55)) { shown = i + 1 }
                Haptics.tap()
            }
        }
    }

    private func artPath(_ s: CGSize) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0.06 * s.width, y: 0.8 * s.height))
        var prev = CGPoint(x: 0.06, y: 0.8)
        for q in stops + [CGPoint(x: 0.97, y: 0.42)] {
            p.addCurve(to: CGPoint(x: q.x * s.width, y: q.y * s.height),
                       control1: CGPoint(x: (prev.x + (q.x - prev.x) * 0.5) * s.width, y: prev.y * s.height),
                       control2: CGPoint(x: (prev.x + (q.x - prev.x) * 0.5) * s.width, y: q.y * s.height))
            prev = q
        }
        return p
    }

    private func grid(_ s: CGSize) -> Path {
        var p = Path()
        stride(from: 0, through: s.width, by: 28).forEach { x in p.move(to: .init(x: x, y: 0)); p.addLine(to: .init(x: x, y: s.height)) }
        stride(from: 0, through: s.height, by: 28).forEach { y in p.move(to: .init(x: 0, y: y)); p.addLine(to: .init(x: s.width, y: y)) }
        return p
    }
}

// MARK: countdown

/// 3, 2, 1: a firm tap on each, a gold ring closing, then the walk starts. Tap to skip.
struct CountdownView: View {
    let onGo: () -> Void
    @State private var n = 3
    @State private var ring: CGFloat = 0
    @State private var done = false

    var body: some View {
        ZStack {
            Color.baBg
            RadialGradient(colors: [.gold.opacity(0.18), .clear], center: .center, startRadius: 0, endRadius: 260)
            Circle().stroke(Color.white.opacity(0.08), lineWidth: 8).frame(width: 230, height: 230)
            Circle().trim(from: 0, to: ring).stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                .rotationEffect(.degrees(-90)).frame(width: 230, height: 230)
                .shadow(color: .gold.opacity(0.6), radius: 14)
            Text(n > 0 ? "\(n)" : "Go")
                .font(.system(size: n > 0 ? 120 : 84, weight: .bold, design: .serif))
                .foregroundStyle(Color.baInk)
                .id(n)
                .transition(.asymmetric(insertion: .scale(scale: 1.7).combined(with: .opacity), removal: .scale(scale: 0.5).combined(with: .opacity)))
            VStack {
                Spacer()
                Text("Starting your walk").font(.system(size: 15, weight: .medium)).foregroundStyle(Color.baMuted).padding(.bottom, 60)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .task {
            Haptics.heavy()
            for k in [3, 2, 1] {
                withAnimation(.spring(response: 0.38, dampingFraction: 0.62)) { n = k }
                withAnimation(.linear(duration: 0.8)) { ring = CGFloat(4 - k) / 3 }
                if k != 3 { Haptics.heavy() }
                try? await Task.sleep(for: .milliseconds(800))
                if done { return }
            }
            withAnimation(.spring(response: 0.35, dampingFraction: 0.6)) { n = 0 }
            Haptics.success()
            try? await Task.sleep(for: .milliseconds(550))
            finish()
        }
    }

    private func finish() { guard !done else { return }; done = true; onGo() }
}

// MARK: live

struct WalkLiveView: View {
    let onEnded: (Walk) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    private var tracker: WalkTracker { .shared }
    @State private var species: Species?
    @State private var pro: Pro.Reason?
    @State private var hidden: UUID?           // the bird just added, held back for a moment so it can arrive on screen
    @State private var banner: WalkSighting?
    @State private var confirmEmpty = false

    var body: some View {
        if let w = tracker.walk {
            GeometryReader { g in
                if g.size.width >= 900 {   // iPad and Mac: the map large on the left, the numbers and the birds beside it
                    HStack(alignment: .top, spacing: 24) {
                        VStack(alignment: .leading, spacing: 18) {
                            header(w)
                            WalkMap(walk: w).frame(maxHeight: .infinity)
                        }
                        .padding(.top, 22).padding(.bottom, 100)
                        .frame(width: (g.size.width - 72) * 0.56)
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                stats(w)
                                actions
                                feed(w)
                            }
                            .padding(.top, 22).padding(.bottom, 120)
                        }
                        .scrollIndicators(.hidden)
                    }
                    .padding(.horizontal, 24)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            header(w)
                            WalkMap(walk: w).frame(height: g.size.width >= Wide.two ? 420 : 300)
                            stats(w)
                            actions
                            feed(w)
                        }
                        .padding(.horizontal, 16).padding(.top, 22).padding(.bottom, 120)
                        .readable(760)
                    }
                    .scrollIndicators(.hidden)
                }
            }
            .overlay(alignment: .top) { if let banner { arrival(banner).transition(.move(edge: .top).combined(with: .opacity)) } }
            .safeAreaInset(edge: .bottom) {
                HoldToEnd { endTapped(w) }
                    .frame(maxWidth: 480)
                    .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
                    .frame(maxWidth: .infinity)
                    .background(LinearGradient(colors: [.baBg.opacity(0), .baBg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)))
            }
            .sheet(item: $species) { SpeciesSheet(species: $0) }
            .sheet(item: $pro) { ProView(reason: $0) }
            .confirmationDialog("No birds on this walk yet", isPresented: $confirmEmpty, titleVisibility: .visible) {
                Button("Save walk") { Haptics.tap(); if let e = tracker.end() { onEnded(e) } }
                Button("Discard walk", role: .destructive) { Haptics.tap(); tracker.end(discard: true); dismiss() }
                Button("Keep walking", role: .cancel) {}
            } message: { Text("Save it with its route and time, or throw it away.") }
            .onAppear { arrive() }
            .animation(.spring(response: 0.5, dampingFraction: 0.78), value: hidden)
            .animation(.spring(response: 0.45, dampingFraction: 0.8), value: banner)
        }
    }

    private func header(_ w: Walk) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                LiveDot()
                Eyebrow("Walking" + (w.place.map { " · \($0.components(separatedBy: ",").first!)" } ?? ""))
            }
            Text(w.title).font(.serif(32)).foregroundStyle(Color.baInk)
        }
    }

    private func stats(_ w: Walk) -> some View {
        HStack(spacing: 10) {
            stat(label: "Time") {
                Text(timerInterval: w.start...Date.distantFuture, countsDown: false).monospacedDigit()
            }
            stat(label: w.species.count == 1 ? "Species" : "Species") {
                Text("\(visibleSpecies(w))").contentTransition(.numericText()).monospacedDigit()
            }
            stat(label: "Miles") {
                Text(WalkFormat.miles(tracker.meters)).contentTransition(.numericText()).monospacedDigit()
            }
        }
        .animation(.snappy, value: tracker.meters)
    }

    private func visibleSpecies(_ w: Walk) -> Int { Set(w.sightings.filter { $0.id != hidden }.map(\.slug)).count }

    private func stat<V: View>(label: String, @ViewBuilder value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value().font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk).lineLimit(1).minimumScaleFactor(0.6)
            Text(label.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.2).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var actions: some View {
        HStack(spacing: 10) {
            Button { Haptics.tap(); app.walkPhoto() } label: { Label("Photo ID", systemImage: "camera.fill") }.buttonStyle(.gold)
            Button {
                Haptics.tap()
                if Pro.shared.canSound { app.walkListen() } else { pro = .sound }
            } label: {
                HStack(spacing: 6) {
                    Label("Sound ID", systemImage: "waveform")
                    if !Pro.shared.canSound {
                        Text("PRO").font(.system(size: 9, weight: .heavy)).tracking(0.6).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 5).padding(.vertical, 2).background(Color.gold, in: Capsule())
                    }
                }
            }
            .buttonStyle(.glassCapsule)
        }
    }

    private func feed(_ w: Walk) -> some View {
        let list = w.ordered.filter { $0.id != hidden }
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("On this walk").font(.serif(22)).foregroundStyle(Color.baInk)
                Spacer()
                if w.lifers > 0 {
                    Label("\(w.lifers) new for your list", systemImage: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                }
            }
            .padding(.top, 6)
            if list.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "binoculars.fill").font(.system(size: 30)).foregroundStyle(Color.gold.opacity(0.8))
                        .symbolEffect(.pulse, options: .repeating)
                    Text("No birds yet").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text("Identify a bird and tap That’s my bird. It’s added here, with where you saw it.")
                        .font(.system(size: 14)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 28).padding(.horizontal, 20)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                        if i > 0 { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 80) }
                        SightingRow(sighting: s, repeatCount: w.sightings.filter { $0.slug == s.slug && $0.time <= s.time }.count) {
                            if let sp = Catalog.shared[s.slug] { species = sp }
                        }
                        .transition(.asymmetric(insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.9, anchor: .top)), removal: .opacity))
                    }
                }
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            }
        }
    }

    /// "New on this walk": drops in from the top after a bird is confirmed, then the row slides into the list.
    private func arrival(_ s: WalkSighting) -> some View {
        HStack(spacing: 12) {
            SightingThumb(sighting: s).frame(width: 42, height: 42).clipShape(Circle())
                .overlay(Circle().strokeBorder(Color.gold, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 1) {
                Text(s.lifer ? "New lifer on this walk" : "Added to this walk").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.gold)
                Text(Catalog.shared[s.slug]?.common ?? "").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
            }
            Spacer(minLength: 0)
            Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Color.gold)
        }
        .padding(12)
        .background(Color.baSurface2, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.gold.opacity(0.45), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 18, y: 8)
        .padding(.horizontal, 16).padding(.top, 10)
    }

    private func arrive() {
        guard let id = tracker.takeJustAdded(), let s = tracker.walk?.sightings.first(where: { $0.id == id }) else { return }
        hidden = id
        Task {
            try? await Task.sleep(for: .milliseconds(450))
            banner = s
            Haptics.soft()
            try? await Task.sleep(for: .milliseconds(650))
            hidden = nil
            Haptics.tap()
            try? await Task.sleep(for: .seconds(1.8))
            banner = nil
        }
    }

    private func endTapped(_ w: Walk) {
        if w.sightings.isEmpty { confirmEmpty = true; return }
        if let e = tracker.end() { onEnded(e) }
    }
}

/// One bird on a walk: the person's own photo (or the species photo for a sound), name, time, lifer tag.
struct SightingRow: View {
    let sighting: WalkSighting
    var repeatCount = 1
    let onTap: () -> Void

    var body: some View {
        Button { Haptics.tap(); onTap() } label: {
            HStack(spacing: 14) {
                SightingThumb(sighting: sighting).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(Catalog.shared[sighting.slug]?.common ?? sighting.slug).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                        if sighting.lifer {
                            Text("LIFER").font(.system(size: 9, weight: .heavy)).tracking(0.7).foregroundStyle(Color.goldInk)
                                .padding(.horizontal, 5).padding(.vertical, 2).background(LinearGradient.gold, in: Capsule())
                        }
                    }
                    HStack(spacing: 5) {
                        Image(systemName: sighting.kind == "sound" ? "waveform" : "camera.fill").font(.system(size: 10))
                        Text(sighting.time.formatted(date: .omitted, time: .shortened))
                        if repeatCount > 1 { Text("· seen \(repeatCount)×") }
                    }
                    .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                }
                Spacer(minLength: 0)
                Text(pct(sighting.prob)).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted).monospacedDigit()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct SightingThumb: View {
    let sighting: WalkSighting
    var body: some View {
        if let d = sighting.photo, let img = UIImage(data: d) {
            Image(uiImage: img).resizable().scaledToFill()
        } else if let sp = Catalog.shared[sighting.slug] {
            BirdImage(path: sp.thumb)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "waveform").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.goldInk)
                        .padding(3).background(Color.gold, in: Circle()).padding(3)
                }
        } else { Color.baSurface2 }
    }
}

/// The live map: muted dark Apple Maps, the route in gold, and each bird where it was found.
struct WalkMap: View {
    let walk: Walk
    var compact = false               // Home's walk card: no map buttons, rounded by the card
    private var tracker: WalkTracker { .shared }
    // always on you, a few streets around (not the whole country): your position, or the last fix until one arrives
    @State private var camera: MapCameraPosition = .userLocation(followsHeading: false, fallback: WalkMap.near())

    static func near() -> MapCameraPosition {
        let c = WalkTracker.shared.route.last?.coordinate
            ?? Location.shared.here.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        guard let c else { return .automatic }
        return .region(MKCoordinateRegion(center: c, latitudinalMeters: 900, longitudinalMeters: 900))
    }

    var body: some View {
        let route = tracker.route.map(\.coordinate)
        ZStack {
            if Location.shared.setting == .on && !Location.shared.denied {
                Map(position: $camera) {
                    UserAnnotation()
                    if route.count > 1 {
                        MapPolyline(coordinates: route).stroke(Color.gold.opacity(0.35), style: StrokeStyle(lineWidth: 11, lineCap: .round, lineJoin: .round))
                        MapPolyline(coordinates: route).stroke(Color.gold, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    }
                    ForEach(walk.sightings.filter { $0.coordinate != nil }) { s in
                        Annotation(Catalog.shared[s.slug]?.common ?? "", coordinate: s.coordinate!, anchor: .bottom) {
                            SightingThumb(sighting: s).frame(width: 36, height: 36).clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.gold, lineWidth: 2))
                                .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                        }
                        .annotationTitles(.hidden)
                    }
                }
                .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .including([.park, .nationalPark, .beach, .campground])))
                .mapControls { if !compact { MapUserLocationButton(); MapCompass() } }
            } else {
                ZStack {
                    Color.baSurface
                    RouteArt(walk: walk, lineWidth: 4, animate: true).padding(40).opacity(0.6)
                    VStack(spacing: 8) {
                        Image(systemName: "location.slash").font(.system(size: 22)).foregroundStyle(Color.gold)
                        Text("Location is off, so the route isn’t recorded").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk)
                        Text("Birds and time are still saved.").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                    }
                    .padding(16)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(Color.white.opacity(0.06), lineWidth: 1))
    }
}
