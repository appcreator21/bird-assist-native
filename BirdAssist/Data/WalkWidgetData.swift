import MapKit
import SwiftData
import UIKit
import WidgetKit

/// What the Bird walk widgets show, published to the App Group (widgets can't open the app's database or run the
/// map snapshotter cheaply): the walk under way or the last one, the totals, and ready-made map pictures with the
/// gold route drawn on, one per widget size. Published when a walk starts, gains a bird, moves on, or ends.
@MainActor enum WalkWidgetData {
    struct Summary: Codable {
        var title: String
        var start: Date
        var end: Date?
        var place: String?
        var species: Int
        var lifers: Int
        var meters: Double
        var birds: [String]              // newest first, up to 6 slugs
    }
    struct Payload: Codable {
        var active: Summary?
        var last: Summary?
        var walks: Int
        var meters: Double
        var species: Int
        var mapVersion: Int              // bumped with each new set of pictures, so the widget reloads them
    }

    /// Widget sizes (points) the pictures are made for: small, medium, large.
    static let sizes: [(name: String, size: CGSize)] = [("small", .init(width: 170, height: 170)), ("medium", .init(width: 364, height: 170)), ("large", .init(width: 364, height: 220))]
    static var folder: URL? { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: WidgetData.group) }

    private static var pending: Task<Void, Never>?
    private static var lastMapKey = ""

    /// Publish soon (several changes in a row become one).
    static func publish() {
        pending?.cancel()
        pending = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled else { return }
            await write()
        }
    }

    private static func summary(_ w: Walk, meters: Double? = nil) -> Summary {
        Summary(title: w.title, start: w.start, end: w.end, place: w.place?.components(separatedBy: ",").first, species: w.species.count,
                lifers: w.lifers, meters: meters ?? w.meters, birds: w.species.prefix(6).map(\.slug))
    }

    private static func write() async {
        guard let d = UserDefaults(suiteName: WidgetData.group) else { return }
        let ctx = BirdAssistApp.container.mainContext
        let done = (try? ctx.fetch(FetchDescriptor<Walk>(predicate: #Predicate { $0.end != nil }, sortBy: [SortDescriptor(\.start, order: .reverse)]))) ?? []
        let tracker = WalkTracker.shared
        let active = tracker.walk
        var p = Payload(active: active.map { summary($0, meters: tracker.meters) }, last: done.first.map { summary($0) }, walks: done.count,
                        meters: done.map(\.meters).reduce(0, +), species: Set(done.flatMap { $0.sightings.map(\.slug) }).count,
                        mapVersion: d.integer(forKey: "walkMapVersion"))

        // the pictures: the walk under way if it has gone anywhere, otherwise the last walk
        let route: [CLLocationCoordinate2D], birds: [CLLocationCoordinate2D]
        if let active, tracker.route.count > 1 || !active.sightingsWithPlace.isEmpty {
            route = tracker.route.map(\.coordinate); birds = active.sightingsWithPlace.compactMap(\.coordinate)
        } else if let last = done.first {
            route = last.route.map(\.coordinate); birds = last.sightingsWithPlace.compactMap(\.coordinate)
        } else { route = []; birds = [] }   // no walks yet: the area, with a sketched route (see render)
        let here = AreaMap.here()
        let key = "\(route.count)-\(birds.count)-\(route.last.map { "\($0.latitude),\($0.longitude)" } ?? String(format: "%.2f,%.2f", here.latitude, here.longitude))"
        if key != lastMapKey, let folder {
            lastMapKey = key
            for (name, size) in sizes {
                let url = folder.appending(path: "walkmap-\(name).png")
                if let img = await render(route: route, birds: birds, size: size, room: name), let png = img.pngData() { try? png.write(to: url) }
                else { try? FileManager.default.removeItem(at: url) }
            }
            p.mapVersion += 1
            d.set(p.mapVersion, forKey: "walkMapVersion")
        }
        d.set(try? JSONEncoder().encode(p), forKey: "walkWidget")
        WidgetCenter.shared.reloadTimelines(ofKind: "birdWalk")
    }

    /// A dark muted map of the walk with the gold route, its start and each bird drawn on.
    /// room: where the widget puts its words, so the route is drawn clear of them (medium: text on the left;
    /// small and large: text along the bottom).
    static func render(route: [CLLocationCoordinate2D], birds: [CLLocationCoordinate2D], size: CGSize, room: String = "") async -> UIImage? {
        if route.isEmpty && birds.isEmpty { return await sample(size: size, room: room) }
        let all = route + birds
        var rect = MKMapRect.null
        for c in all { let p = MKMapPoint(c); rect = rect.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0)) }
        let minSide = 800 * MKMapPointsPerMeterAtLatitude(all[0].latitude)
        let w = max(rect.width, minSide), h = max(rect.height, minSide)
        rect = MKMapRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h).insetBy(dx: -w * 0.15, dy: -h * 0.18)
        // the map picture keeps the widget's shape: grow the area on the text side until it matches
        let aspect = size.width / size.height
        switch room {
        case "medium":   // route in the right ~45%
            let width = max(rect.width / 0.45, rect.height * aspect)
            rect = MKMapRect(x: rect.maxX - width, y: rect.midY - width / aspect / 2, width: width, height: width / aspect)
        default:         // route in the top ~62%
            let height = max(rect.height / 0.62, rect.width / aspect)
            rect = MKMapRect(x: rect.midX - height * aspect / 2, y: rect.minY - height * 0.05, width: height * aspect, height: height)
        }
        let o = MKMapSnapshotter.Options()
        o.mapRect = rect
        o.size = size
        o.scale = 2
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        o.pointOfInterestFilter = MKPointOfInterestFilter(including: [.park, .nationalPark, .beach, .campground])
        guard let shot = await MapSnap.take(o) else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            shot.image.draw(at: .zero)
            let c = r.cgContext
            let gold = UIColor(red: 0xEA / 255, green: 0xB5 / 255, blue: 0x4D / 255, alpha: 1)
            let ink = UIColor(red: 0xF4 / 255, green: 0xEF / 255, blue: 0xE4 / 255, alpha: 1)
            let bg = UIColor(red: 0x0A / 255, green: 0x0D / 255, blue: 0x0B / 255, alpha: 1)
            let pts = route.map { shot.point(for: $0) }
            if pts.count > 1 {
                let path = UIBezierPath(); path.move(to: pts[0]); pts.dropFirst().forEach { path.addLine(to: $0) }
                path.lineCapStyle = .round; path.lineJoinStyle = .round
                c.saveGState()
                c.setShadow(offset: .zero, blur: 8, color: gold.withAlphaComponent(0.7).cgColor)
                gold.withAlphaComponent(0.35).setStroke(); path.lineWidth = 9; path.stroke()
                c.restoreGState()
                gold.setStroke(); path.lineWidth = 4; path.stroke()
                let s = pts[0]
                bg.setFill(); UIBezierPath(ovalIn: CGRect(x: s.x - 5.5, y: s.y - 5.5, width: 11, height: 11)).fill()
                ink.setFill(); UIBezierPath(ovalIn: CGRect(x: s.x - 3.5, y: s.y - 3.5, width: 7, height: 7)).fill()
            }
            for b in birds.map({ shot.point(for: $0) }) {
                bg.setFill(); UIBezierPath(ovalIn: CGRect(x: b.x - 6.5, y: b.y - 6.5, width: 13, height: 13)).fill()
                gold.setFill(); UIBezierPath(ovalIn: CGRect(x: b.x - 4.5, y: b.y - 4.5, width: 9, height: 9)).fill()
            }
        }
    }

    /// Before the first walk: the map around the phone (or a sample park) with a gold route sketched on it.
    private static func sample(size: CGSize, room: String) async -> UIImage? {
        let o = MKMapSnapshotter.Options()
        o.region = MKCoordinateRegion(center: AreaMap.here(), latitudinalMeters: 1400 * size.height / size.width, longitudinalMeters: 1400)
        o.size = size; o.scale = 2
        o.traitCollection = UITraitCollection(userInterfaceStyle: .dark)
        o.preferredConfiguration = MKStandardMapConfiguration(elevationStyle: .flat, emphasisStyle: .muted)
        o.pointOfInterestFilter = MKPointOfInterestFilter(including: [.park, .nationalPark, .beach, .campground])
        guard let shot = await MapSnap.take(o) else { return nil }
        let format = UIGraphicsImageRendererFormat(); format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { r in
            shot.image.draw(at: .zero)
            let box = room == "medium" ? CGRect(x: size.width * 0.5, y: size.height * 0.12, width: size.width * 0.44, height: size.height * 0.7)
                                       : CGRect(x: size.width * 0.15, y: size.height * 0.08, width: size.width * 0.7, height: size.height * 0.5)
            let path = UIBezierPath(cgPath: PlaceholderRoute().path(in: box).cgPath)
            path.lineCapStyle = .round; path.lineWidth = 4
            let gold = UIColor(red: 0xEA / 255, green: 0xB5 / 255, blue: 0x4D / 255, alpha: 1)
            r.cgContext.setShadow(offset: .zero, blur: 8, color: gold.withAlphaComponent(0.7).cgColor)
            gold.setStroke(); path.stroke()
        }
    }
}
