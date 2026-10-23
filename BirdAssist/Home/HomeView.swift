import SwiftUI
import SwiftData

/// Home: the hero slideshow with the date, the place and the two sliders; then Today, Recent scans and the common birds.
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var ctx
    @Query private var life: [LifeEntry]
    @Query private var days: [SightingDay]
    @Query(sort: \ScanRecord.id, order: .reverse) private var recent: [ScanRecord]
    @Query(filter: #Predicate<Walk> { $0.end != nil }, sort: \Walk.start, order: .reverse) private var walks: [Walk]
    @State private var listenReset = 0
    @State private var showLocationSheet = false
    @State private var showPro = false
    @State private var showSettings = false
    @State private var showStreak = false

    private let catalog = Catalog.shared
    private var loc: Location { Location.shared }
    static let checklistSize = 30
    private var month: Int { Calendar.current.component(.month, from: .now) }

    /// The local checklist (app.js renderNearby): the 30 most seen birds around the phone this month, or nil without
    /// a location (or outside the sightings table).
    private var checklist: [Species]? {
        guard let h = loc.here, let idx = RangeFilter.shared.common(lat: h.lat, lon: h.lon, month: month, n: Self.checklistSize) else { return nil }
        return Catalog.mallardNotFirst(idx.map { catalog.species[$0] })
    }

    /// "PROVO" from "Provo, Utah" or "near Provo, Utah"; the country without a place.
    private var placeTitle: String {
        guard let name = loc.placeName else { return "UNITED STATES" }
        return name.replacingOccurrences(of: "near ", with: "").components(separatedBy: ",").first!.uppercased()
    }

    var body: some View {
        GeometryReader { outer in
            let top = outer.safeAreaInsets.top
            let size = Wide.size(outer.size.width)
            // phones: most of the screen; bigger screens: a shorter band, so the sections show without scrolling
            let heroH = size == .compact ? min(max(outer.size.height * 0.8, 540), 720) : min(max(outer.size.height * 0.62, 500), 760)
            ScrollView {
                VStack(spacing: 0) {
                    hero(top: top, size: size).frame(height: heroH + top)
                    if size == .compact {
                        VStack(alignment: .leading, spacing: 30) {
                            walkSection
                            today
                            photoScanCard
                            if !recent.isEmpty { recentSection }
                            commonSection
                            if !Pro.shared.isPro { proRow.padding(.bottom, 70) }   // clear of the tab bar
                        }
                        .padding(.bottom, 40)
                    } else {
                        wideSections(size)
                    }
                }
            }
            .scrollIndicators(.hidden)
            .ignoresSafeArea(edges: .top)
            .background(Color.baBg)
            .overlay(alignment: .top) {   // content scrolls under a soft fade, not straight under the clock
                LinearGradient(colors: [.baBg.opacity(0.9), .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: top + 14).ignoresSafeArea(edges: .top).allowsHitTesting(false)
            }
            .onAppear { homeSize = size }
            .onChange(of: size) { _, s in homeSize = s }
        }
        .onAppear { if UserDefaults.standard.bool(forKey: "onboarded") { loc.refresh() }; StreakReminder.update(ctx); WidgetData.publish(ctx) }   // never before the Welcome Tour   // refresh the fix quietly; reminder and widgets up to date
        .sheet(isPresented: $showPro) { ProView(reason: .general) }
        .sheet(isPresented: $showSettings) { SettingsView() }
        .sheet(isPresented: $showStreak) { StreakView() }
        .sheet(item: $pastWalk) { w in WalkSummaryView(walk: w) { pastWalk = nil }.environment(app).presentationSizing(.page).presentationDragIndicator(.visible).presentationBackground(Color.baBg) }
        .confirmationDialog(loc.placeName.map { "Sharing your location: \($0)" } ?? "Sharing your location", isPresented: $showLocationSheet, titleVisibility: .visible) {
            Button("Stop sharing location", role: .destructive) { Haptics.tap(); loc.turnOff() }
        } message: {
            Text("Bird Assist uses it only on this \(Device.name), to list birds near you and sharpen IDs. It is never sent anywhere.")
        }
        .onChange(of: app.tab) { _, t in   // back on Home: both sliders start from the left again
            if t == .home && !app.showPhotoOptions { listenReset += 1; app.sliderReset += 1 }
        }
    }

    /// iPad, Mac and the Duo's inner screen: walks and Photo scan beside Today, then the strips across the whole width.
    private func wideSections(_ size: Wide.Size) -> some View {
        VStack(alignment: .leading, spacing: 34) {
            HStack(alignment: .top, spacing: 4) {
                VStack(alignment: .leading, spacing: 30) {
                    walkSection
                    photoScanCard
                }
                .frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: 30) {
                    today
                    if !Pro.shared.isPro { proRow }
                }
                .frame(maxWidth: .infinity)
            }
            if !recent.isEmpty { recentSection }
            commonSection
        }
        .padding(.horizontal, size == .roomy ? 16 : 4)
        .frame(maxWidth: Wide.page)
        .frame(maxWidth: .infinity)
        .padding(.top, 6).padding(.bottom, 60)
    }

    // MARK: hero

    private var lifeCount: Int { LifeList.count(life) }
    private var streak: Int { LifeList.streak(days) }
    private var atRisk: Bool { LifeList.atRisk(days) }

    private var statLine: String {
        let n = lifeCount, s = streak
        if n == 0 { return "\(Catalog.total) birds of the United States, identified on your \(Device.name)." }
        if s > 0 && atRisk { return "Find a bird today to keep your \(s)-day streak." }
        return "\(n) \(n == 1 ? "bird" : "birds") on your list" + (s > 1 ? " · \(s)-day streak" : "") + "."
    }

    private func hero(top: CGFloat, size: Wide.Size) -> some View {
        let roomy = size == .roomy
        return ZStack(alignment: .bottom) {
            HeroSlideshow(top: top, panel: roomy)
            LinearGradient(stops: [
                .init(color: Color(hex: 0x050806, opacity: 0.5), location: 0),
                .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.46),
                .init(color: Color(hex: 0x0A0D0B, opacity: 0.8), location: 0.7),
                .init(color: .baBg, location: 0.96),
            ], startPoint: .top, endPoint: .bottom)
            if roomy {   // the words sit on the left: a little more shade there
                LinearGradient(colors: [.baBg.opacity(0.75), .baBg.opacity(0.2), .clear], startPoint: .leading, endPoint: .init(x: 0.6, y: 0.5))
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    HStack(spacing: 8) {
                        BirdLogo().frame(width: 30, height: 30)
                        Text("Bird Assist").font(.system(size: 17, weight: .bold))
                    }
                    .shadow(color: .black.opacity(0.5), radius: 6)
                    Spacer()
                    if streak > 0 { Button { Haptics.tap(); showStreak = true } label: { streakChip }.buttonStyle(.pressable) }
                    Button { Haptics.tap(); showSettings = true } label: {
                        Image(systemName: "gearshape.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Settings")
                }
                .padding(.top, top + 14)
                Spacer()
                heroControls(size)
            }
            .padding(.horizontal, 20).padding(.bottom, size == .compact ? 20 : 28)
            .frame(maxWidth: size == .compact ? .infinity : Wide.page)
            .padding(.horizontal, size == .roomy ? 16 : size == .medium ? 4 : 0)   // lines up with the sections below
        }
        .clipped()
    }

    /// The date, the place, the line about your list, and the two sliders. On a big screen they keep to a phone-wide
    /// column on the left, so the sliders stay a thumb's length.
    private func heroControls(_ size: Wide.Size) -> some View {
        VStack(alignment: .leading, spacing: 0) {
                Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                Text(placeTitle)
                    .font(.system(size: size == .compact ? 40 : 52, weight: .bold)).tracking(-0.6)
                    .foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.6)
                    .padding(.top, 6).padding(.bottom, 6)
                Text(statLine)
                    .font(.system(size: 16)).foregroundStyle(.white.opacity(0.84))
                    .shadow(color: .black.opacity(0.5), radius: 6)
                    .frame(maxWidth: size == .compact ? 300 : 400, alignment: .leading)
                    .padding(.bottom, 18)
                HStack(spacing: 10) {
                    SlideToAct(label: "Slide to scan a bird", symbol: "camera.fill", resetToken: app.sliderReset) {
                        app.askForPhoto()
                    }
                    Button { Haptics.tap(); app.showLibrary = true } label: {
                        Image(systemName: "photo.on.rectangle.angled").font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                            .frame(width: 68, height: 68)
                    }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .overlay(Circle().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                    .accessibilityLabel("Choose a photo from your library")
                }
                SlideToAct(label: "Slide to listen", symbol: "waveform", height: 56, resetToken: listenReset) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { app.tab = .sound }  // let the knob land first
                }
                .padding(.top, 10)
        }
        .frame(maxWidth: size == .compact ? .infinity : 470, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The streak (the web app's chip): its gold flame and the count in a glass capsule. At risk (nothing logged yet
    /// today) it says so and gets a gold rim.
    private var streakChip: some View {
        HStack(spacing: 5) {
            Image(systemName: "sun.horizon.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
            Text("\(streak) day\(streak == 1 ? "" : "s")")
                .font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
        }
        .padding(.leading, 9).padding(.trailing, 12).frame(height: 32)
        .glassEffect(.regular, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.gold.opacity(atRisk ? 0.7 : 0), lineWidth: 1))
    }

    // MARK: today

    private var today: some View {
        let n = lifeCount, next = LifeList.next(after: n), prev = LifeList.previous(n)
        let toGo = n >= Catalog.total ? "Every bird in the country." : n > 0 ? "\(next - n) more to reach \(next)" : "Scan your first bird to begin"
        return VStack(alignment: .leading, spacing: 10) {
            Text("Today").font(.serif(22)).foregroundStyle(Color.baInk).padding(.horizontal, 20)
            VStack(spacing: 0) {
                Button { Haptics.tap(); app.tab = .list } label: {
                    row {
                        ProgressRing(progress: Double(n - prev) / Double(max(1, next - prev))) {
                            Text("\(n)").font(.serif(18)).monospacedDigit()
                        }
                        .frame(width: 52, height: 52)
                    } text: {
                        Text(n > 0 ? "\(n) \(n == 1 ? "bird" : "birds") on your list" : "Start your life list").font(.system(size: 16, weight: .semibold))
                        Text(toGo).font(.system(size: 13)).foregroundStyle(Color.baMuted)
                    }
                }
                Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 84)
                if let sp = catalog.dailyBird() { dailyRow(sp) }
                Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 84)
                if let list = checklist { checklistRow(list) } else { locationRow }
            }
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .padding(.horizontal, 16)
        }
        .padding(.top, 8)
    }

    private func dailyRow(_ sp: Species) -> some View {
        let entry = life.first { $0.slug == sp.slug }
        let foundToday = entry?.last == DayKey.today
        return Button { Haptics.tap(); app.species = sp } label: {
            row {
                BirdImage(path: sp.thumb).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            } text: {
                Text(foundToday ? "Found today" : entry != nil ? "Bird of the day · on your list" : "Today’s challenge")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.gold)
                Text(sp.common).font(.system(size: 16, weight: .semibold))
            }
        }
    }

    /// "12 of 30 local birds found", with a gold bar once the first one is found.
    private func checklistRow(_ list: [Species]) -> some View {
        let found = list.filter { sp in life.contains { $0.slug == sp.slug } }.count
        return HStack(spacing: 14) {
            Image(systemName: "mappin.and.ellipse").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold).frame(width: 52, height: 52)
                .background(Color.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 7) {
                Text(found == list.count ? "All \(list.count) local birds found" : "\(found) of \(list.count) local birds found")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                if found > 0 {
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.08))
                            .overlay(alignment: .leading) { Capsule().fill(LinearGradient.gold).frame(width: g.size.width * Double(found) / Double(list.count)) }
                    }
                    .frame(height: 5)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    /// No local list yet: turn location on, or say why there isn't one.
    private var locationRow: some View {
        let outside = loc.here != nil
        return Button {
            Haptics.tap()
            if loc.denied, let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            else if !outside { loc.turnOn() }
        } label: {
            row {
                Image(systemName: loc.denied ? "location.slash" : "location").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                    .frame(width: 52, height: 52).background(Color.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } text: {
                Text(outside ? "No local sightings data here" : loc.denied ? "Location is off for Bird Assist" : "See the birds around you")
                    .font(.system(size: 16, weight: .semibold))
                Text(outside ? "This spot is outside the areas with sightings data, so this is the national list."
                     : loc.denied ? "Turn it on in Settings to list what is being seen near you."
                     : "Turn on location to list what is being seen near you this month, and to sharpen your IDs.")
                    .font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
            }
        }
        .disabled(outside)
    }

    private func row<L: View, T: View>(@ViewBuilder lead: () -> L, @ViewBuilder text: () -> T) -> some View {
        HStack(spacing: 14) {
            lead()
            VStack(alignment: .leading, spacing: 2) { text() }.foregroundStyle(Color.baInk)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7))
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .contentShape(Rectangle())
    }

    // MARK: strips

    private var recentSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RowHead(title: "Recent scans", link: "Clear") {
                for r in recent { ctx.delete(r) }
                try? ctx.save()
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(recent) { r in recentTile(r) }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }

    private func recentTile(_ r: ScanRecord) -> some View {
        let top = r.guesses.first
        let sp = catalog[r.logged ?? top?.slug ?? ""]
        let none = r.logged == nil && (top?.prob ?? 0) < BirdModels.noBirdBelow
        let photo = r.kind == "photo" ? r.photo.flatMap(UIImage.init(data:)).map(Image.init(uiImage:)) : sp.flatMap { catalog.image($0.thumb) }.map(Image.init(uiImage:))
        return Tile(image: photo, title: none ? "No bird detected" : sp?.common ?? "", sub: r.id.formatted(.dateTime.month(.abbreviated).day()), check: r.logged != nil) {
            if let top { PhotoPill(text: pct(top.prob)) }
        } action: { app.openRecord = r }
        .contextMenu {
            Button(role: .destructive) {
                Haptics.tap()
                if r.kind == "sound" { try? FileManager.default.removeItem(at: AudioIO.url(for: r.id)) }
                ctx.delete(r); try? ctx.save()
            } label: { Label("Remove from Recent scans", systemImage: "trash") }
        }
    }

    // MARK: bird walks

    private var walkSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            RowHead(title: "Bird walks", link: walks.isEmpty ? nil : "All \(walks.count)") { app.showWalks = true }
            Group {
                if let w = WalkTracker.shared.walk { liveWalkCard(w) } else { startWalkCard }
            }
            .padding(.horizontal, 16)
            if !walks.isEmpty {
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 12) {
                        ForEach(walks.prefix(8)) { w in
                            Button { Haptics.tap(); openWalk(w) } label: { WalkTile(walk: w).frame(width: 290) }
                                .buttonStyle(.pressable)
                        }
                    }
                    .padding(.horizontal, 16)
                }
                .scrollIndicators(.hidden)
            }
        }
        .padding(.top, 8)
    }

    @State private var pastWalk: Walk?
    private func openWalk(_ w: Walk) { pastWalk = w }

    /// Start a walk: a big card over the dark map of where you are, with a gold route sketched across it.
    private var startWalkCard: some View {
        let missing = checklist.map { list in list.filter { sp in !life.contains { $0.slug == sp.slug } }.count }
        return Button { Haptics.tap(); app.showWalk = true } label: {
            ZStack(alignment: .bottomLeading) {
                Group {
                    AreaMap(center: AreaMap.here())
                }
                LinearGradient(stops: [.init(color: .black.opacity(0.1), location: 0), .init(color: .baBg.opacity(0.55), location: 0.45),
                                       .init(color: .baBg.opacity(0.96), location: 1)], startPoint: .top, endPoint: .bottom)
                GeometryReader { g in
                    // the line's box, and its two ends from PlaceholderRoute's own points, so the dots sit on them
                    let box = CGRect(x: g.size.width * 0.45, y: g.size.height * 0.09, width: g.size.width * 0.5, height: g.size.height * 0.42)
                    let start = PlaceholderRoute.start(in: box), end = PlaceholderRoute.end(in: box)
                    PlaceholderRoute().path(in: box).stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .shadow(color: .gold.opacity(0.6), radius: 8)
                    Circle().fill(Color.baInk).frame(width: 11, height: 11).overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2))
                        .position(start)
                    LiveDot(size: 10).position(end)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Eyebrow(walks.isEmpty ? "New · Bird walk" : "Bird walk")
                    Text("Go on a bird walk").font(.serif(26)).foregroundStyle(Color.baInk)
                    Text(missing.map { $0 > 0 ? "\($0) of the 30 most-seen birds near you aren’t on your list yet." : "Every bird you find, kept together with your route." }
                         ?? "Every bird you find, kept together with your route and a trip card.")
                        .font(.system(size: 14)).foregroundStyle(Color.baInk.opacity(0.8)).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Label("Start a walk", systemImage: "figure.walk").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 16).padding(.vertical, 9).background(LinearGradient.gold, in: Capsule())
                        if !Pro.shared.isPro {
                            let left = Pro.shared.walksLeft(kept: walks.count)
                            Text(left > 0 ? "\(left) of \(Pro.freeWalks) free left" : "Free walks used").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.baMuted)
                        }
                    }
                    .padding(.top, 6)
                }
                .padding(18)
            }
            .frame(height: 250)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.gold.opacity(0.35), lineWidth: 1))
        }
        .buttonStyle(.pressable)
    }

    /// The walk under way: the live map (route in gold, birds where they were found, you), then the numbers.
    private func liveWalkCard(_ w: Walk) -> some View {
        Button { Haptics.tap(); app.showWalk = true } label: {
            VStack(alignment: .leading, spacing: 0) {
                WalkMap(walk: w, compact: true)
                    .frame(height: 210)
                    .allowsHitTesting(false)
                    .overlay(alignment: .topLeading) {
                        HStack(spacing: 7) { LiveDot(size: 8); Eyebrow("Walking now") }
                            .padding(.horizontal, 11).padding(.vertical, 7)
                            .background(.black.opacity(0.55), in: Capsule())
                            .padding(12)
                    }
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(w.title).font(.serif(21)).foregroundStyle(Color.baInk)
                        HStack(spacing: 12) {
                            Label { Text(timerInterval: w.start...Date.distantFuture, countsDown: false).monospacedDigit() } icon: { Image(systemName: "clock.fill") }
                            Label("\(w.species.count) species", systemImage: "bird.fill")
                            Label(WalkFormat.distance(WalkTracker.shared.meters), systemImage: "figure.walk")
                        }
                        .labelStyle(TightLabel())
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7))
                }
                .padding(16)
            }
            .background(Color.baSurface)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(LinearGradient.gold, lineWidth: 1.5))
            .shadow(color: .gold.opacity(0.15), radius: 18)
        }
        .buttonStyle(.pressable)
        .overlay(alignment: .topTrailing) {   // its own button, beside the card's (a button inside a button doesn't get taps)
            Button { Haptics.tap(); app.walkPhoto() } label: {
                Image(systemName: "camera.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.goldInk)
                    .frame(width: 42, height: 42).background(LinearGradient.gold, in: Circle())
                    .shadow(color: .black.opacity(0.4), radius: 6, y: 3)
            }
            .padding(10)
            .accessibilityLabel("Identify a bird on this walk")
        }
    }

    /// Photo Library Scan: big the first time, a small row once the photos have been looked through.
    private var photoScanCard: some View {
        let scanner = PhotoScanner.shared, scanned = scanner.lastScan != nil || scanner.state == .scanning
        return Button { Haptics.tap(); app.showPhotoScan = true } label: {
            if scanned {
                HStack(spacing: 14) {
                    Image(systemName: "photo.stack").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.gold)
                        .frame(width: 44, height: 44).background(Color.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Birds in your photos").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                        if scanner.state == .scanning {
                            Text("Looking… \(scanner.done.formatted()) of \(scanner.total.formatted()) · \(scanner.groups.count) species").font(.system(size: 13)).foregroundStyle(Color.gold).monospacedDigit()
                            ProgressView(value: Double(scanner.done), total: Double(max(1, scanner.total))).tint(.gold).padding(.top, 2)
                        } else {
                            Text("\(scanner.groups.count) species found · scan new photos").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7))
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            } else {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Eyebrow("New")
                        Text("Find the birds in your photos").font(.serif(21)).foregroundStyle(Color.baInk).multilineTextAlignment(.leading)
                        Text("Build your life list from birds you’ve already photographed.")
                            .font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.leading)
                        Text("Scan my photos").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(Color.gold, in: Capsule()).padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                    PhotoStackArt().scaleEffect(0.42).frame(width: 92, height: 100).padding(.trailing, 8)
                }
                .padding(18)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.gold.opacity(0.35), lineWidth: 1))
            }
        }
        .buttonStyle(.pressable)
        .padding(.horizontal, 16)
    }

    /// A quiet way into Pro at the end of Home, for anyone who wants it before reaching a limit.
    private var proRow: some View {
        Button { Haptics.tap(); showPro = true } label: {
            HStack(spacing: 14) {
                Image(systemName: "waveform").font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.gold)
                    .frame(width: 44, height: 44).background(Color.gold.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Bird Assist Pro").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text("Sound ID, unlimited photo IDs and life list").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7))
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
        .buttonStyle(.pressable)
        .padding(.horizontal, 16)
    }

    /// Near you: the local checklist, birds still to find first. Otherwise the most seen in the country.
    @State private var homeSize = Wide.Size.compact
    private var stripCount: Int { homeSize == .compact ? 14 : Self.checklistSize }   // a big screen shows the whole local list
    private var stripBirds: [Species] {
        guard let list = checklist else { return Array(catalog.byCommonness.prefix(stripCount)) }
        let seen = Set(life.map(\.slug))
        return Array((list.filter { !seen.contains($0.slug) } + list.filter { seen.contains($0.slug) }).prefix(stripCount))
    }

    private var commonSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            RowHead(title: checklist != nil ? "Near you in \(Date.now.formatted(.dateTime.month(.wide)))" : "Most-seen birds in the US",
                    link: "All \(Catalog.total)") { app.tab = .list }
            if checklist != nil, let name = loc.placeName {   // the area, in gold; tap for the stop-sharing sheet
                Button { Haptics.tap(); showLocationSheet = true } label: {
                    Label(name, systemImage: "location.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold)
                }
                .padding(.horizontal, 20).padding(.top, -8)
            }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(stripBirds) { sp in
                        Tile(image: catalog.image(sp.thumb).map(Image.init(uiImage:)), title: sp.common, sub: sp.scientific,
                             check: life.contains { $0.slug == sp.slug }) { app.species = sp }
                    }
                }
                .padding(.horizontal, 20)
            }
            .scrollIndicators(.hidden)
        }
    }
}

