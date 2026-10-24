import SwiftUI
import SwiftData

/// A walk's trip card: the route drawing itself in, the numbers rolling up, the birds arriving one by one, and a
/// Share button that makes a story-sized image of it. `celebrate` plays it all the first time, right after the walk.
struct WalkSummaryView: View {
    @Bindable var walk: Walk
    var celebrate = false
    var onDone: (() -> Void)?
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var shown = 0
    @State private var confetti = 0
    @State private var renaming = false
    @State private var newTitle = ""
    @State private var deleting = false
    @State private var sharing = false
    @State private var species: Species?

    private var birds: [(slug: String, count: Int, latest: WalkSighting, lifer: Bool)] { walk.species }
    @State private var width: CGFloat = 0
    private var wide: Bool { width >= Wide.two }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                topBar
                hero
                titleBlock
                statGrid
                birdGrid
            }
            .padding(.horizontal, wide ? 24 : 16).padding(.top, 18).padding(.bottom, 120)
            .frame(maxWidth: Wide.page)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .readWidth($width)
        .background(Color.baBg)
        .overlay { ConfettiView(trigger: confetti).allowsHitTesting(false).ignoresSafeArea() }
        .safeAreaInset(edge: .bottom) { shareBar }
        .sheet(item: $species) { SpeciesSheet(species: $0) }
        .sheet(isPresented: $sharing) { TripShareSheet(walk: walk) }
        .alert("Name this walk", isPresented: $renaming) {
            TextField("Walk name", text: $newTitle)
            Button("Save") { let t = newTitle.trimmingCharacters(in: .whitespaces); if !t.isEmpty { walk.title = t; try? ctx.save(); WalkWidgetData.publish() } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this walk?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete walk", role: .destructive) { Haptics.tap(); ctx.delete(walk); try? ctx.save(); WalkWidgetData.publish(); close() }
        } message: { Text("The birds stay on your life list.") }
        .task { await reveal() }
    }

    private func close() { if let onDone { onDone() } else { dismiss() } }

    private var topBar: some View {
        HStack {
            if onDone != nil {
                Button("Done") { Haptics.tap(); close() }.font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.gold)
            }
            Spacer()
            Menu {
                Button { newTitle = walk.title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                Button(role: .destructive) { deleting = true } label: { Label("Delete walk", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk).frame(width: 40, height: 40)
            }
            .glassEffect(.regular.interactive(), in: Circle())
        }
    }

    // MARK: the route card

    private var hero: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.baSurface)
            RadialGradient(colors: [.gold.opacity(0.18), .clear], center: .init(x: 0.75, y: 0.15), startRadius: 0, endRadius: 320)
            WalkMapImage(walk: walk, lineWidth: 5, dot: 12, animate: celebrate, showBirdPhotos: true, credit: true)
            VStack {
                HStack {
                    Label(walk.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()), systemImage: "calendar")
                        .padding(.horizontal, 10).padding(.vertical, 6).background(.black.opacity(0.45), in: Capsule())
                    Spacer()
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.baInk)
                Spacer()
            }
            .padding(14)
        }
        .frame(height: wide ? 420 : 300)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var titleBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            Eyebrow(celebrate ? "Walk complete" : "Bird walk")
            Button { Haptics.tap(); newTitle = walk.title; renaming = true } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(walk.title).font(.serif(32)).foregroundStyle(Color.baInk).multilineTextAlignment(.leading)
                    Image(systemName: "pencil").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baMuted)
                }
            }
            .buttonStyle(.plain)
            Text(subtitle).font(.system(size: 15)).foregroundStyle(Color.baMuted)
        }
    }

    private var subtitle: String {
        let time = walk.start.formatted(date: .omitted, time: .shortened) + "–" + (walk.end ?? .now).formatted(date: .omitted, time: .shortened)
        return [walk.place, time].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: numbers

    private var statGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: wide ? 4 : 2), spacing: 10) {
            stat("Species", "bird.fill", Double(birds.count), delay: 0.3)
            stat("New for your list", "sparkles", Double(walk.lifers), delay: 0.45)
            stat("Time", "clock.fill", walk.duration, delay: 0.6) { WalkFormat.duration($0) }
            stat("Distance", "figure.walk", walk.meters, delay: 0.75) { WalkFormat.distance($0) }
        }
    }

    private func stat(_ label: String, _ symbol: String, _ value: Double, delay: Double, format: @escaping (Double) -> String = { String(Int($0.rounded())) }) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold)
            CountUp(value: value, format: format, run: celebrate, delay: delay)
                .font(.system(size: 28, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: 13)).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    // MARK: birds

    private var birdGrid: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(birds.isEmpty ? "No birds on this walk" : "Birds on this walk").font(.serif(22)).foregroundStyle(Color.baInk).padding(.top, 6)
            LazyVGrid(columns: wide ? [GridItem(.adaptive(minimum: 150), spacing: 12)] : Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: wide ? 12 : 10) {
                ForEach(Array(birds.enumerated()), id: \.element.slug) { i, b in
                    Button { Haptics.tap(); species = Catalog.shared[b.slug] } label: { birdTile(b) }
                        .buttonStyle(.pressable)
                        .scaleEffect(shown > i ? 1 : 0.6).opacity(shown > i ? 1 : 0)
                }
            }
        }
    }

    private func birdTile(_ b: (slug: String, count: Int, latest: WalkSighting, lifer: Bool)) -> some View {
        ZStack(alignment: .bottomLeading) {
            SightingThumb(sighting: b.latest).frame(maxWidth: .infinity).frame(height: wide ? 160 : 128).clipped()
            LinearGradient(colors: [.black.opacity(0.85), .clear], startPoint: .bottom, endPoint: .init(x: 0.5, y: 0.35))
            Text(Catalog.shared[b.slug]?.common ?? "").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                .multilineTextAlignment(.leading).padding(8)
        }
        .frame(height: wide ? 160 : 128)
        .overlay(alignment: .topLeading) {
            if b.lifer {
                Text("LIFER").font(.system(size: 8.5, weight: .heavy)).tracking(0.6).foregroundStyle(Color.goldInk)
                    .padding(.horizontal, 5).padding(.vertical, 2).background(LinearGradient.gold, in: Capsule()).padding(7)
            }
        }
        .overlay(alignment: .topTrailing) { if b.count > 1 { PhotoPill(text: "×\(b.count)").padding(6) } }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: share

    private var shareBar: some View {
        Button { Haptics.tap(); sharing = true } label: { Label("Share trip card", systemImage: "square.and.arrow.up") }
            .buttonStyle(.gold)
            .frame(maxWidth: 480)
            .padding(.horizontal, 20).padding(.top, 12).padding(.bottom, 8)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [.baBg.opacity(0), .baBg], startPoint: .top, endPoint: .init(x: 0.5, y: 0.35)))
    }

    private func reveal() async {
        guard celebrate else { shown = birds.count; return }
        Haptics.success()
        try? await Task.sleep(for: .milliseconds(900))
        for i in 0..<birds.count {
            withAnimation(.spring(response: 0.42, dampingFraction: 0.62)) { shown = i + 1 }
            if birds[i].lifer { Haptics.firm() } else { Haptics.tap() }
            try? await Task.sleep(for: .milliseconds(birds.count > 12 ? 70 : 130))
        }
        if walk.lifers > 0 { confetti += 1; Haptics.lifer() }
    }
}

