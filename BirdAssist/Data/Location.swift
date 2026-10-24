import CoreLocation
import Foundation

/// Where the phone is, only after the person turns it on (app.js `place`). The last fix is kept to ~10 km so a scan
/// isn't left unfiltered while the phone finds itself again. Nothing about the location ever leaves the phone.
@Observable final class Location: NSObject, CLLocationManagerDelegate {
    static let shared = Location()

    enum Setting: String { case on, off }
    struct Coords: Codable, Equatable { let lat: Double; let lon: Double }

    private(set) var setting: Setting?          // nil: never asked
    private(set) var coords: Coords?
    private(set) var denied = false
    private(set) var placeName: String?         // "Provo, Utah" / "near Moab, Utah"
    private(set) var fixedAt: Date?             // when `coords` came from a real fix this launch (nil: the rough saved copy)

    private let manager = CLLocationManager()
    private var waiting: [(Bool) -> Void] = []
    private var wantsFix = false            // a fix was asked for: get one as soon as permission arrives
    private let defaults = UserDefaults.standard

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters   // enough to tell Provo from Orem
        setting = defaults.string(forKey: "ba_loc").flatMap(Setting.init)
        if setting == .on, let d = defaults.data(forKey: "ba_home"), let c = try? JSONDecoder().decode(Coords.self, from: d) {
            coords = c
            placeName = defaults.string(forKey: "ba_place") ?? Places.shared.name(near: c)   // named from the exact fix last time
        }
    }

    /// The position to use for "where": nil when location is off.
    var here: Coords? { setting == .on ? coords : nil }

    /// Ask (first time) and get a fresh position. Completion: true when there is a position.
    func turnOn(_ done: ((Bool) -> Void)? = nil) {
        if let done { waiting.append(done) }
        wantsFix = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .denied, .restricted: denied = true; finish(false)
        default: manager.requestLocation()
        }
    }

    /// An exact position from the last couple of minutes, when there is one (the Map pins a bird with it).
    var freshFix: Coords? { setting == .on && (fixedAt.map { Date.now.timeIntervalSince($0) < 120 } ?? false) ? coords : nil }

    /// Where Location stands with iOS, for screens that explain it (the Map).
    var authorization: CLAuthorizationStatus { manager.authorizationStatus }

    /// Already on from an earlier visit: refresh quietly.
    func refresh() { if setting == .on { turnOn() } }

    func turnOff() {
        setting = .off; coords = nil; placeName = nil; fixedAt = nil
        defaults.set("off", forKey: "ba_loc"); defaults.removeObject(forKey: "ba_home"); defaults.removeObject(forKey: "ba_place")
    }

    func locationManagerDidChangeAuthorization(_ m: CLLocationManager) {
        switch m.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways: denied = false; if wantsFix || setting == .on { m.requestLocation() }
        case .denied, .restricted: denied = true; finish(false)
        default: break
        }
    }

    func locationManager(_ m: CLLocationManager, didUpdateLocations locs: [CLLocation]) {
        guard let l = locs.last else { return }
        // the exact fix names the town and feeds the filter; only a ~10 km copy is kept for the next launch
        let exact = Coords(lat: l.coordinate.latitude, lon: l.coordinate.longitude)
        let rough = Coords(lat: (exact.lat * 10).rounded() / 10, lon: (exact.lon * 10).rounded() / 10)
        coords = exact
        fixedAt = .now
        placeName = Places.shared.name(near: exact)
        setting = .on
        defaults.set("on", forKey: "ba_loc")
        defaults.set(try? JSONEncoder().encode(rough), forKey: "ba_home")
        defaults.set(placeName, forKey: "ba_place")
        finish(true)
    }

    private var retried = false
    func locationManager(_ m: CLLocationManager, didFailWithError error: Error) {
        if wantsFix && !retried, (error as? CLError)?.code == .locationUnknown {
            retried = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { m.requestLocation() }
            return
        }
        retried = false
        finish(coords != nil)
    }

    private func finish(_ ok: Bool) {
        wantsFix = false
        let w = waiting; waiting = []
        w.forEach { $0(ok) }
    }
}

/// US towns shipped with the app (places.json, GeoNames CC BY), so naming a place never calls a lookup service.
final class Places {
    static let shared = Places()
    struct Place: Hashable { let name: String; let state: String; let lat: Double; let lon: Double
        var label: String { "\(name), \(state)" } }
    let all: [Place]

    private init() {
        let url = Bundle.main.url(forResource: "Media", withExtension: "bundle")!.appending(path: "places.json")
        struct File: Decodable { let states: [String: String]; let places: [[Value]] }
        enum Value: Decodable {
            case s(String), d(Double)
            init(from d: Decoder) throws { let c = try d.singleValueContainer(); if let v = try? c.decode(Double.self) { self = .d(v) } else { self = .s(try c.decode(String.self)) } }
            var string: String { if case .s(let v) = self { v } else { "" } }
            var double: Double { if case .d(let v) = self { v } else { 0 } }
        }
        guard let f = try? JSONDecoder().decode(File.self, from: Data(contentsOf: url)) else { all = []; return }
        all = f.places.map { Place(name: $0[0].string, state: f.states[$0[1].string] ?? $0[1].string, lat: $0[2].double, lon: $0[3].double) }
    }

    /// "Provo, Utah", "near Moab, Utah" when the town is over 25 km away, nil when over 250 km (app.js placeName).
    func name(near c: Location.Coords) -> String? {
        let k = cos(c.lat * .pi / 180)
        var best: Place?, bestD = Double.infinity
        for p in all {
            let d = pow(p.lat - c.lat, 2) + pow((p.lon - c.lon) * k, 2)
            if d < bestD { bestD = d; best = p }
        }
        let km = sqrt(bestD) * 111
        guard let best, km <= 250 else { return nil }
        return (km > 25 ? "near " : "") + best.label
    }

    /// Towns starting with what was typed (2+ letters), up to 6.
    func search(_ q: String) -> [Place] {
        let q = q.trimmingCharacters(in: .whitespaces).lowercased()
        guard q.count >= 2 else { return [] }
        return Array(all.lazy.filter { $0.name.lowercased().hasPrefix(q) }.prefix(6))
    }
}