/// The hero photos: a slow cross-fade every 7 s with a gentle drift, credit line top right.
struct HeroSlideshow: View {
    var top: CGFloat = 0
    /// Big screens: the photo sharp in a tall panel on the right, over a blurred copy of itself (the photos are phone-tall).
    var panel = false
    @State private var order: [HeroPhoto] = {
        var list = Catalog.shared.hero.shuffled()
        #if DEBUG
        if let slug = ProcessInfo.processInfo.environment["BA_HERO"], let i = list.firstIndex(where: { $0.slug == slug }) { list.insert(list.remove(at: i), at: 0) }
        #endif
        return list
    }()
    @State private var slides = [0]        // positions in `order` on screen, newest last (on top)
    @State private var topOpacity = 1.0
    @State private var caption = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topTrailing) {
                Color(hex: 0x0D1410)
                if !order.isEmpty {
                    // the new photo fades in over the old one, which stays fully visible underneath: no dip to black
                    ForEach(slides, id: \.self) { k in
                        DriftingPhoto(photo: order[k % order.count], reverse: k % 2 == 1, size: geo.size, panel: panel)
                            .opacity(k == slides.last && slides.count > 1 ? topOpacity : 1)
                    }
                    Text(order[caption % order.count].caption)
                        .font(.system(size: 9.5)).tracking(0.3)
                        .foregroundStyle(.white.opacity(0.4))
                        .shadow(color: .black.opacity(0.6), radius: 3)
                        .padding(.trailing, 20).padding(.top, top + 56)   // under the brand row and streak chip
                        .contentTransition(.opacity)
                }
            }
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                guard let last = slides.last else { continue }
                topOpacity = 0
                slides = [last, last + 1]
                withAnimation(.easeInOut(duration: 1.8)) { topOpacity = 1; caption = last + 1 }
                try? await Task.sleep(for: .seconds(2))
                slides = [last + 1]                     // the old photo goes once it is fully covered
            }
        }
    }
}