/// The route with each bird's spot on it, fitted together so the dots land on the line.
struct RouteWithBirds: View {
    let walk: Walk
    var animate = false
    var lineWidth: CGFloat = 4
    var dot: CGFloat = 12
    @State private var drawn: CGFloat = 1
    @State private var dots = true

    var body: some View {
        GeometryReader { g in
            let route = walk.route.map(\.coordinate)
            let spots = walk.sightings.compactMap(\.coordinate)
            let all = RouteShape.fit(route + spots, in: CGRect(origin: .zero, size: g.size))
            let line = Array(all.prefix(route.count)), birds = Array(all.dropFirst(route.count))
            ZStack {
                if line.count > 1 {
                    Path { p in p.move(to: line[0]); line.dropFirst().forEach { p.addLine(to: $0) } }
                        .trim(from: 0, to: drawn)
                        .stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                        .shadow(color: .gold.opacity(0.55), radius: lineWidth * 1.6)
                    Circle().fill(Color.baInk).frame(width: dot * 0.8, height: dot * 0.8).position(line[0])   // start
                } else {
                    PlaceholderRoute().trim(from: 0, to: drawn)
                        .stroke(Color.gold.opacity(0.5), style: StrokeStyle(lineWidth: lineWidth * 0.8, lineCap: .round, dash: [0.5, lineWidth * 2.4]))
                }
                if line.count > 1 {
                    ForEach(Array(birds.enumerated()), id: \.offset) { _, q in
                        Circle().fill(Color.gold).frame(width: dot, height: dot)
                            .overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2.5))
                            .shadow(color: .gold.opacity(0.7), radius: 6)
                            .position(q)
                            .scaleEffect(dots ? 1 : 0)
                    }
                }
            }
        }
        .onAppear {
            guard animate else { return }
            drawn = 0; dots = false
            withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 1.6).delay(0.2)) { drawn = 1 }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.55).delay(1.5)) { dots = true }
        }
    }
}

