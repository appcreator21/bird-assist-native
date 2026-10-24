import Foundation
import SwiftData
import CoreLocation
import ImageIO
import MapKit
import Photos
import UIKit

/// One bird on the person's own map: where and when it was seen. Pins come from confirmed scans (with the photo's own
/// GPS, or the phone's position when location is on), from bird walks, from birds found in the photo library, from a
/// press on the map, or from an imported map file. Kept on this device only, like everything else.
@Model final class MapSighting {
    @Attribute(.unique) var id: UUID
    var slug: String
    var date: Date
    var lat: Double
    var lon: Double
    var note: String
    var source: String                             // Source.rawValue
    var kind: String?                              // "photo" | "sound" when it came from an ID
    var place: String?                             // "Provo, Utah", named on the device (places.json)
    var origin: String?                            // what it was made from ("walk:<id>", "photo:<asset>", "scan:<time>-<slug>"), so it is never pinned twice
    @Attribute(.externalStorage) var photo: Data?  // the person's own photo, JPEG

    enum Source: String, CaseIterable { case scan, walk, photos, manual, imported = "import" }

    init(id: UUID = UUID(), slug: String, date: Date, coordinate c: CLLocationCoordinate2D, source: Source,
         kind: String? = nil, note: String = "", photo: Data? = nil, origin: String? = nil, place: String? = nil) {
        self.id = id; self.slug = slug; self.date = date; lat = c.latitude; lon = c.longitude
        self.source = source.rawValue; self.kind = kind; self.note = note; self.photo = photo; self.origin = origin
        self.place = place ?? Places.shared.name(near: .init(lat: c.latitude, lon: c.longitude))
    }

    var coordinate: CLLocationCoordinate2D {
        get { .init(latitude: lat, longitude: lon) }
        set { lat = newValue.latitude; lon = newValue.longitude; place = Places.shared.name(near: .init(lat: lat, lon: lon)) }
    }
    var species: Species? { Catalog.shared[slug] }
    var sourceKind: Source { Source(rawValue: source) ?? .manual }

    /// "From Photo ID", "On a bird walk"...: the small line under the date on the card.
    var sourceLabel: String {
        switch sourceKind {
        case .scan: kind == "sound" ? "From Sound ID" : "From Photo ID"
        case .walk: "On a bird walk"
        case .photos: "Found in your photos"
        case .manual: "Added on the map"
        case .imported: "Imported"
        }
    }
}

/// The rules for putting birds on the map, shared by every screen that confirms one.
enum SightingsMap {
    /// Auto pins the person deleted: never brought back by the next sync.
    private static let hiddenKey = "ba_map_hidden"
    private static var hidden: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue), forKey: hiddenKey) }
    }

    /// Origins already on the map, plus the deleted ones.
    private static func taken(_ ctx: ModelContext) -> Set<String> {
        Set(((try? ctx.fetch(FetchDescriptor<MapSighting>())) ?? []).compactMap(\.origin)).union(hidden)
    }

    @discardableResult
    static func add(_ s: MapSighting, in ctx: ModelContext) -> MapSighting {
        ctx.insert(s)
        try? ctx.save()
        return s
    }

    static func remove(_ s: MapSighting, in ctx: ModelContext) {
        if let o = s.origin { hidden.insert(o) }
        ctx.delete(s)
        try? ctx.save()
    }

    /// Every walk bird with a place, once (walks keep their own copy; deleting a pin doesn't touch the walk).
    static func syncWalks(_ ctx: ModelContext) {
        let used = taken(ctx)
        let birds = (try? ctx.fetch(FetchDescriptor<WalkSighting>())) ?? []
        var added = false
        for b in birds {
            guard let c = b.coordinate, !used.contains("walk:\(b.id.uuidString)"), Catalog.shared[b.slug] != nil else { continue }
            ctx.insert(MapSighting(slug: b.slug, date: b.time, coordinate: c, source: .walk, kind: b.kind, photo: b.photo,
                                   origin: "walk:\(b.id.uuidString)"))
            added = true
        }
        if added { try? ctx.save() }
    }

    /// "That's my bird" on a scan (not on a walk, which pins its own birds). A photo with GPS in it is pinned where it
    /// was taken, on the day it was taken. A photo just taken, or a live recording, is pinned where the phone is, only
    /// when location is on. A library photo without GPS isn't pinned: we don't know where it was.
    static func pinScan(slug: String, kind: String, photo: Data?, photoData: Data?, photoCoords: Location.Coords?,
                        live: Bool, scanID: Date?, in ctx: ModelContext) {
        let origin = "scan:\(Int((scanID ?? .now).timeIntervalSince1970))-\(slug)"
        guard !taken(ctx).contains(origin) else { return }
        func put(_ c: Location.Coords, _ date: Date) {
            add(MapSighting(slug: slug, date: date, coordinate: .init(latitude: c.lat, longitude: c.lon), source: .scan,
                            kind: kind, photo: photo, origin: origin), in: ctx)
        }
        if let c = photoCoords { put(c, photoData.flatMap(photoDate) ?? .now); return }
        guard live, Location.shared.setting == .on else { return }
        if let c = Location.shared.freshFix { put(c, .now); return }
        let when = Date.now
        Location.shared.turnOn { ok in
            guard ok, let c = Location.shared.coords, !taken(ctx).contains(origin) else { return }
            put(c, when)
        }
    }

    /// Birds added from "Find birds in your photos": one pin per species per place (photos within ~1 km of each other
    /// share one), at the clearest photo, dated when it was taken.
    static func pinFromLibrary(_ groups: [PhotoScanner.Group], in ctx: ModelContext) {
        let onList = Set(((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []).map(\.slug))
        let hits = groups.filter { onList.contains($0.slug) }.flatMap(\.hits)
        guard !hits.isEmpty else { return }
        var located: [String: CLLocation] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: hits.map(\.asset), options: nil).enumerateObjects { a, _, _ in
            if let l = a.location { located[a.localIdentifier] = l }
        }
        let used = taken(ctx)
        var best: [String: PhotoScanner.Hit] = [:]   // "slug@lat,lon" (0.01°) -> clearest photo there
        for h in hits {
            guard let l = located[h.asset], !used.contains("photo:\(h.asset)") else { continue }
            let key = String(format: "%@@%.2f,%.2f", h.slug, l.coordinate.latitude, l.coordinate.longitude)
            if best[key].map({ $0.prob < h.prob }) ?? true { best[key] = h }
        }
        for h in best.values {
            guard let l = located[h.asset] else { continue }
            let photo = PhotoScanner.shared.crop(h.asset)?.jpegData(compressionQuality: 0.8)
            ctx.insert(MapSighting(slug: h.slug, date: h.date ?? l.timestamp, coordinate: l.coordinate, source: .photos,
                                   kind: "photo", photo: photo, origin: "photo:\(h.asset)"))
        }
        if !best.isEmpty { try? ctx.save() }
    }

    /// When a photo file says it was taken (EXIF), for pinning an old photo on the right day.
    static func photoDate(_ data: Data) -> Date? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any],
              let s = (exif[kCGImagePropertyExifDateTimeOriginal] ?? exif[kCGImagePropertyExifDateTimeDigitized]) as? String else { return nil }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        return f.date(from: s)
    }

    /// A small JPEG of a picked photo for a pin (the map never needs more than this).
    static func pinPhoto(_ image: UIImage) -> Data? { image.uprightCapped(720).jpegData(compressionQuality: 0.78) }

    /// A map rect around these points, with room for the pins and the bars over the map.
    static func rect(_ coords: [CLLocationCoordinate2D], minMeters: Double = 1200) -> MKMapRect? {
        guard !coords.isEmpty else { return nil }
        var r = MKMapRect.null
        for c in coords { let p = MKMapPoint(c); r = r.union(MKMapRect(x: p.x, y: p.y, width: 0, height: 0)) }
        let minSide = minMeters * MKMapPointsPerMeterAtLatitude(coords[0].latitude)
        let w = max(r.width, minSide), h = max(r.height, minSide)
        r = MKMapRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
        return r.insetBy(dx: -w * 0.28, dy: -h * 0.42)   // extra top and bottom: the search bar and the card
    }
}

