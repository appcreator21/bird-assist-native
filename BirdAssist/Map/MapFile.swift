import Foundation
import CoreLocation
import CoreTransferable
import SwiftData
import UniformTypeIdentifiers

extension UTType {
    /// A Bird Assist map (.birdmap): GeoJSON inside, so it also opens in any mapping tool once renamed to .geojson.
    /// Declared in BirdAssistInfo.plist, so AirDrop, Messages and Files open it straight in Bird Assist.
    static let birdMap = UTType(exportedAs: "com.matthuber.birdassist.map", conformingTo: .json)
    /// Plain .geojson files from other apps can be imported too (by species name).
    static let geoJSON = UTType(filenameExtension: "geojson", conformingTo: .json) ?? .json
}

/// The map as a file, to move it to another phone, another Apple Account, or a friend. A GeoJSON FeatureCollection
/// (RFC 7946) with one Point per sighting and a "birdAssist" member saying what it is. docs/map-file-format.md has
/// the details.
enum MapFile {
    static let app = "bird-assist-map"
    static let version = 1

    struct FeatureCollection: Codable {
        var type = "FeatureCollection"
        var birdAssist: Header?
        var features: [Feature]
    }
    struct Header: Codable {
        var app: String
        var version: Int
        var exported: String
        var count: Int
        var species: Int
        var photos: Bool
    }
    struct Feature: Codable {
        var type = "Feature"
        var id: String?
        var geometry: Geometry?
        var properties: Properties?
    }
    struct Geometry: Codable {
        var type: String
        var coordinates: [Double]?   // [longitude, latitude] (GeoJSON order)
    }
    struct Properties: Codable {
        var slug: String?
        var common: String?
        var scientific: String?
        var date: String?            // ISO 8601
        var note: String?
        var place: String?
        var source: String?
        var kind: String?
        var photo: String?           // base64 JPEG, when the export included photos
        // other apps' GeoJSON: names under the usual keys
        var name: String?
        var species: String?
    }