private struct DriftingPhoto: View {
    let photo: HeroPhoto
    let reverse: Bool
    let size: CGSize
    var panel = false
    @State private var moved = false

    var body: some View {
        if let img = Catalog.shared.heroImage(photo) {
            let a = (scale: 1.02, x: -0.01, y: 0.0), b = (scale: 1.1, x: 0.01, y: -0.01)
            let s = (reverse != moved) ? b : a
            if panel {
                let pw = min(size.width * 0.62, size.height * 0.95)
                ZStack(alignment: .trailing) {
                    Image(uiImage: img).resizable().scaledToFill()   // the same photo, soft, as the light around it
                        .frame(width: size.width, height: size.height).clipped()
                        .blur(radius: 60, opaque: true).opacity(0.5)
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: pw, height: size.height, alignment: .init(horizontal: .center, vertical: .init(0.22)))
                        .scaleEffect(s.scale)
                        .offset(x: s.x * pw, y: s.y * size.height)
                        .frame(width: pw, height: size.height).clipped()
                        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35)], startPoint: .leading, endPoint: .trailing))
                }
                .frame(width: size.width, height: size.height)
                .onAppear { withAnimation(.linear(duration: 9)) { moved = true } }
            } else {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: size.width, height: size.height, alignment: .init(horizontal: .center, vertical: .init(0.22)))
                    .scaleEffect(s.scale)
                    .offset(x: s.x * size.width, y: s.y * size.height)
                    .frame(width: size.width, height: size.height).clipped()
                    .onAppear { withAnimation(.linear(duration: 9)) { moved = true } }
            }
        }
    }
}

extension VerticalAlignment {
    /// A vertical alignment at a fraction of the height (the web hero crops at 22% from the top).
    init(_ fraction: CGFloat) {
        struct Fraction: AlignmentID { static func defaultValue(in d: ViewDimensions) -> CGFloat { d.height * 0.22 } }
        self.init(Fraction.self)
    }
}

