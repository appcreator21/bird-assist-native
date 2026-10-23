import AppIntents
import ImageIO
import SwiftUI
import WidgetKit

// Bird Assist widgets. Data comes from the App Group the app publishes to (WidgetData.swift); photos and the species
// list are read from the app's own Media.bundle (the widget extension lives inside the app).
//   Bird walk   small · medium · large · lock screen (WalkWidget.swift)
//   Life list   (off for now) small · medium · large · lock screen
//   Quick start small · medium        + a Control Center / Lock Screen button ("Identify a bird")
//   Streak      small · lock screen
//   Today's challenge  small · medium

@main
struct BirdAssistWidgets: WidgetBundle {
    var body: some Widget {
        BirdWalkWidget()          // LifeListWidget is kept below but off for now
        QuickStartWidget()
        StreakWidget()
        BirdOfTheDayWidget()
        IdentifyControl()
        WalkLiveActivity()
    }
}

// MARK: look

private let gold = Color(red: 0xEA / 255, green: 0xB5 / 255, blue: 0x4D / 255)
private let goldLight = Color(red: 0xFF / 255, green: 0xE2 / 255, blue: 0x96 / 255)
private let goldDeep = Color(red: 0xC9 / 255, green: 0x8F / 255, blue: 0x24 / 255)
private let goldInk = Color(red: 0x1D / 255, green: 0x14 / 255, blue: 0)
private let bg = Color(red: 0x0A / 255, green: 0x0D / 255, blue: 0x0B / 255)
private let surface = Color(red: 0x14 / 255, green: 0x1A / 255, blue: 0x16 / 255)
private let ink = Color(red: 0xF4 / 255, green: 0xEF / 255, blue: 0xE4 / 255)
private let muted = Color(red: 0x9A / 255, green: 0xA6 / 255, blue: 0x9F / 255)
private let goldGradient = LinearGradient(colors: [goldLight, gold, goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing)

/// The app's dark green-black, with a faint gold glow in one corner.
private var widgetBackground: some View {
    ZStack {
        bg
        RadialGradient(colors: [gold.opacity(0.14), .clear], center: .topTrailing, startRadius: 0, endRadius: 220)
    }
}

private struct Eyebrow: View {
    let text: String
    var body: some View { Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.3).foregroundStyle(gold) }
}

/// A gold arc on a faint track.
private struct Ring: View {
    let progress: Double
    var width: CGFloat = 6
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: width)
            Circle().trim(from: 0, to: max(0.02, min(1, progress))).stroke(goldGradient, style: StrokeStyle(lineWidth: width, lineCap: .round)).rotationEffect(.degrees(-90))
        }
    }
}

// MARK: shared data

enum Shared {
    static let defaults = UserDefaults(suiteName: "group.com.matthuber.birdassist")
    /// Bird Assist.app (the widget extension sits in its PlugIns folder) / Media.bundle
    static let media = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().appending(path: "Media.bundle")
    static let total = 829
    static let milestones = [1, 5, 10, 25, 50, 75, 100, 150, 200, 300, 400, 500, 650, 829]