/// The image people share (1080 x 1920): their route on the map, numbers and birds. With `.own` photos a bird heard
/// (or without a photo) gets a plain tile with its name; with `.reference` each bird has its reference photo and the
/// photographers are credited at the bottom. The map and photos are gathered first (TripCardMaker).
struct TripCard: View {
    let walk: Walk
    var map: WalkSnapshots.Snap? = nil
    var photos: TripPhotos = .own
    var reference: [String: TripRefPhoto] = [:]

    var body: some View {
        let birds = walk.species
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                BirdLogo().frame(width: 24, height: 24)
                Text("Bird Assist").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.baInk)
                Spacer()
                Text(walk.start.formatted(.dateTime.month(.abbreviated).day().year())).font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.baMuted)
            }
            .padding(.top, 28)
            Text(walk.title).font(.system(size: 34, weight: .semibold, design: .serif)).foregroundStyle(Color.baInk)
                .lineLimit(1).minimumScaleFactor(0.6).padding(.top, 18)   // one line: the route sits just below
            if let place = walk.place { Text(place).font(.system(size: 15)).foregroundStyle(Color.baMuted).lineLimit(1).padding(.top, 2) }
            }
            .frame(height: TripCardMaker.headerHeight, alignment: .top)

            Group {   // the route is on the map behind; without one, the drawn route stands here
                if map == nil { RouteWithBirds(walk: walk, lineWidth: 4.5, dot: 11).padding(.horizontal, 8).padding(.vertical, 14) }
                else { Color.clear }
            }
            .frame(maxWidth: .infinity).frame(height: TripCardMaker.routeArea.maxY + 18 - TripCardMaker.headerHeight)

            HStack(spacing: 0) {
                number("\(birds.count)", birds.count == 1 ? "species" : "species")
                number("\(walk.lifers)", "lifers")
                number(WalkFormat.duration(walk.duration), "time")
                number(WalkFormat.miles(walk.meters), "miles")
            }
            .padding(.vertical, 14)
            .background(Color.baSurface.opacity(0.8), in: RoundedRectangle(cornerRadius: 18, style: .continuous))   // solid enough to read over the map

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(birds.prefix(6).enumerated()), id: \.offset) { _, b in tile(b.slug, b.latest, lifer: b.lifer) }
            }
            .padding(.top, 16)
            if birds.count > 6 {
                Text("+ \(birds.count - 6) more: " + birds.dropFirst(6).prefix(4).compactMap { Catalog.shared[$0.slug]?.common }.joined(separator: ", "))
                    .font(.system(size: 12)).foregroundStyle(Color.baMuted).lineLimit(2).padding(.top, 10)
            }
            Spacer(minLength: 0)
            if let fine = finePrint {
                Text(fine).font(.system(size: 8.5)).foregroundStyle(Color.baMuted.opacity(0.75))
                    .lineLimit(3).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
            }
            Text("Identified with Bird Assist").font(.system(size: 11, weight: .medium)).foregroundStyle(Color.baMuted.opacity(0.8))
                .frame(maxWidth: .infinity).padding(.bottom, 22).padding(.top, 8)
        }
        .padding(.horizontal, 24)
        .frame(width: 360, height: 640)
        .background {
            ZStack {
                Color.baBg
                if let map { TripMap(snap: map).frame(maxHeight: .infinity, alignment: .top) }
                RadialGradient(colors: [.gold.opacity(0.2), .clear], center: .init(x: 0.85, y: 0.05), startRadius: 0, endRadius: 360)
            }
        }
        .environment(\.colorScheme, .dark)
    }

    /// Who made the pictures: the reference photos' photographers, and the map.
    private var finePrint: String? {
        let parts = (credits.isEmpty ? [] : ["Photos: " + credits.joined(separator: ", ")]) + (map != nil ? ["Map: Apple Maps"] : [])
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// The credits of the reference photos shown (each photographer once).
    private var credits: [String] {
        guard photos == .reference else { return [] }
        var seen = Set<String>()
        return walk.species.prefix(6).compactMap { reference[$0.slug]?.credit }.filter { seen.insert($0).inserted }
    }

    private func number(_ v: String, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 21, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk).lineLimit(1).minimumScaleFactor(0.6)
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(Color.gold)
        }
        .frame(maxWidth: .infinity)
    }

    private func tile(_ slug: String, _ s: WalkSighting, lifer: Bool) -> some View {
        ZStack(alignment: .bottomLeading) {
            if let img = photos == .reference ? reference[slug]?.image : s.photo.flatMap(UIImage.init(data:)) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: 96, height: 96).clipped()
                LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .bottom, endPoint: .center)
            } else {
                Color.baSurface2
                Image(systemName: s.kind == "sound" ? "waveform" : "bird.fill").font(.system(size: 24)).foregroundStyle(Color.gold.opacity(0.7))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Text(Catalog.shared[slug]?.common ?? "").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white).lineLimit(2).padding(6)
        }
        .frame(width: 96, height: 96)
        .overlay(alignment: .topLeading) {
            if lifer {
                Text("LIFER").font(.system(size: 7, weight: .heavy)).tracking(0.5).foregroundStyle(Color.goldInk)
                    .padding(.horizontal, 4).padding(.vertical, 1.5).background(Color.gold, in: Capsule()).padding(5)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: the folder of walks

struct WalksView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Query(filter: #Predicate<Walk> { $0.end != nil }, sort: \Walk.start, order: .reverse) private var walks: [Walk]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !walks.isEmpty { totals }
                    // two or three across on a big screen
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 14)], spacing: 14) {
                        ForEach(walks) { w in
                            NavigationLink { WalkSummaryView(walk: w).navigationBarTitleDisplayMode(.inline).toolbarBackground(Color.baBg, for: .navigationBar) } label: {
                                WalkCard(walk: w)
                            }
                            .buttonStyle(.pressable)
                            .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                        }
                    }
                    if walks.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "figure.walk").font(.system(size: 34)).foregroundStyle(Color.gold)
                            Text("No walks yet").font(.serif(22))
                            Text("Start a walk from Home. Every bird you identify on it is kept here, with your route.")
                                .font(.system(size: 14)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.top, 80).padding(.horizontal, 30)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .background(Color.baBg)
            .navigationTitle("Your walks")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { Haptics.tap(); dismiss() }.foregroundStyle(Color.gold) }
                if !WalkTracker.shared.active {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { Haptics.tap(); dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.showWalk = true } } label: { Image(systemName: "plus") }
                            .foregroundStyle(Color.gold).accessibilityLabel("Start a walk")
                    }
                }
            }
        }
        .presentationSizing(.page)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }

    private var totals: some View {
        let species = Set(walks.flatMap { $0.sightings.map(\.slug) }).count
        let miles = walks.map(\.meters).reduce(0, +), time = walks.map(\.duration).reduce(0, +)
        return HStack(spacing: 0) {
            total("\(walks.count)", walks.count == 1 ? "walk" : "walks")
            total("\(species)", "species")
            total(WalkFormat.miles(miles), "miles")
            total("\(Int(time / 3600))h \(Int(time / 60) % 60)m", "outside")
        }
        .padding(.vertical, 16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func total(_ v: String, _ l: String) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk).monospacedDigit()
            Text(l.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity)
    }
}

