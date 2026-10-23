import Foundation
import SwiftData
import CoreLocation

/// A bird walk: every bird confirmed between Start and End, the route walked, and how long and far it was.
/// Kept on this iPhone only, like everything else.
@Model final class Walk {
    @Attribute(.unique) var id: UUID
    var start: Date
    var end: Date?
    var title: String
    var place: String?
    var routeData: Data          // [RoutePoint], JSON
    var meters: Double
    @Relationship(deleteRule: .cascade, inverse: \WalkSighting.walk) var sightings: [WalkSighting] = []

    init(place: String?) {
        id = UUID(); start = .now; title = Walk.defaultTitle(for: .now); self.place = place
        routeData = Data(); meters = 0
    }

    var route: [RoutePoint] {
        get { (try? JSONDecoder().decode([RoutePoint].self, from: routeData)) ?? [] }
        set { routeData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var duration: TimeInterval { (end ?? .now).timeIntervalSince(start) }
    var ordered: [WalkSighting] { sightings.sorted { $0.time > $1.time } }

    /// One entry per species, newest sighting first, with how many times it was confirmed on the walk.
    var species: [(slug: String, count: Int, latest: WalkSighting, lifer: Bool)] {
        var seen: [String: (Int, WalkSighting, Bool)] = [:]
        for s in sightings {
            let prev = seen[s.slug]
            let keep = prev.map { $0.1.time > s.time ? $0.1 : s } ?? s
            seen[s.slug] = ((prev?.0 ?? 0) + 1, keep, (prev?.2 ?? false) || s.lifer)
        }
        return seen.map { (slug: $0.key, count: $0.value.0, latest: $0.value.1, lifer: $0.value.2) }.sorted { $0.latest.time > $1.latest.time }
    }

    var lifers: Int { Set(sightings.filter(\.lifer).map(\.slug)).count }

    static func defaultTitle(for d: Date) -> String {
        let h = Calendar.current.component(.hour, from: d)
        return h < 5 ? "Night walk" : h < 12 ? "Morning walk" : h < 17 ? "Afternoon walk" : h < 21 ? "Evening walk" : "Night walk"
    }
}

/// One confirmed bird on a walk.
@Model final class WalkSighting {
    @Attribute(.unique) var id: UUID
    var slug: String
    var time: Date
    var kind: String                               // "photo" | "sound"
    var prob: Double
    var lifer: Bool                                // new to the life list when it was found
    var lat: Double?
    var lon: Double?
    @Attribute(.externalStorage) var photo: Data?  // the square the model saw, so the trip card shows the person's own photo
    var walk: Walk?

    init(slug: String, kind: String, prob: Double, lifer: Bool, photo: Data?, at c: CLLocationCoordinate2D?) {
        id = UUID(); self.slug = slug; time = .now; self.kind = kind; self.prob = prob; self.lifer = lifer
        self.photo = photo; lat = c?.latitude; lon = c?.longitude
    }

    var coordinate: CLLocationCoordinate2D? { lat.flatMap { la in lon.map { CLLocationCoordinate2D(latitude: la, longitude: $0) } } }
}

struct RoutePoint: Codable, Hashable {
    let lat: Double
    let lon: Double
    let t: Double                                  // seconds since 1970
    var coordinate: CLLocationCoordinate2D { .init(latitude: lat, longitude: lon) }
}

enum WalkFormat {
    /// "1.4 mi", or feet under a tenth of a mile.
    static func distance(_ meters: Double) -> String {
        let mi = meters / 1609.344
        if mi < 0.1 { return "\(Int((meters * 3.28084 / 10).rounded() * 10)) ft" }
        return String(format: mi < 10 ? "%.1f mi" : "%.0f mi", mi)
    }
    static func miles(_ meters: Double) -> String { String(format: meters / 1609.344 < 10 ? "%.1f" : "%.0f", meters / 1609.344) }

    /// "52 min", "1 h 05 min".
    static func duration(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        return m < 60 ? "\(max(1, m)) min" : String(format: "%d h %02d min", m / 60, m % 60)
    }
}
