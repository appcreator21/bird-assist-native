import MapKit
import SwiftUI

/// A walk on a real map: a dark, muted Apple Maps picture of where it went (MKMapSnapshotter, made on this iPhone
/// and kept in memory), with the gold route and each bird's spot drawn over it by SwiftUI, so the route can draw
/// itself in. A walk without a route (location off) shows the plain gold placeholder instead.
struct WalkMapImage: View {
    let walk: Walk
    var lineWidth: CGFloat = 4
    var dot: CGFloat = 11
    var animate = false
    var showBirdPhotos = false
    var credit = false                 // unused: map snapshots carry Apple's own Maps logo
    @State private var snap: WalkSnapshots.Snap?
    @State private var drawn: CGFloat = 1
    @State private var dots = true

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.baSurface
                if let snap {
                    Image(uiImage: snap.image).resizable().frame(width: g.size.width, height: g.size.height)
                        .transition(.opacity)
                    LinearGradient(colors: [.black.opacity(0.25), .clear, .black.opacity(0.35)], startPoint: .top, endPoint: .bottom)
                    if snap.route.count > 1 {
                        Path { p in p.move(to: snap.route[0]); snap.route.dropFirst().forEach { p.addLine(to: $0) } }
                            .trim(from: 0, to: drawn)
                            .stroke(Color.gold.opacity(0.35), style: StrokeStyle(lineWidth: lineWidth * 2.4, lineCap: .round, lineJoin: .round))
                        Path { p in p.move(to: snap.route[0]); snap.route.dropFirst().forEach { p.addLine(to: $0) } }
                            .trim(from: 0, to: drawn)
                            .stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                            .shadow(color: .gold.opacity(0.6), radius: lineWidth * 1.4)
                        Circle().fill(Color.baInk).frame(width: dot * 0.8, height: dot * 0.8)
                            .overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2)).position(snap.route[0])
                    }
                    ForEach(Array(zip(snap.birds.indices, snap.birds)), id: \.0) { i, q in
                        Group {
                            if showBirdPhotos, i < walk.sightingsWithPlace.count {
                                SightingThumb(sighting: walk.sightingsWithPlace[i]).frame(width: dot * 2.6, height: dot * 2.6).clipShape(Circle())
                                    .overlay(Circle().strokeBorder(Color.gold, lineWidth: 2))
                                    .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                            } else {
                                Circle().fill(Color.gold).frame(width: dot, height: dot)
                                    .overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2.5))
                                    .shadow(color: .gold.opacity(0.7), radius: 5)
                            }
                        }
                        .position(q)
                        .scaleEffect(dots ? 1 : 0.01, anchor: UnitPoint(x: q.x / max(1, g.size.width), y: q.y / max(1, g.size.height)))
                    }
                } else {
                    RouteWithBirds(walk: walk, lineWidth: lineWidth * 0.8, dot: dot * 0.7).padding(lineWidth * 4).opacity(0.7)
                }
            }
            .task(id: "\(walk.id)-\(Int(g.size.width))x\(Int(g.size.height))-\(walk.route.count)-\(walk.sightings.count)") {
                guard g.size.width > 10, walk.route.count > 1 || !walk.sightingsWithPlace.isEmpty else { return }
                let s = await WalkSnapshots.shared.make(walk, size: g.size)
                if animate && snap == nil { drawn = 0; dots = false }
                withAnimation(.easeOut(duration: 0.3)) { snap = s }
                if animate {
                    withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 1.6).delay(0.15)) { drawn = 1 }
                    withAnimation(.spring(response: 0.4, dampingFraction: 0.55).delay(1.4)) { dots = true }
                }
            }
        }
    }
}

extension Walk {
    /// Birds with a known spot, oldest first (the order the map draws them).
    var sightingsWithPlace: [WalkSighting] { sightings.filter { $0.coordinate != nil }.sorted { $0.time < $1.time } }
}

/// Map pictures for walks, made once per size and kept for the session.
@MainActor final class WalkSnapshots {
    static let shared = WalkSnapshots()
    struct Snap { let image: UIImage; let route: [CGPoint]; let birds: [CGPoint] }
    private var cache: [String: Snap] = [:]