    static func dayKey(_ d: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func date(_ key: String) -> Date? { let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.date(from: key) }

    /// Days in a row with a sighting, ending today (or yesterday when nothing is logged yet today), as the app counts.
    static func streak(at date: Date) -> (count: Int, atRisk: Bool) {
        let set = Set(defaults?.stringArray(forKey: "days") ?? [])
        var d = date
        let today = set.contains(dayKey(d))
        if !today { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while set.contains(dayKey(d)) { n += 1; d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        return (n, n > 0 && !today)
    }

    static var lifeCount: Int { defaults?.integer(forKey: "lifeCount") ?? 0 }
    static func next(after n: Int) -> Int { milestones.first { $0 > n } ?? total }
    static func previous(_ n: Int) -> Int { milestones.last { $0 <= n } ?? 0 }
    /// Progress from the last milestone to the next one (what the app's life list ring shows).
    static var milestoneProgress: Double {
        let n = lifeCount, p = previous(n), x = next(after: n)
        return Double(n - p) / Double(max(1, x - p))
    }

    struct Bird { let slug: String; let common: String; let thumb: String; let img: String }
    static let species: [Bird] = {
        struct F: Decodable { let species: [S] }
        struct S: Decodable { let slug: String; let common: String; let thumb: String; let img: String }
        guard let data = try? Data(contentsOf: media.appending(path: "species.json")), let f = try? JSONDecoder().decode(F.self, from: data) else { return [] }
        return f.species.map { Bird(slug: $0.slug, common: $0.common, thumb: $0.thumb, img: $0.img) }
    }()
    static let bySlug = Dictionary(uniqueKeysWithValues: species.map { ($0.slug, $0) })

    /// The newest birds on the life list, with the day each was first seen.
    static var newest: [(bird: Bird, first: Date?)] {
        (defaults?.stringArray(forKey: "newest") ?? []).compactMap { line in
            let parts = line.split(separator: "|").map(String.init)
            guard let b = bySlug[parts[0]] else { return nil }
            return (b, parts.count > 1 ? date(parts[1]) : nil)
        }
    }

    /// The day's bird: a cheap hash of the date, identical to Catalog.dailyBird in the app and dailyBird() on the web.
    static func dailyBird(_ date: Date) -> Bird? {
        guard !species.isEmpty else { return nil }
        var seed: UInt32 = 7
        for c in dayKey(date).unicodeScalars { seed = seed &* 31 &+ c.value }
        return species[Int(seed % UInt32(species.count))]
    }

    static func lastSeen(_ slug: String) -> String? { (defaults?.dictionary(forKey: "lastSeen") as? [String: String])?[slug] }

    /// A photo from Media.bundle, decoded small (widgets have a tight memory limit).
    static func image(_ path: String, maxPixels: Int) -> UIImage? {
        var p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        if p.hasPrefix("birds/t/") { p = "birds/" + p.dropFirst(8) }   // thumbnails aren't shipped: decode the main photo small
        let url = media.appending(path: p) as CFURL
        guard let src = CGImageSourceCreateWithURL(url, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}

private func link(_ path: String) -> URL { URL(string: "birdassist://\(path)")! }

/// A bird photo filling its frame, or a quiet placeholder.
private struct Photo: View {
    let path: String
    var px = 300
    var body: some View {
        if let img = Shared.image(path, maxPixels: px) { Image(uiImage: img).resizable().scaledToFill() }
        else { surface }
    }
}

/// A timeline that changes at 7 pm (the streak turns "at risk") and at midnight (a new day, a new bird).
struct DayEntry: TimelineEntry { let date: Date }
struct DayProvider: TimelineProvider {
    func placeholder(in context: Context) -> DayEntry { DayEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (DayEntry) -> Void) { completion(DayEntry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<DayEntry>) -> Void) {
        let cal = Calendar.current, now = Date.now
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        let evening = cal.date(bySettingHour: 19, minute: 0, second: 0, of: now)!
        var dates = [now]
        if evening > now { dates.append(evening) }
        dates.append(midnight)
        completion(Timeline(entries: dates.map(DayEntry.init), policy: .after(midnight)))
    }
}

// MARK: life list

struct LifeListWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "lifeList", provider: DayProvider()) { entry in LifeListView(entry: entry) }
            .configurationDisplayName("Life list")
            .description("Your birds, your newest finds and the next milestone.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct LifeListView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    private var n: Int { Shared.lifeCount }

    var body: some View {
        switch family {
        case .accessoryInline:
            let s = Shared.streak(at: entry.date).count
            Label(s > 1 ? "\(n) birds · \(s)-day streak" : "\(n) birds on your list", systemImage: "bird.fill")
        case .accessoryCircular:
            Gauge(value: Shared.milestoneProgress) {
                Image(systemName: "bird.fill")
            } currentValueLabel: {
                Text("\(n)").font(.system(size: 18, weight: .bold, design: .rounded))
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
            .widgetURL(link("list"))
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Label("Life list", systemImage: "bird.fill").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text("\(n) bird\(n == 1 ? "" : "s")").font(.system(size: 19, weight: .bold, design: .rounded))
                Gauge(value: Shared.milestoneProgress) { EmptyView() }.gaugeStyle(.accessoryLinearCapacity)
            }
            .containerBackground(for: .widget) { Color.clear }
            .widgetURL(link("list"))
        case .systemMedium: medium
        case .systemLarge: large
        default: small
        }
    }

    /// The number inside a thick gold ring (progress to the next milestone), like Fitness.
    private func ringCount(_ size: CGFloat, width: CGFloat) -> some View {
        ZStack {
            Ring(progress: Shared.milestoneProgress, width: width)
            VStack(spacing: -1) {
                Text("\(n)").font(.system(size: size * 0.3, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(ink).minimumScaleFactor(0.5)
                Text(n == 1 ? "BIRD" : "BIRDS").font(.system(size: size * 0.085, weight: .semibold, design: .rounded)).tracking(0.8).foregroundStyle(muted)
            }
            .padding(width + 4)
        }
        .frame(width: size, height: size)
    }

    private var small: some View {
        ringCount(132, width: 14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .containerBackground(for: .widget) { bg }
            .widgetURL(link("list"))
    }

    private var medium: some View {
        HStack(spacing: 16) {
            ringCount(128, width: 13)
            let birds = Array(Shared.newest.prefix(4))
            if birds.isEmpty { empty } else { grid(birds, columns: 2, gap: 6) }
        }
        .containerBackground(for: .widget) { bg }
        .widgetURL(link("list"))
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 16) {
                ringCount(96, width: 10)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Life list").font(.system(size: 20, weight: .bold, design: .rounded)).foregroundStyle(ink)
                    Text("Newest finds").font(.system(size: 13, weight: .medium)).foregroundStyle(muted)
                    let s = Shared.streak(at: entry.date)
                    if s.count > 0 {
                        Label("\(s.count)-day streak", systemImage: "sun.horizon.fill").font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(gold).padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
            }
            let birds = Array(Shared.newest.prefix(6))
            if birds.isEmpty { empty.frame(maxHeight: .infinity) } else { grid(birds, columns: 3, gap: 6) }
        }
        .containerBackground(for: .widget) { bg }
        .widgetURL(link("list"))
    }

    /// Photo grid filling the space it is given, tiles of exact size, name on each.
    private func grid(_ birds: [(bird: Shared.Bird, first: Date?)], columns: Int, gap: CGFloat) -> some View {
        GeometryReader { g in
            let rows = Int(ceil(Double(birds.count) / Double(columns)))
            let w = (g.size.width - gap * CGFloat(columns - 1)) / CGFloat(columns)
            let h = (g.size.height - gap * CGFloat(rows - 1)) / CGFloat(rows)
            VStack(spacing: gap) {
                ForEach(0..<rows, id: \.self) { r in
                    HStack(spacing: gap) {
                        ForEach(birds.indices.filter { $0 / columns == r }, id: \.self) { i in
                            Link(destination: link("species/\(birds[i].bird.slug)")) { tile(birds[i].bird, first: birds[i].first, width: w, height: h) }
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
        }
    }

    /// A photo tile of an exact size (widgets don't clip overflowing photos reliably, so nothing is left to stretch).
    private func tile(_ b: Shared.Bird, first: Date?, width: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .bottomLeading) {
            Photo(path: b.thumb, px: 260).frame(width: width, height: height).clipped()
            LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .bottom, endPoint: .center)
            VStack(alignment: .leading, spacing: 0) {
                Text(b.common).font(.system(size: 10, weight: .semibold, design: .rounded)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// n tiles side by side, exactly filling the width.
    private func row(_ birds: [(bird: Shared.Bird, first: Date?)], height: CGFloat? = nil) -> some View {
        GeometryReader { g in
            let gap: CGFloat = 8, w = (g.size.width - gap * 2) / 3, h = height ?? g.size.height
            HStack(spacing: gap) {
                ForEach(birds, id: \.bird.slug) { item in
                    Link(destination: link("species/\(item.bird.slug)")) { tile(item.bird, first: item.first, width: w, height: h) }
                }
                Spacer(minLength: 0)
            }
        }
        .frame(height: height)
    }

    private var empty: some View {
        VStack(spacing: 6) {
            Image(systemName: "camera.viewfinder").font(.system(size: 26, weight: .semibold)).foregroundStyle(gold)
            Text("Your first birds will show here").font(.system(size: 12)).foregroundStyle(muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: quick start

struct QuickStartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "quickStart", provider: DayProvider()) { entry in QuickStartView(entry: entry) }
            .configurationDisplayName("Quick start")
            .description("Identify a bird by photo or sound in one tap.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct QuickStartView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        if family == .systemMedium {
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                GridRow { action("Photo ID", "camera.fill", "photo"); action("Sound ID", "waveform", "listen") }
                GridRow { action("Your photos", "photo.stack.fill", "photoscan"); action("Bird walk", "figure.walk", "walk") }
            }
            .containerBackground(for: .widget) { bg }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                BirdMark().frame(width: 50, height: 50)
                Spacer()
                Text("Identify a bird").font(.system(size: 17, weight: .semibold, design: .serif)).foregroundStyle(ink)
                Text("Photo or sound").font(.system(size: 12)).foregroundStyle(muted)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { widgetBackground }
            .widgetURL(link("photo"))
        }
    }

    /// A Shortcuts-style tile: icon top-left, name bottom-left, on soft gray.
    private func action(_ title: String, _ symbol: String, _ path: String) -> some View {
        Link(destination: link(path)) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(gold)
                Spacer(minLength: 2)
                Text(title).font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(0.09)))
        }
    }
}

/// The app icon's mark: the gold bird inside grey corner brackets (www/icons/icon.svg).
struct BirdMark: View {
    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 100
            ctx.scaleBy(x: k, y: k)
            var corner = Path()
            corner.move(to: CGPoint(x: 21, y: 34)); corner.addLine(to: CGPoint(x: 21, y: 27))
            corner.addArc(center: CGPoint(x: 27, y: 27), radius: 6, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
            corner.addLine(to: CGPoint(x: 34, y: 21))
            var brackets = Path()
            for t in 0..<4 { brackets.addPath(corner, transform: CGAffineTransform(translationX: 50, y: 50).rotated(by: CGFloat(t) * .pi / 2).translatedBy(x: -50, y: -50)) }
            ctx.stroke(brackets, with: .color(Color(red: 0.56, green: 0.55, blue: 0.52)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
            var p = Path()
            p.move(to: CGPoint(x: 80, y: 40))
            p.addCurve(to: CGPoint(x: 62.5, y: 36), control1: CGPoint(x: 75, y: 34.5), control2: CGPoint(x: 68, y: 33.5))
            p.addCurve(to: CGPoint(x: 35, y: 7), control1: CGPoint(x: 57, y: 27), control2: CGPoint(x: 49, y: 15))
            p.addCurve(to: CGPoint(x: 45.5, y: 42.5), control1: CGPoint(x: 40, y: 20), control2: CGPoint(x: 43.5, y: 32))
            p.addCurve(to: CGPoint(x: 11, y: 61.5), control1: CGPoint(x: 36, y: 45.5), control2: CGPoint(x: 25, y: 51))
            p.addCurve(to: CGPoint(x: 43.5, y: 55.5), control1: CGPoint(x: 24, y: 59), control2: CGPoint(x: 35, y: 57.5))
            p.addCurve(to: CGPoint(x: 53, y: 93), control1: CGPoint(x: 43.5, y: 67), control2: CGPoint(x: 46, y: 79))
            p.addCurve(to: CGPoint(x: 64, y: 51.5), control1: CGPoint(x: 56.5, y: 78), control2: CGPoint(x: 60.5, y: 64))
            p.addCurve(to: CGPoint(x: 80, y: 40), control1: CGPoint(x: 70.5, y: 49.5), control2: CGPoint(x: 76, y: 45.5))
            p.closeSubpath()
            ctx.fill(p, with: .linearGradient(Gradient(colors: [goldLight, Color(red: 0.84, green: 0.56, blue: 0.12)]), startPoint: CGPoint(x: 20, y: 0), endPoint: CGPoint(x: 70, y: 100)))
        }
    }
}

/// Control Center, the Lock Screen and the Action button: one tap to the camera.
struct IdentifyControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.matthuber.birdassist.app.identify") {
            ControlWidgetButton(action: OpenURLIntent(link("camera"))) {
                Label("Identify a bird", systemImage: "bird.fill")
            }
        }
        .displayName("Identify a bird")
        .description("Open Bird Assist's camera.")
    }
}

// MARK: streak

struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "streak", provider: DayProvider()) { entry in StreakView(entry: entry) }
            .configurationDisplayName("Streak")
            .description("Days in a row you've logged a bird.")
            .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryCircular])
    }
}

struct StreakView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let s = Shared.streak(at: entry.date)
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "sun.horizon.fill").font(.system(size: 13)).widgetAccentable()
                Text("\(s.count)").font(.system(size: 20, weight: .bold, design: .rounded))
            }
            .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("\(s.count)-day streak", systemImage: "sun.horizon.fill").font(.system(size: 15, weight: .semibold)).widgetAccentable()
                Text(s.count == 0 ? "Log a bird to start one" : s.atRisk ? "Log a bird today to keep it" : "Today's bird is logged")
                    .font(.system(size: 13))
            }
            .containerBackground(for: .widget) { Color.clear }
        default:
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 5) {
                    Image(systemName: "sun.horizon.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(goldGradient)
                    Text("Streak").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(ink)
                }
                Spacer(minLength: 0)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(s.count)").font(.system(size: 46, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(ink)
                    Text(s.count == 1 ? "day" : "days").font(.system(size: 15, weight: .semibold, design: .rounded)).foregroundStyle(muted)
                }
                Text(s.count == 0 ? "Log a bird to start" : s.atRisk ? "Ends tonight" : "Logged today")
                    .font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(s.atRisk ? gold : muted)
                Spacer(minLength: 0)
                WeekDots(date: entry.date)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .containerBackground(for: .widget) { bg }
            .widgetURL(link(s.atRisk ? "photo" : "list"))
        }
    }
}

