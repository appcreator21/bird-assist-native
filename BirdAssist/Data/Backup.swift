import CoreTransferable
import SwiftData
import UniformTypeIdentifiers

/// Backup in the web app's format ({ app: "bird-assist", version: 1, life: { slug: { n, first, last } },
/// days: [...] }), so a life list backup from the website or the Capacitor app restores here and the other way round.
/// The iPhone app adds "walks" (the website ignores it). Either part can be left out: its fields are then empty.
enum Backup {
    struct File: Codable {
        var app = "bird-assist"
        var version = 1
        var exported: String
        var life: [String: Entry]
        var days: [String]
        var walks: [WalkFile]?
        struct Entry: Codable { let n: Int?; let first: String?; let last: String? }
    }

    /// A finished walk with its route and birds (each bird's photo as base64 JPEG).
    struct WalkFile: Codable {
        let id: UUID, start: Date, end: Date?, title: String, place: String?, meters: Double
        let route: [RoutePoint]
        let sightings: [Sighting]
        struct Sighting: Codable { let id: UUID, slug: String, time: Date, kind: String, prob: Double, lifer: Bool, lat: Double?, lon: Double?, photo: Data? }
    }

    static func make(_ ctx: ModelContext, life includeLife: Bool = true, walks includeWalks: Bool = false) -> File {
        let life = includeLife ? (try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? [] : []
        let days = includeLife ? (try? ctx.fetch(FetchDescriptor<SightingDay>())) ?? [] : []
        let walks = includeWalks ? (try? ctx.fetch(FetchDescriptor<Walk>(predicate: #Predicate { $0.end != nil }, sortBy: [SortDescriptor(\.start)]))) ?? [] : []
        return File(exported: ISO8601DateFormatter().string(from: .now),
                    life: Dictionary(life.map { ($0.slug, File.Entry(n: $0.count, first: $0.first, last: $0.last)) }, uniquingKeysWith: { a, _ in a }),
                    days: days.map(\.day).sorted(),
                    walks: includeWalks ? walks.map { w in
                        WalkFile(id: w.id, start: w.start, end: w.end, title: w.title, place: w.place, meters: w.meters, route: w.route,
                                 sightings: w.sightings.sorted { $0.time < $1.time }.map {
                                     .init(id: $0.id, slug: $0.slug, time: $0.time, kind: $0.kind, prob: $0.prob, lifer: $0.lifer, lat: $0.lat, lon: $0.lon, photo: $0.photo)
                                 })
                    } : nil)
    }

    /// Walks from a backup: any not already here are added (matched by id, so restoring twice adds nothing).
    static func restoreWalks(_ file: File, into ctx: ModelContext) -> Int {
        guard let walks = file.walks else { return 0 }
        let have = Set(((try? ctx.fetch(FetchDescriptor<Walk>())) ?? []).map(\.id))
        var added = 0
        for f in walks where !have.contains(f.id) {
            let w = Walk(place: f.place)
            w.id = f.id; w.start = f.start; w.end = f.end ?? f.start; w.title = f.title; w.meters = f.meters; w.route = f.route
            ctx.insert(w)
            for s in f.sightings {
                let x = WalkSighting(slug: s.slug, kind: s.kind, prob: s.prob, lifer: s.lifer, photo: s.photo, at: nil)
                x.id = s.id; x.time = s.time; x.lat = s.lat; x.lon = s.lon
                ctx.insert(x); x.walk = w
            }
            added += 1
        }
        return added
    }

    /// Merge a backup in: never deletes, keeps the higher count, the earlier first and the later last sighting.
    /// On Free, new birds go in only up to the 10-bird limit. Returns (added, held back by the limit).
    static func restore(_ data: Data, into ctx: ModelContext) throws -> (added: Int, heldBack: Int, walks: Int, hadLife: Bool) {
        let file = try JSONDecoder().decode(File.self, from: data)
        guard file.app == "bird-assist" else { throw CocoaError(.fileReadCorruptFile) }
        let existing = Dictionary(((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []).map { ($0.slug, $0) }, uniquingKeysWith: { a, _ in a })
        var count = LifeList.count(Array(existing.values)), added = 0, held = 0
        // oldest first, so a full free list keeps the birds found first
        for (slug, b) in file.life.sorted(by: { ($0.value.first ?? "") < ($1.value.first ?? "") }) {
            guard Catalog.shared[slug] != nil, let first = b.first else { continue }
            if let a = existing[slug] {
                a.count = max(a.count, b.n ?? 1)
                if first < a.first { a.first = first }
                if let last = b.last, last > a.last { a.last = last }
            } else if Pro.shared.canAdd(slug, lifeCount: count, alreadyOnList: false) {
                let e = LifeEntry(slug: slug, day: first)
                e.count = b.n ?? 1; e.last = b.last ?? first
                ctx.insert(e); count += 1; added += 1
            } else { held += 1 }
        }
        let have = Set(((try? ctx.fetch(FetchDescriptor<SightingDay>())) ?? []).map(\.day))
        for d in Set(file.days).subtracting(have) { ctx.insert(SightingDay(day: d)) }
        let walks = restoreWalks(file, into: ctx)
        try ctx.save()
        WidgetData.publish(ctx)
        return (added, held, walks, !file.life.isEmpty)
    }
}

/// The backup as a file for the share sheet (Save to Files, AirDrop, Messages).
struct BackupDocument: Transferable {
    let file: Backup.File
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .json) { doc in
            let enc = JSONEncoder(); enc.outputFormatting = [.sortedKeys]
            return try enc.encode(doc.file)
        }
        .suggestedFileName { doc in
            let what = doc.file.walks == nil ? "life-list" : doc.file.life.isEmpty ? "walks" : "backup"
            return "bird-assist-\(what)-\(DayKey.today).json"
        }
    }
}