    /// `fit`: where in the picture the walk should sit (the share card keeps it clear of its title); centred otherwise.
    func make(_ walk: Walk, size: CGSize, scale: CGFloat? = nil, fit: CGRect? = nil) async -> Snap? {
        let route = walk.route.map(\.coordinate), birds = walk.sightingsWithPlace.compactMap(\.coordinate)
        let key = "\(walk.id)-\(Int(size.width))x\(Int(size.height))@\(scale ?? 0)-\(fit.map { "\($0)" } ?? "")-\(route.count)-\(birds.count)"
        if let hit = cache[key] { return hit }
        let all = route + birds
        guard !all.isEmpty else { return nil }

        // the walk's extent, padded so the line isn't on the edge, never closer in than a few streets
        var rect = MKMapRect.null
        for c in all { let p = MKMapPoint(c); rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0)) }
        let minSide = 900 * MKMapPointsPerMeterAtLatitude(all[0].latitude)
        let w = max(rect.width, minSide), h = max(rect.height, minSide)
        if let fit {   // map points per point, so the walk fills `fit` and the map runs on around it
            let s = max(w / fit.width, h / fit.height)
            rect = MKMapRect(x: rect.midX - fit.midX * s, y: rect.midY - fit.midY * s, width: size.width * s, height: size.height * s)
        } else {
            rect = MKMapRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h).insetBy(dx: -w * 0.18, dy: -h * 0.22)
        }

        let o = MKMapSnapshotter.Options()
        o.mapRect = rect
        o.size = size
        if let scale { o.scale = scale }   // the share card renders at 3x on every device
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        o.pointOfInterestFilter = MKPointOfInterestFilter(including: [.park, .nationalPark, .beach, .campground])
        guard let shot = await MapSnap.take(o) else { return nil }
        let snap = Snap(image: shot.image, route: route.map { shot.point(for: $0) }, birds: birds.map { shot.point(for: $0) })
        cache[key] = snap
        return snap
    }
}

/// The map around a spot (the start card on Home: where a walk would begin), dark and muted. Before the phone
/// knows where it is, a sample park map stands in, so the card is never plain gray.
struct AreaMap: View {
    static let sample = CLLocationCoordinate2D(latitude: 40.7812, longitude: -73.9665)   // Central Park, New York
    static func here() -> CLLocationCoordinate2D { Location.shared.here.map { .init(latitude: $0.lat, longitude: $0.lon) } ?? sample }

    let center: CLLocationCoordinate2D
    var meters: Double = 1400
    @State private var image: UIImage?
    @MainActor private static var cache: [String: UIImage] = [:]   // Home redraws often: keep each picture

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.baSurface
                if let image { Image(uiImage: image).resizable().frame(width: g.size.width, height: g.size.height).transition(.opacity) }
            }
            .task(id: "\(center.latitude),\(center.longitude)-\(Int(g.size.width))") {
                guard g.size.width > 10 else { return }
                let key = String(format: "%.3f,%.3f-%d-%d", center.latitude, center.longitude, Int(g.size.width), Int(meters))
                if let hit = Self.cache[key] { image = hit; return }
                let o = MKMapSnapshotter.Options()
                o.region = MKCoordinateRegion(center: center, latitudinalMeters: meters * g.size.height / g.size.width, longitudinalMeters: meters)
                o.size = g.size
                o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
                o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
                o.pointOfInterestFilter = MKPointOfInterestFilter(including: [.park, .nationalPark, .beach, .campground])
                if let shot = await MapSnap.take(o) {
                    withAnimation(.easeOut(duration: 0.4)) { image = shot.image }
                    if !MapSnap.isBlank(shot.image) { Self.cache[key] = shot.image }
                }
            }
        }
    }
}

/// Map pictures that are never blank: on a first launch the snapshotter can hand back a picture before its street
/// tiles have downloaded (just the empty dark background and the Maps logo). Such a picture is spotted by how flat
/// it is and taken again, a few times, a moment apart.
enum MapSnap {
    static func take(_ o: MKMapSnapshotter.Options, tries: Int = 5) async -> MKMapSnapshotter.Snapshot? {
        var last: MKMapSnapshotter.Snapshot?
        for k in 0..<tries {
            if k > 0 { try? await Task.sleep(for: .seconds(Double(k) * 1.5)) }
            guard let shot = try? await MKMapSnapshotter(options: o).start() else { continue }
            last = shot
            if !isBlank(shot.image) { return shot }
        }
        return last   // still flat after every try: show it anyway; a real map is never thrown away
    }

    /// True when the picture is nearly one flat colour (no streets, parks or labels drawn yet).
    static func isBlank(_ img: UIImage) -> Bool {
        guard let cg = img.cgImage else { return true }
        let n = 96   // fine enough to keep a muted map's thin streets (24 blurred them into one flat colour)
        var px = [UInt8](repeating: 0, count: n * n * 4)
        guard let ctx = CGContext(data: &px, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        ctx.interpolationQuality = .low
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: n, height: n))
        var lum: [Double] = []
        for i in stride(from: 0, to: px.count, by: 4) { lum.append(0.3 * Double(px[i]) + 0.59 * Double(px[i + 1]) + 0.11 * Double(px[i + 2])) }
        let mean = lum.reduce(0, +) / Double(lum.count)
        let sd = sqrt(lum.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(lum.count))
        return sd < 1.2
    }
}