/// This week, Monday to Sunday (or the locale's first day): gold for a day with a bird, a ring for today.
struct WeekDots: View {
    let date: Date
    var body: some View {
        let cal = Calendar.current, start = cal.dateInterval(of: .weekOfYear, for: date)!.start
        let set = Set(Shared.defaults?.stringArray(forKey: "days") ?? [])
        HStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: start)!
                let on = set.contains(Shared.dayKey(d)), today = cal.isDate(d, inSameDayAs: date)
                VStack(spacing: 3) {
                    Text(d.formatted(.dateTime.weekday(.narrow))).font(.system(size: 9, weight: .semibold, design: .rounded)).foregroundStyle(today ? gold : muted)
                    Circle().fill(on ? AnyShapeStyle(goldGradient) : AnyShapeStyle(Color.white.opacity(0.12)))
                        .overlay { if today && !on { Circle().strokeBorder(gold, lineWidth: 1.2) } }
                        .frame(width: 12, height: 12)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: bird of the day

struct BirdOfTheDayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "birdOfTheDay", provider: DayProvider()) { entry in BirdOfTheDayView(entry: entry) }
            .configurationDisplayName("Today's challenge")
            .description("The bird of the day. Find it to complete the challenge.")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}

struct BirdOfTheDayView: View {
    let entry: DayEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let bird = Shared.dailyBird(entry.date)
        let found = bird.flatMap { Shared.lastSeen($0.slug) } == Shared.dayKey(entry.date)
        let onList = bird.flatMap { Shared.lastSeen($0.slug) } != nil
        VStack(alignment: .leading, spacing: 2) {
            Spacer()
            Text(found ? "FOUND TODAY" : onList ? "BIRD OF THE DAY" : "TODAY'S CHALLENGE")
                .font(.system(size: 10, weight: .bold)).tracking(1.4).foregroundStyle(gold)
            Text(bird?.common ?? "Bird Assist").font(.system(size: family == .systemSmall ? 17 : 22, weight: .semibold, design: .serif))
                .foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            ZStack {
                bg
                if let bird { Photo(path: family == .systemSmall ? bird.thumb : bird.img, px: family == .systemSmall ? 420 : 700) }
                LinearGradient(colors: [.black.opacity(0.8), .clear], startPoint: .bottom, endPoint: .center)
            }
        }
        .widgetURL(link("species/\(bird?.slug ?? "")"))
    }
}

// MARK: previews (Xcode canvas)

#Preview("Life list", as: .systemMedium) { LifeListWidget() } timeline: { DayEntry(date: .now) }
#Preview("Quick start", as: .systemMedium) { QuickStartWidget() } timeline: { DayEntry(date: .now) }
#Preview("Lock", as: .accessoryRectangular) { LifeListWidget() } timeline: { DayEntry(date: .now) }
