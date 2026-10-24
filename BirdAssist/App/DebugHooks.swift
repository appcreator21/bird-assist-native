#if DEBUG
import SwiftUI
import CoreML
import SwiftData
import CoreLocation

/// BA_FRAME=1376x1032: the app laid out in a window of that size, scaled to fit the screen, to check landscape iPad
/// and Mac window layouts in a simulator that can't be turned. The scan and the bird page show inside it too.
struct DebugFrame: ViewModifier {
    @Environment(AppModel.self) private var app
    private let size: CGSize? = {
        let p = (ProcessInfo.processInfo.environment["BA_FRAME"] ?? "").split(separator: "x").compactMap { Double($0) }
        return p.count == 2 ? CGSize(width: p[0], height: p[1]) : nil
    }()
    func body(content: Content) -> some View {
        if let size {
            GeometryReader { g in
                let k = min(g.size.width / size.width, g.size.height / size.height)
                ZStack {
                    content
                    if let s = app.scan { ScanFlowView(session: s).background(Color.baBg) }
                    if let sp = app.species { SpeciesSheet(species: sp).background(Color.baBg) }
                }
                .frame(width: size.width, height: size.height)
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .scaleEffect(k)
                .frame(width: g.size.width, height: g.size.height)
            }
            .background(Color.gray.opacity(0.3))
            .ignoresSafeArea()
        } else { content }
    }
}