/// A walk in the folder and on Home: its route, name, numbers and its first few birds.
struct WalkCard: View {
    let walk: Walk
    var compact = false

    var body: some View {
        let birds = walk.species
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 14) {
                WalkMapImage(walk: walk, lineWidth: 2.5, dot: 6)
                    .frame(width: 76, height: 76)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(walk.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                    Text(walk.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + (walk.place.map { " · " + $0.components(separatedBy: ",").first! } ?? ""))
                        .font(.system(size: 13)).foregroundStyle(Color.baMuted).lineLimit(1)
                    HStack(spacing: 10) {
                        Label("\(birds.count)", systemImage: "bird.fill")
                        Label(WalkFormat.distance(walk.meters), systemImage: "figure.walk")
                        Label(WalkFormat.duration(walk.duration), systemImage: "clock")
                    }
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.gold).labelStyle(TightLabel())
                    .padding(.top, 3)
                }
                Spacer(minLength: 0)
                if !compact { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7)) }
            }
            if !compact && !birds.isEmpty {
                HStack(spacing: -8) {
                    ForEach(Array(birds.prefix(7).enumerated()), id: \.offset) { _, b in
                        SightingThumb(sighting: b.latest).frame(width: 32, height: 32).clipShape(Circle())
                            .overlay(Circle().strokeBorder(Color.baSurface, lineWidth: 2.5))
                    }
                    if birds.count > 7 {
                        Text("+\(birds.count - 7)").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.baInk)
                            .frame(width: 32, height: 32).background(Color.baSurface2, in: Circle())
                            .overlay(Circle().strokeBorder(Color.baSurface, lineWidth: 2.5))
                    }
                }
                .padding(.leading, 4)
            }
        }
        .padding(14)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 4) { configuration.icon; configuration.title } }
}