    private static let iso: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime]; return f }()

    static func make(_ pins: [MapSighting], photos: Bool) -> FeatureCollection {
        let features = pins.sorted { $0.date < $1.date }.map { p in
            Feature(id: p.id.uuidString,
                    geometry: Geometry(type: "Point", coordinates: [round6(p.lon), round6(p.lat)]),
                    properties: Properties(slug: p.slug, common: p.species?.common, scientific: p.species?.scientific,
                                           date: iso.string(from: p.date), note: p.note.isEmpty ? nil : p.note, place: p.place,
                                           source: p.source, kind: p.kind, photo: photos ? p.photo?.base64EncodedString() : nil))
        }
        return FeatureCollection(birdAssist: Header(app: app, version: version, exported: iso.string(from: .now), count: features.count,
                                             species: Set(pins.map(\.slug)).count, photos: photos && pins.contains { $0.photo != nil }),
                          features: features)
    }

    private static func round6(_ x: Double) -> Double { (x * 1e6).rounded() / 1e6 }   // ~10 cm: plenty, and a tidy file

    /// What's in a file, before anything is added: shown on the import card.
    struct Preview: Identifiable {
        let id = UUID()
        let incoming: [Incoming]
        let skipped: Int             // points with a bird we don't know, or no position
        let fromBirdAssist: Bool
        let exported: Date?
        var species: Int { Set(incoming.map(\.slug)).count }
        var new: [Incoming] { incoming.filter { !$0.duplicate } }
    }
    struct Incoming {
        let id: UUID?
        let slug: String
        let coordinate: CLLocationCoordinate2D
        let date: Date
        let note: String
        let place: String?
        let kind: String?
        let photo: Data?
        var duplicate = false
    }

    enum Problem: LocalizedError {
        case notAMap, newer
        var errorDescription: String? {
            switch self {
            case .notAMap: "That file isn’t a map. Bird Assist reads .birdmap files, and GeoJSON with bird names in it."
            case .newer: "This map was made by a newer Bird Assist. Update the app to open it."
            }
        }
    }

    /// Reads a .birdmap (or other GeoJSON) and marks what is already on this map.
    static func read(_ data: Data, against existing: [MapSighting]) throws -> Preview {
        guard let file = try? JSONDecoder().decode(FeatureCollection.self, from: data), file.type == "FeatureCollection" else { throw Problem.notAMap }
        if let h = file.birdAssist, h.app == app, h.version > version { throw Problem.newer }
        let ids = Set(existing.map(\.id))
        let near = Set(existing.map { fingerprint($0.slug, $0.coordinate, $0.date) })
        var out: [Incoming] = [], skipped = 0
        for f in file.features {
            guard f.geometry?.type == "Point", let c = f.geometry?.coordinates, c.count >= 2,
                  (-90...90).contains(c[1]), (-180...180).contains(c[0]),
                  let slug = species(for: f.properties) else { skipped += 1; continue }
            let p = f.properties
            let coord = CLLocationCoordinate2D(latitude: c[1], longitude: c[0])
            let date = p?.date.flatMap(parseDate) ?? .now
            let id = f.id.flatMap(UUID.init(uuidString:))
            var x = Incoming(id: id, slug: slug, coordinate: coord, date: date, note: p?.note ?? "", place: p?.place, kind: p?.kind,
                             photo: p?.photo.flatMap { Data(base64Encoded: $0) })
            x.duplicate = (id.map { ids.contains($0) } ?? false) || near.contains(fingerprint(slug, coord, date))
            out.append(x)
        }
        guard !out.isEmpty || skipped > 0 else { throw Problem.notAMap }
        return Preview(incoming: out, skipped: skipped, fromBirdAssist: file.birdAssist?.app == app,
                       exported: file.birdAssist.flatMap { iso.date(from: $0.exported) })
    }

    /// Adds the new sightings. Returns them, so the map can fly over to where they are.
    @discardableResult
    static func add(_ preview: Preview, in ctx: ModelContext) -> [MapSighting] {
        let added = preview.new.map { x in
            MapSighting(id: x.id ?? UUID(), slug: x.slug, date: x.date, coordinate: x.coordinate, source: .imported, kind: x.kind,
                        note: x.note, photo: x.photo, place: x.place)
        }
        for s in added { ctx.insert(s) }
        try? ctx.save()
        return added
    }

    /// The same bird at the same spot (to ~10 m) on the same day: already here, even from a file without ids.
    private static func fingerprint(_ slug: String, _ c: CLLocationCoordinate2D, _ d: Date) -> String {
        String(format: "%@|%.4f|%.4f|%@", slug, c.latitude, c.longitude, DayKey.of(d))
    }

    private static func parseDate(_ s: String) -> Date? {
        if let d = iso.date(from: s) { return d }
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withFullDate]
        return f.date(from: String(s.prefix(10)))
    }

    /// Our slug, else a scientific or common name ("Blue Jay", "Cyanocitta cristata") from any app's GeoJSON.
    private static func species(for p: Properties?) -> String? {
        guard let p else { return nil }
        if let s = p.slug, Catalog.shared[s] != nil { return s }
        for name in [p.scientific, p.common, p.species, p.name].compactMap({ $0?.trimmingCharacters(in: .whitespaces).lowercased() }) where !name.isEmpty {
            if let hit = byName[name] { return hit }
        }
        return nil
    }
    private static let byName: [String: String] = {
        var d: [String: String] = [:]
        for s in Catalog.shared.species {
            d[s.common.lowercased()] = s.slug
            d[s.scientific.lowercased()] = s.slug
            d[s.common.lowercased().replacingOccurrences(of: "’", with: "'")] = s.slug
        }
        return d
    }()
}

/// The map for the share sheet (Save to Files, AirDrop, Messages, Mail).
struct MapDocument: Transferable {
    let file: MapFile.FeatureCollection
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .birdMap) { doc in
            let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            return try enc.encode(doc.file)
        }
        .suggestedFileName { _ in "Bird Assist Map \(DayKey.today).birdmap" }
    }
}