/// Debug-only launch hooks for testing in the Simulator (never in a release build):
///   BA_OPEN=/path/photo.jpg      opens the photo straight into the crop screen
///   BA_SEEDMAP=40                puts 40 sample pins on the Map tab (BA_TAB=map to open it)
///   BA_MAPFILE=/path/x.birdmap   opens a map file as if it came from AirDrop
///   BA_SELFTEST=/path/folder     runs every photo in the folder through the Swift pipeline (centre square,
///                                no bird finder) and prints top-1 per file, to compare with coreml/c3_verify.py
enum DebugHooks {
    static func run(_ app: AppModel) {
        let env = ProcessInfo.processInfo.environment
        if let slug = env["BA_SPECIES"], let sp = Catalog.shared[slug] { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { app.species = sp } }
        if let tab = env["BA_TAB"] { app.tab = ["sound": .sound, "map": .map, "list": .list][tab] ?? .home }
        if let n = env["BA_SEEDMAP"].flatMap(Int.init), let ctx = app.debugContext {   // n pins of common birds around the sample park
            let c = AreaMap.here()
            for (i, sp) in Catalog.shared.byCommonness.prefix(max(1, n / 2)).enumerated() {
                for k in 0..<(i % 3 == 0 ? 3 : 1) where i + k < n {
                    let a = Double((i * 7 + k * 13) % 360) * .pi / 180, r = 0.004 + Double((i * 31 + k * 17) % 100) / 100 * 0.05
                    ctx.insert(MapSighting(slug: sp.slug, date: .now.addingTimeInterval(-Double(i * 86400 + k * 3600)),
                                           coordinate: .init(latitude: c.latitude + r * sin(a), longitude: c.longitude + r * cos(a) * 1.3), source: .manual))
                }
            }
            try? ctx.save()
            UserDefaults.standard.set(true, forKey: "ba_map_intro")
        }
        if let file = env["BA_MAPFILE"] { DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { app.tab = .map; app.mapImport = URL(fileURLWithPath: file) } }
        if let path = env["BA_OPEN"], let img = UIImage(contentsOfFile: path) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { app.open(img, data: nil, instant: env["BA_QUICK"] != nil) }
        }
        if let path = env["BA_LISTENFILE"], let pcm = try? AudioIO.decode(URL(fileURLWithPath: path), maxSeconds: SoundID.uploadMax) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { app.tab = .sound; app.scan = ScanSession(sound: pcm, where_: ScanWhere(live: true), live: false) }
        }
        if let n = env["BA_SEEDLIFE"].flatMap(Int.init), let ctx = app.debugContext {   // fill the life list with n common birds
            for sp in Catalog.shared.species.suffix(n) { LifeList.log(sp.slug, in: ctx) }
        }
        if let file = env["BA_IMPORT"], let data = FileManager.default.contents(atPath: file), let ctx = app.debugContext {
            _ = try? Backup.restore(data, into: ctx)   // a real life list for screenshots
        }
        if let n = env["BA_STREAK"].flatMap(Int.init), let ctx = app.debugContext {   // demo device: n days in a row
            for k in 0..<n { let d = DayKey.of(Calendar.current.date(byAdding: .day, value: -k, to: .now)!)
                if (try? ctx.fetch(FetchDescriptor<SightingDay>(predicate: #Predicate { $0.day == d })).first) == nil { ctx.insert(SightingDay(day: d)) } }
            try? ctx.save()
        }
        if let mode = env["BA_WALKDEMO"], let dir = env["BA_WALKPHOTOS"] { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { walkDemo(mode, photos: dir, app) } }
        if env["BA_PAYWALL"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { app.showPaywall = true } }
        if let out = env["BA_TRAITS"] {   // which size classes each screen reports (the Duo, iPad split view)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                let lines = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.map { w in
                    "\(w.bounds.size) h=\(w.traitCollection.horizontalSizeClass.rawValue) v=\(w.traitCollection.verticalSizeClass.rawValue) safe=\(w.safeAreaInsets)"
                }
                try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
            }
        }
        if env["BA_ONBOARD"] != nil { UserDefaults.standard.set(false, forKey: "onboarded") }
        if env["BA_HEROREVIEW"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { app.showHeroReview = true } }
        if env["BA_DESIGN"] != nil || env["BA_STREAKMARKS"] != nil { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { app.showDesign = true } }
        if let out = env["BA_RANGETEST"] { rangeTest(out) }
        if let dir = env["BA_MELTEST"] { melTest(dir) }
        if let dir = env["BA_SOUNDTEST"] { Task.detached { await soundTest(dir) } }
        if let out = env["BA_BACKUPTEST"] { DispatchQueue.main.async { MainActor.assumeIsolated { backupTest(out) } } }
        if let file = env["BA_RESTORE"], let data = FileManager.default.contents(atPath: file) { restoreTest(data, report: file + ".result") }
        if let dir = env["BA_SELFTEST"] { Task.detached { await selfTest(dir) } }
    }

    /// BA_WALKDEMO=past: a finished walk along the Provo River with eight birds; =live: one under way with five;
    /// =summary: the past walk's trip card as it plays the first time. Photos from BA_WALKPHOTOS (named by species).
    @MainActor static func walkDemo(_ mode: String, photos dir: String, _ app: AppModel) {
        let ctx = BirdAssistApp.container.mainContext
        func slug(_ common: String) -> String? { Catalog.shared.species.first { $0.common == common }?.slug }
        func photo(_ common: String) -> Data? {
            guard let img = UIImage(contentsOfFile: dir + "/" + common + ".jpg")?.uprightCapped(1200), let cg = img.cgImage else { return nil }
            let s = min(cg.width, cg.height)
            return cg.cropping(to: CGRect(x: (cg.width - s) / 2, y: (cg.height - s) / 2, width: s, height: s)).map { UIImage(cgImage: BirdModels.resized($0, to: 448)).jpegData(compressionQuality: 0.8) } ?? nil
        }
        // a loop along a river trail: wobbling out and back
        func route(n: Int, start: Date, minutes: Double) -> [RoutePoint] {
            (0..<n).map { i in
                let t = Double(i) / Double(n - 1), a = t * .pi * 2
                let lat = 40.2655 + 0.0062 * sin(a) + 0.0009 * sin(a * 5), lon = -111.6545 + 0.0105 * (1 - cos(a)) / 2 + 0.0011 * sin(a * 3)
                return RoutePoint(lat: lat, lon: lon, t: (start + t * minutes * 60).timeIntervalSince1970)
            }
        }
        let birds: [(String, Bool, String)] = [("Black-billed Magpie", false, "photo"), ("American Goldfinch", true, "photo"), ("Cedar Waxwing", true, "photo"),
                                               ("Song Sparrow", false, "sound"), ("California Quail", false, "photo"), ("Brewer's Blackbird", true, "photo"),
                                               ("American Wigeon", false, "photo"), ("Bald Eagle", true, "photo")]
        if mode == "live" {
            if WalkTracker.shared.active { WalkTracker.shared.end(discard: true) }
            WalkTracker.shared.start()
            WalkTracker.shared.walk?.title = ProcessInfo.processInfo.environment["BA_WALKTITLE"] ?? "Morning walk"
            let r = route(n: 160, start: .now - 38 * 60, minutes: 38).prefix(95)
            WalkTracker.shared.debugSet(route: Array(r), meters: 1890, startedAgo: 38 * 60)
            for (i, b) in birds.prefix(5).enumerated() {
                guard let sl = slug(b.0) else { continue }
                let kind = env("BA_WALKALLPHOTO") ? "photo" : b.2   // all with photos: no species pictures needing credit
                WalkTracker.shared.add(slug: sl, kind: kind, prob: [0.97, 0.91, 0.88, 0.74, 0.95][i], lifer: b.1, photo: kind == "sound" ? nil : photo(b.0))
                if let s = WalkTracker.shared.walk?.sightings.first(where: { $0.slug == sl }) {
                    s.time = Calendar.current.date(bySettingHour: 9, minute: 41, second: 0, of: .now)! - Double(36 - i * 7) * 60   // matches the 9:41 status bar
                    let p = r[min(r.count - 1, (i * 19) + 8)]; s.lat = p.lat; s.lon = p.lon
                }
            }
            try? ctx.save()
            if env("BA_WALKOPEN") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { app.showWalk = true } }
            return
        }
        let start = Calendar.current.date(bySettingHour: 7, minute: 42, second: 0, of: .now - 86400 * 2)!
        let w = Walk(place: "Provo, Utah"); w.start = start; w.end = start + 84 * 60; w.title = "Morning walk"
        let r = route(n: 220, start: start, minutes: 84)
        w.route = r; w.meters = 4.1 * 1609.344
        ctx.insert(w)
        for (i, b) in birds.enumerated() {
            guard let sl = slug(b.0) else { continue }
            let p = r[(i * 26 + 10) % r.count]
            let s = WalkSighting(slug: sl, kind: b.2, prob: 0.9, lifer: b.1, photo: b.2 == "sound" ? nil : photo(b.0), at: .init(latitude: p.lat, longitude: p.lon))
            s.time = start + Double(i * 10 + 4) * 60
            ctx.insert(s); s.walk = w
        }
        try? ctx.save()
        if mode == "summary" { app.walkSummary = w }
        Task {   // the share image both ways, for a look at it
            let map = await TripCardMaker.map(w), ref = await TripCardMaker.referencePhotos(w.species.prefix(6).map(\.slug))
            for p in TripPhotos.allCases {
                if let png = TripCardMaker.render(w, map: map, photos: p, reference: ref)?.pngData() {
                    try? png.write(to: URL(fileURLWithPath: dir + "/../tripcard-\(p.rawValue).png"))
                }
            }
        }
        if mode == "folder" { app.showWalks = true }
    }

    private static func env(_ k: String) -> Bool { ProcessInfo.processInfo.environment[k] != nil }

    static func probe(_ dir: String) {
        let url = Bundle.main.url(forResource: "BirdPhoto", withExtension: "mlmodelc")!
        for units in [MLComputeUnits.cpuOnly, .all] {
            let cfg = MLModelConfiguration(); cfg.computeUnits = units
            guard let m = try? MLModel(contentsOf: url, configuration: cfg),
                  let img = UIImage(contentsOfFile: dir + "/American Avocet.jpg")?.cgImage else { print("PROBE no model/img"); continue }
            let c = m.modelDescription.inputDescriptionsByName["image"]!.imageConstraint!
            let v = try! MLFeatureValue(cgImage: BirdModels.resized(img, to: 224), constraint: c)
            let out = try! m.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": v]))
            let a = out.featureValue(for: "logits")!.multiArrayValue!
            let f = a.floats()
            let line = ("PROBE units \(units.rawValue) fmt \(c.pixelFormatType) type \(a.dataType.rawValue) shape \(a.shape) strides \(a.strides) min \(f.min()!) max \(f.max()!) first \(f.prefix(4))\n")
            if let h = FileHandle(forWritingAtPath: dir + "/../probe.txt") { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); h.closeFile() }
            else { try? line.write(toFile: dir + "/../probe.txt", atomically: true, encoding: .utf8) }
        }
    }

    /// Same six cases as range js_test.mjs, same output format, to diff against the web filter.
    static func rangeTest(_ out: String) {
        let n = 829, raw = (0..<n).map { Double((($0 * 7919) % n) + 1) }, s = raw.reduce(0, +), probs = raw.map { $0 / s }
        let cases: [(Double?, Double?, Int)] = [(40.23, -111.66, 10), (32.2, -110.9, 1), (19.7, -155.1, 6), (40.7, -74.0, 0), (nil, nil, 5), (64.8, -147.7, 7)]
        let f = RangeFilter.shared
        var lines: [String] = []
        for (lat, lon, month) in cases {
            let r = f.apply(probs, month: month, lat: lat, lon: lon)
            let top = r.probs.enumerated().sorted { $0.element > $1.element }.prefix(5).map { "\($0.offset):\(String(format: "%.8f", $0.element))" }.joined(separator: " ")
            let common = lat != nil ? (f.common(lat: lat!, lon: lon!, month: max(month, 1), n: 10) ?? []).map(String.init).joined(separator: ",") : "-"
            let rar = lat != nil ? [0, 3, 100, 500, 828].map { f.rarity(lat: lat, lon: lon, month: max(month, 1), species: $0)?.rawValue ?? "null" }.joined(separator: ",") : "-"
            let fmt = { (v: Double?) in v.map { $0 == $0.rounded() ? String(Int($0)) : String($0) } ?? "null" }
            lines.append("\(fmt(lat)),\(fmt(lon)),\(month) tuned=\(r.tuned?.rawValue ?? "null") top=\(top) common=\(common) rarity=\(rar)")
        }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }

    /// The app's own walks and life list, backed up each way and restored into a throwaway store.
    @MainActor static func backupTest(_ out: String) {
        let ctx = BirdAssistApp.container.mainContext
        var lines: [String] = []
        for (life, walks) in [(true, true), (true, false), (false, true)] {
            let data = try! JSONEncoder().encode(Backup.make(ctx, life: life, walks: walks))
            let c = try! ModelContainer(for: LifeEntry.self, SightingDay.self, ScanRecord.self, Walk.self, WalkSighting.self, MapSighting.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
            let t = ModelContext(c)
            let r = try! Backup.restore(data, into: t), again = try! Backup.restore(data, into: t)
            let ws = (try? t.fetch(FetchDescriptor<Walk>())) ?? []
            lines.append("life=\(life) walks=\(walks) bytes=\(data.count) added=\(r.added) walksAdded=\(r.walks) walksNow=\(ws.count) sightings=\(ws.map(\.sightings.count).reduce(0, +)) photos=\(ws.flatMap(\.sightings).filter { $0.photo != nil }.count) routePts=\(ws.map(\.route.count).reduce(0, +)) | again walks=\(again.walks)")
        }
        let src = (try? ctx.fetch(FetchDescriptor<Walk>(predicate: #Predicate { $0.end != nil }))) ?? []
        lines.append("source walks=\(src.count) sightings=\(src.map(\.sightings.count).reduce(0, +))")
        try? (lines.joined(separator: "\n") + "\n").write(toFile: out, atomically: true, encoding: .utf8)
    }

    /// Restores a backup file into a throwaway in-memory store and writes what happened next to the file.
    static func restoreTest(_ data: Data, report: String) {
        let container = try! ModelContainer(for: LifeEntry.self, SightingDay.self, ScanRecord.self, Walk.self, WalkSighting.self, MapSighting.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let ctx = ModelContext(container)
        let line: String
        do {
            let r = try Backup.restore(data, into: ctx)
            let n = (try? ctx.fetchCount(FetchDescriptor<LifeEntry>())) ?? -1
            let days = (try? ctx.fetchCount(FetchDescriptor<SightingDay>())) ?? -1
            let again = try Backup.restore(data, into: ctx)   // restoring twice must not duplicate anything
            let n2 = (try? ctx.fetchCount(FetchDescriptor<LifeEntry>())) ?? -1
            let round = try Backup.restore(JSONEncoder().encode(Backup.make(ctx)), into: ctx)   // our own export restores cleanly
            line = "pro=\(Pro.shared.isPro) added=\(r.added) heldBack=\(r.heldBack) entries=\(n) days=\(days) | second restore added=\(again.added) entries=\(n2) | own export re-restore added=\(round.added)"
        } catch { line = "error \(error)" }
        try? (line + "\n").write(toFile: report, atomically: true, encoding: .utf8)
    }

    /// For each NN.f32 (mono 32 kHz samples from Python's mel.decode) write NN.swift.u8: SoundID.logmel's 0-255 values.
    static func melTest(_ dir: String) {
        for f in ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter({ $0.hasSuffix(".f32") }) {
            let data = FileManager.default.contents(atPath: dir + "/" + f)!
            let pcm = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            let (q, _) = SoundID.shared.logmel(pcm)
            FileManager.default.createFile(atPath: dir + "/" + f.replacingOccurrences(of: ".f32", with: ".swift.u8"), contents: Data(q))
        }
        FileManager.default.createFile(atPath: dir + "/done", contents: Data())
    }

    /// The whole Swift path on real files (AVFoundation decode, first 15 s, no place or month, as an upload):
    /// writes file<TAB>top-1<TAB>prob per line to ../sound_selftest.txt.
    static func soundTest(_ dir: String) async {
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { f in [".m4a", ".mp3", ".wav"].contains { f.hasSuffix($0) } }.sorted()
        var lines: [String] = []
        for f in files {
            guard let pcm = try? AudioIO.decode(URL(fileURLWithPath: dir + "/" + f), maxSeconds: SoundID.listenMax),
                  let r = try? await SoundID.shared.identify(pcm, month: 0, lat: nil, lon: nil), let top = r.guesses.first else { lines.append("\(f)\tERROR"); continue }
            lines.append("\(f)\t\(Catalog.shared[top.slug]?.common ?? top.slug)\t\(String(format: "%.3f", top.prob))\t\(r.ms)ms")
        }
        try? (lines.joined(separator: "\n") + "\n").write(toFile: dir + "/../sound_selftest.txt", atomically: true, encoding: .utf8)
    }

    static func selfTest(_ dir: String) async {
        probe(dir)
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".jpg") }.sorted()
        var right = 0, total = 0, lines: [String] = []
        for f in files {
            guard let img = UIImage(contentsOfFile: dir + "/" + f)?.uprightCapped(4096), let cg = img.cgImage else { continue }
            let s = min(cg.width, cg.height)
            guard let sq = cg.cropping(to: CGRect(x: (cg.width - s) / 2, y: (cg.height - s) / 2, width: s, height: s)),
                  let r = try? await BirdModels.shared.identify(sq) else { continue }
            let best = r.probs.indices.max { r.probs[$0] < r.probs[$1] }!
            let name = Catalog.shared.species[best].common
            let truth = String(f.dropLast(4))
            total += 1; if name == truth { right += 1 }
            lines.append("\(f)\t\(name)\t\(String(format: "%.3f", r.probs[best]))")
        }
        let report = lines.joined(separator: "\n") + "\nSELFTEST top1 \(right)/\(total)\n"
        try? report.write(toFile: dir + "/../swift_selftest.txt", atomically: true, encoding: .utf8)
        print(report)
    }
}
#endif