/// A walk as a big tile on Home: its map with the gold route, then name, date, numbers and the birds' faces.
struct WalkTile: View {
    let walk: Walk

    var body: some View {
        let birds = walk.species
        VStack(alignment: .leading, spacing: 0) {
            WalkMapImage(walk: walk, lineWidth: 3.5, dot: 9, credit: true)
                .frame(height: 150)
                .overlay(alignment: .topLeading) {
                    if walk.lifers > 0 {
                        Label("\(walk.lifers) new", systemImage: "sparkles").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 8).padding(.vertical, 4).background(LinearGradient.gold, in: Capsule()).padding(10)
                    }
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(walk.title).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                Text(walk.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + (walk.place.map { " · " + $0.components(separatedBy: ",").first! } ?? ""))
                    .font(.system(size: 13)).foregroundStyle(Color.baMuted).lineLimit(1)
                HStack(spacing: 10) {
                    Label("\(birds.count)", systemImage: "bird.fill")
                    Label(WalkFormat.distance(walk.meters), systemImage: "figure.walk")
                    Label(WalkFormat.duration(walk.duration), systemImage: "clock")
                    Spacer(minLength: 0)
                    HStack(spacing: -7) {
                        ForEach(Array(birds.prefix(4).enumerated()), id: \.offset) { _, b in
                            SightingThumb(sighting: b.latest).frame(width: 24, height: 24).clipShape(Circle())
                                .overlay(Circle().strokeBorder(Color.baSurface, lineWidth: 2))
                        }
                    }
                }
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.gold).labelStyle(TightLabel())
                .padding(.top, 4)
            }
            .padding(14)
        }
        .background(Color.baSurface)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}
