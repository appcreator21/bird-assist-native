import SwiftUI
import WidgetKit

// The Bird walk widget: the walk under way (live time, species, the route so far, a camera button) or the last walk
// on its map, and a way to start one. The app publishes the numbers and map pictures (BirdAssist/Data/WalkWidgetData.swift).
//   small · medium · large · lock screen (circular, rectangular, inline)

private let gold = Color(red: 0xEA / 255, green: 0xB5 / 255, blue: 0x4D / 255)
private let goldLight = Color(red: 0xFF / 255, green: 0xE2 / 255, blue: 0x96 / 255)
private let goldDeep = Color(red: 0xC9 / 255, green: 0x8F / 255, blue: 0x24 / 255)
private let goldInk = Color(red: 0x1D / 255, green: 0x14 / 255, blue: 0)
private let bg = Color(red: 0x0A / 255, green: 0x0D / 255, blue: 0x0B / 255)
private let surface = Color(red: 0x14 / 255, green: 0x1A / 255, blue: 0x16 / 255)
private let ink = Color(red: 0xF4 / 255, green: 0xEF / 255, blue: 0xE4 / 255)
private let muted = Color(red: 0x9A / 255, green: 0xA6 / 255, blue: 0x9F / 255)
private let goldGradient = LinearGradient(colors: [goldLight, gold, goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
private func link(_ path: String) -> URL { URL(string: "birdassist://\(path)")! }

/// The app's published walk data (same shape as WalkWidgetData.Payload).
struct WalkPayload: Codable {
    struct Summary: Codable { var title: String; var start: Date; var end: Date?; var place: String?; var species: Int; var lifers: Int; var meters: Double; var birds: [String] }
    var active: Summary?
    var last: Summary?
    var walks: Int
    var meters: Double
    var species: Int
    var mapVersion: Int

    static var current: WalkPayload? {
        Shared.defaults?.data(forKey: "walkWidget").flatMap { try? JSONDecoder().decode(WalkPayload.self, from: $0) }
    }
    static func map(_ name: String) -> UIImage? {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.matthuber.birdassist") else { return nil }
        return UIImage(contentsOfFile: dir.appending(path: "walkmap-\(name).png").path)
    }
}

struct WalkEntry: TimelineEntry { let date: Date; let data: WalkPayload? }
struct WalkProvider: TimelineProvider {
    func placeholder(in context: Context) -> WalkEntry { WalkEntry(date: .now, data: nil) }
    func getSnapshot(in context: Context, completion: @escaping (WalkEntry) -> Void) { completion(WalkEntry(date: .now, data: .current)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WalkEntry>) -> Void) {
        // the app reloads this whenever a walk changes; an hourly refresh keeps "2 days ago" style dates honest
        completion(Timeline(entries: [WalkEntry(date: .now, data: .current)], policy: .after(.now + 3600)))
    }
}

struct BirdWalkWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "birdWalk", provider: WalkProvider()) { WalkWidgetView(entry: $0) }
            .configurationDisplayName("Bird walk")
            .description("Your walk as it happens, or your last walk on its map. Start a walk in one tap.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

private func miles(_ m: Double) -> String { String(format: m / 1609.344 < 10 ? "%.1f" : "%.0f", m / 1609.344) }
private func minutes(_ s: Summary) -> String {
    let m = Int(((s.end ?? .now).timeIntervalSince(s.start)) / 60)
    return m < 60 ? "\(max(1, m)) min" : "\(m / 60) h \(String(format: "%02d", m % 60))"
}
private typealias Summary = WalkPayload.Summary

struct WalkWidgetView: View {
    let entry: WalkEntry
    @Environment(\.widgetFamily) private var family

    private var data: WalkPayload? { entry.data }
    private var active: Summary? { data?.active }
    private var shown: Summary? { active ?? data?.last }

    var body: some View {
        switch family {
        case .accessoryInline: inline
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        case .systemMedium: medium
        case .systemLarge: large
        default: small
        }
    }

    // MARK: the map behind it all

    private func mapBackground(_ name: String) -> some View {
        ZStack {
            bg
            if let img = WalkPayload.map(name) {
                Image(uiImage: img).resizable().scaledToFill()
            } else {
                RadialGradient(colors: [gold.opacity(0.16), .clear], center: .topTrailing, startRadius: 0, endRadius: 260)
                SketchRoute().stroke(goldGradient, style: StrokeStyle(lineWidth: 4, lineCap: .round)).padding(28).opacity(0.85)
                    .shadow(color: gold.opacity(0.5), radius: 6)
            }
        }
    }

    private var fade: some View {
        LinearGradient(stops: [.init(color: .black.opacity(0.35), location: 0), .init(color: .clear, location: 0.3),
                               .init(color: bg.opacity(0.75), location: 0.62), .init(color: bg.opacity(0.97), location: 1)],
                       startPoint: .top, endPoint: .bottom)
    }

    private func eyebrow(_ live: Bool, _ text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(live ? gold : muted).frame(width: 6, height: 6)
            Text(text.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1.1).foregroundStyle(live ? gold : ink.opacity(0.85))
        }
    }

    private func camera(_ size: CGFloat) -> some View {
        Link(destination: link("walk/photo")) {
            Image(systemName: "camera.fill").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(goldInk)
                .frame(width: size, height: size).background(goldGradient, in: Circle())
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
        }
    }

    private var startPill: some View {
        Link(destination: link("walk")) {
            Label("Start", systemImage: "figure.walk").font(.system(size: 13, weight: .bold)).foregroundStyle(goldInk)
                .padding(.horizontal, 12).padding(.vertical, 7).background(goldGradient, in: Capsule())
        }
    }

    // MARK: small

    private var small: some View {
        ZStack(alignment: .bottomLeading) {
            fade
            VStack(alignment: .leading, spacing: 2) {
                if let a = active {
                    eyebrow(true, "Walking")
                    Text(timerInterval: a.start...Date.distantFuture, countsDown: false).monospacedDigit()
                        .font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text("\(a.species) species · \(miles(a.meters)) mi").font(.system(size: 12, weight: .semibold)).foregroundStyle(gold)
                } else if let l = data?.last {
                    eyebrow(false, l.start.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()))
                    Text(l.title).font(.system(size: 16, weight: .semibold, design: .serif)).foregroundStyle(ink).lineLimit(1)
                    Text("\(l.species) species · \(miles(l.meters)) mi").font(.system(size: 12, weight: .semibold)).foregroundStyle(gold)
                } else {
                    Image(systemName: "figure.walk").font(.system(size: 18, weight: .semibold)).foregroundStyle(gold)
                    Text("Go on a bird walk").font(.system(size: 16, weight: .semibold, design: .serif)).foregroundStyle(ink).lineLimit(2)
                }
            }
            .padding(14)
        }
        .containerBackground(for: .widget) { mapBackground("small") }
        .widgetURL(link("walk"))
    }

    // MARK: medium

    private var medium: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(stops: [.init(color: bg.opacity(0.96), location: 0), .init(color: bg.opacity(0.7), location: 0.42), .init(color: .clear, location: 0.75)],
                           startPoint: .leading, endPoint: .trailing)
            VStack(alignment: .leading, spacing: 3) {
                if let a = active {
                    eyebrow(true, "Walking now")
                    Text(timerInterval: a.start...Date.distantFuture, countsDown: false).monospacedDigit()
                        .font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(ink).frame(maxWidth: 150, alignment: .leading)
                    stats(species: a.species, meters: a.meters, time: nil)
                    faces(a.birds, size: 24).padding(.top, 4)
                } else if let l = data?.last {
                    eyebrow(false, "Last walk · " + l.start.formatted(.dateTime.month(.abbreviated).day()))
                    Text(l.title).font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(ink).lineLimit(1)
                    stats(species: l.species, meters: l.meters, time: minutes(l))
                    faces(l.birds, size: 24).padding(.top, 4)
                } else {
                    eyebrow(false, "Bird walk")
                    Text("Go on a bird walk").font(.system(size: 20, weight: .semibold, design: .serif)).foregroundStyle(ink)
                    Text("Every bird you find, kept with your route.").font(.system(size: 12)).foregroundStyle(muted).frame(maxWidth: 190, alignment: .leading)
                }
            }
            .padding(16)
        }
        .overlay(alignment: .topTrailing) { Group { if active != nil { camera(40) } else { startPill } }.padding(12) }
        .containerBackground(for: .widget) { mapBackground("medium") }
        .widgetURL(link("walk"))
    }

    // MARK: large

    private var large: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let img = WalkPayload.map("large") { Image(uiImage: img).resizable().scaledToFill() }
                    else { mapBackground("none") }
                }
                .frame(height: 210).clipped()
                LinearGradient(colors: [.clear, bg.opacity(0.9)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    if let a = active { eyebrow(true, "Walking now · " + (a.place ?? "")) }
                    else if let l = data?.last { eyebrow(false, "Last walk · " + l.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())) }
                    else { eyebrow(false, "Bird walk") }
                    Text(shown?.title ?? "Go on a bird walk").font(.system(size: 22, weight: .semibold, design: .serif)).foregroundStyle(ink).lineLimit(1)
                }
                .padding(16)
            }
            .frame(height: 210)
            .overlay(alignment: .topTrailing) { Group { if active != nil { camera(44) } else { startPill } }.padding(14) }

            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 0) {
                    if let a = active {
                        big("Time") { Text(timerInterval: a.start...Date.distantFuture, countsDown: false).monospacedDigit() }
                        big("Species") { Text("\(a.species)") }
                        big("Miles") { Text(miles(a.meters)) }
                    } else if let l = data?.last {
                        big("Species") { Text("\(l.species)") }
                        big("Time") { Text(minutes(l)) }
                        big("Miles") { Text(miles(l.meters)) }
                    } else {
                        Text("Every bird you identify on a walk is kept together, with your route and a trip card at the end.")
                            .font(.system(size: 13)).foregroundStyle(muted)
                    }
                }
                if let s = shown, !s.birds.isEmpty { faces(s.birds, size: 34) }
                Spacer(minLength: 0)
                if let d = data, d.walks > 0 {
                    HStack(spacing: 12) {
                        Label("\(d.walks) walk\(d.walks == 1 ? "" : "s")", systemImage: "figure.walk")
                        Label("\(miles(d.meters)) mi", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                        Label("\(d.species) species", systemImage: "bird.fill")
                    }
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(muted).labelStyle(TightWalkLabel())
                }
            }
            .padding(16)
        }
        .containerBackground(for: .widget) { bg }
        .widgetURL(link("walk"))
    }

    private func big<V: View>(_ label: String, @ViewBuilder _ value: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            value().font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label.uppercased()).font(.system(size: 9, weight: .bold)).tracking(1).foregroundStyle(gold)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stats(species: Int, meters: Double, time: String?) -> some View {
        HStack(spacing: 9) {
            Label("\(species)", systemImage: "bird.fill")
            Label("\(miles(meters)) mi", systemImage: "figure.walk")
            if let time { Label(time, systemImage: "clock") }
        }
        .font(.system(size: 12, weight: .semibold)).foregroundStyle(gold).labelStyle(TightWalkLabel())
    }

    /// The walk's birds as overlapping round photos (the species photos shipped with the app).
    private func faces(_ slugs: [String], size: CGFloat) -> some View {
        HStack(spacing: -size * 0.28) {
            ForEach(Array(slugs.prefix(6).enumerated()), id: \.offset) { _, slug in
                if let b = Shared.bySlug[slug], let img = Shared.image(b.thumb, maxPixels: Int(size * 3)) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                        .overlay(Circle().strokeBorder(bg, lineWidth: 2))
                }
            }
        }
    }

    // MARK: lock screen

    private var inline: some View {
        Group {
            if let a = active { Label("Walking · \(a.species) species", systemImage: "figure.walk") }
            else if let d = data, d.walks > 0 { Label("\(d.walks) bird walk\(d.walks == 1 ? "" : "s") · \(miles(d.meters)) mi", systemImage: "figure.walk") }
            else { Label("Start a bird walk", systemImage: "figure.walk") }
        }
        .widgetURL(link("walk"))
    }

    private var circular: some View {
        VStack(spacing: 0) {
            Image(systemName: "figure.walk").font(.system(size: 15, weight: .semibold)).widgetAccentable()
            Text("\(active?.species ?? data?.walks ?? 0)").font(.system(size: 20, weight: .bold, design: .rounded))
            Text(active != nil ? "species" : "walks").font(.system(size: 9, weight: .semibold))
        }
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
        .widgetURL(link("walk"))
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let a = active {
                Label("Bird walk", systemImage: "figure.walk").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text(timerInterval: a.start...Date.distantFuture, countsDown: false).monospacedDigit().font(.system(size: 20, weight: .bold, design: .rounded))
                Text("\(a.species) species · \(miles(a.meters)) mi").font(.system(size: 12))
            } else if let l = data?.last {
                Label("Bird walks", systemImage: "figure.walk").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text(l.title).font(.system(size: 16, weight: .bold, design: .rounded)).lineLimit(1)
                Text("\(l.species) species · \(miles(l.meters)) mi").font(.system(size: 12))
            } else {
                Label("Bird walk", systemImage: "figure.walk").font(.system(size: 12, weight: .semibold)).widgetAccentable()
                Text("Start a walk").font(.system(size: 16, weight: .bold, design: .rounded))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
        .widgetURL(link("walk"))
    }
}

private struct TightWalkLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 3) { configuration.icon; configuration.title } }
}

/// A sketched route for before the first walk (the same curve as the app's placeholder).
private struct SketchRoute: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.78))
        p.addCurve(to: CGPoint(x: r.minX + r.width * 0.55, y: r.minY + r.height * 0.3),
                   control1: CGPoint(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.2), control2: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.62))
        p.addCurve(to: CGPoint(x: r.minX + r.width * 0.88, y: r.minY + r.height * 0.24),
                   control1: CGPoint(x: r.minX + r.width * 0.66, y: r.minY + r.height * 0.05), control2: CGPoint(x: r.minX + r.width * 0.8, y: r.minY + r.height * 0.45))
        return p
    }
}