// MARK: clusters

/// Pins close together on screen, drawn as one stack with a count (like Photos' map). The grid is fixed to the
/// world and only its size follows the zoom (in powers of two), so pins don't jump around while you pan.
struct PinCluster: Identifiable {
    let id: String
    let coordinate: CLLocationCoordinate2D
    let members: [MapSighting]          // newest first
    var single: MapSighting? { members.count == 1 ? members[0] : nil }

    static func make(_ pins: [MapSighting], span: MKCoordinateSpan, size: CGSize, cell: CGFloat = 62) -> [PinCluster] {
        guard size.width > 0, size.height > 0, span.longitudeDelta > 0 else {
            return pins.map { PinCluster(id: $0.id.uuidString, coordinate: $0.coordinate, members: [$0]) }
        }
        func pow2(_ x: Double) -> Double { pow(2, (log2(max(x, 1e-7))).rounded(.up)) }
        let dLon = pow2(span.longitudeDelta * cell / size.width)
        let dLat = pow2(span.latitudeDelta * cell / size.height)
        var cells: [String: [MapSighting]] = [:]
        for p in pins {
            let key = "\(Int(floor(p.lon / dLon))):\(Int(floor(p.lat / dLat)))"
            cells[key, default: []].append(p)
        }
        return cells.map { key, members in
            let m = members.sorted { $0.date > $1.date }
            if m.count == 1 { return PinCluster(id: m[0].id.uuidString, coordinate: m[0].coordinate, members: m) }
            let lat = m.map(\.lat).reduce(0, +) / Double(m.count), lon = m.map(\.lon).reduce(0, +) / Double(m.count)
            return PinCluster(id: "cell:\(key):\(dLon)", coordinate: .init(latitude: lat, longitude: lon), members: m)
        }
    }

    /// True when the pins sit on (nearly) the same spot, so zooming in would never pull them apart.
    var stacked: Bool {
        guard let a = members.first else { return false }
        let here = CLLocation(latitude: a.lat, longitude: a.lon)
        return members.allSatisfy { CLLocation(latitude: $0.lat, longitude: $0.lon).distance(from: here) < 30 }
    }
}

/// Pin photos, decoded small once (a map can hold hundreds).
enum PinThumbs {
    private static let cache = NSCache<NSString, UIImage>()

    static func image(for s: MapSighting, pixels: Int = 132) -> UIImage? {
        let key = "\(s.id.uuidString)-\(pixels)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img: UIImage?
        if let d = s.photo, let src = CGImageSourceCreateWithData(d as CFData, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                kCGImageSourceCreateThumbnailWithTransform: true,
                                                                kCGImageSourceThumbnailMaxPixelSize: pixels] as CFDictionary) {
            img = UIImage(cgImage: cg)
        } else if let sp = s.species {
            img = Catalog.shared.image(sp.thumb)
        } else { img = nil }
        if let img { cache.setObject(img, forKey: key) }
        return img
    }

    /// A pin's photo changed (edited): draw it again.
    static func forget(_ id: UUID) {
        for px in [132, 200, 320] { cache.removeObject(forKey: "\(id.uuidString)-\(px)" as NSString) }
    }
}
