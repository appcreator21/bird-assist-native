import Foundation
import SwiftData

/// A species on the life list (the web app's ba_life entry: { n, first, last }).
@Model final class LifeEntry {
    @Attribute(.unique) var slug: String
    var count: Int
    var first: String      // day key
    var last: String
    init(slug: String, day: String) { self.slug = slug; count = 1; first = day; last = day }
}

/// A day with at least one sighting (ba_days): the streak counts these.
@Model final class SightingDay {
    @Attribute(.unique) var day: String
    init(day: String) { self.day = day }
}

/// One guess in a scan's top five.
struct Guess: Codable, Hashable { let slug: String; let prob: Double }

/// A finished scan, for Recent scans (ba_recent keeps 12).
@Model final class ScanRecord {
    @Attribute(.unique) var id: Date
    var kind: String                              // "photo" | "sound"
    @Attribute(.externalStorage) var photo: Data? // the 448 px square the model saw, JPEG
    var guessData: Data
    var ms: Int
    var day: String
    var month: Int
    var lat: Double?
    var lon: Double?
    var logged: String?                           // the slug confirmed with "That's my bird"
    var tuned: String?                            // "place" / "season" when the location filter was applied

    init(kind: String, photo: Data?, guesses: [Guess], ms: Int, month: Int, lat: Double? = nil, lon: Double? = nil, tuned: String? = nil) {
        id = .now; self.kind = kind; self.photo = photo; guessData = (try? JSONEncoder().encode(guesses)) ?? Data()
        self.ms = ms; day = DayKey.today; self.month = month; self.lat = lat; self.lon = lon; self.tuned = tuned
    }

    var guesses: [Guess] { (try? JSONDecoder().decode([Guess].self, from: guessData)) ?? [] }
}

/// Life list rules shared by every screen, ported from app.js (logSighting, streak, milestones).
enum LifeList {
    static let milestones = [1, 5, 10, 25, 50, 75, 100, 150, 200, 300, 400, 500, 650, 829]
    static let keepRecent = 12

    /// Counts only species still in the model, as lifeCount() does.
    static func count(_ entries: [LifeEntry]) -> Int { entries.filter { Catalog.shared[$0.slug] != nil }.count }

    /// Consecutive days with a sighting, ending today, or yesterday when nothing is logged yet today.
    static func streak(_ days: [SightingDay]) -> Int {
        let set = Set(days.map(\.day))
        var d = Date.now
        if !set.contains(DayKey.of(d)) { d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        var n = 0
        while set.contains(DayKey.of(d)) { n += 1; d = Calendar.current.date(byAdding: .day, value: -1, to: d)! }
        return n
    }

    /// A streak that ends tonight unless a bird is logged today.
    static func atRisk(_ days: [SightingDay]) -> Bool { streak(days) > 0 && !days.contains { $0.day == DayKey.today } }

    static func next(after n: Int) -> Int { milestones.first { $0 > n } ?? Catalog.total }
    static func previous(_ n: Int) -> Int { milestones.last { $0 <= n } ?? 0 }

    /// Add a sighting. Returns true when the bird is new to the list, false for another sighting, nil when the free
    /// life list is full and this would be a new bird (nothing is saved: show the Pro screen).
    @discardableResult
    static func log(_ slug: String, in ctx: ModelContext) -> Bool? {
        let today = DayKey.today
        let existing = try? ctx.fetch(FetchDescriptor<LifeEntry>(predicate: #Predicate { $0.slug == slug })).first
        if existing == nil && !Pro.shared.canAdd(slug, lifeCount: count((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []), alreadyOnList: false) { return nil }
        if let e = existing { e.count += 1; e.last = today } else { ctx.insert(LifeEntry(slug: slug, day: today)) }
        if (try? ctx.fetch(FetchDescriptor<SightingDay>(predicate: #Predicate { $0.day == today })).first) == nil { ctx.insert(SightingDay(day: today)) }
        try? ctx.save()
        StreakReminder.update(ctx)   // tonight's reminder is no longer needed; set tomorrow's
        WidgetData.publish(ctx)
        return existing == nil
    }

    /// A bird found in the photo library: on the list with its real first and last photo dates. Old photos don't add
    /// streak days (the streak is about going out now); a photo from today does. Returns false when the free list is full.
    @discardableResult
    static func addFromPhotos(_ slug: String, first: Date?, last: Date?, in ctx: ModelContext) -> Bool {
        let f = first.map(DayKey.of) ?? DayKey.today, l = last.map(DayKey.of) ?? f
        if let e = try? ctx.fetch(FetchDescriptor<LifeEntry>(predicate: #Predicate { $0.slug == slug })).first {
            if f < e.first { e.first = f }
            if l > e.last { e.last = l }
        } else {
            guard Pro.shared.canAdd(slug, lifeCount: count((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []), alreadyOnList: false) else { return false }
            let e = LifeEntry(slug: slug, day: f); e.last = l
            ctx.insert(e)
        }
        if l == DayKey.today, (try? ctx.fetch(FetchDescriptor<SightingDay>(predicate: #Predicate { $0.day == l })).first) == nil { ctx.insert(SightingDay(day: l)) }
        return true
    }

    static func remove(_ slug: String, in ctx: ModelContext) {
        for e in (try? ctx.fetch(FetchDescriptor<LifeEntry>(predicate: #Predicate { $0.slug == slug }))) ?? [] { ctx.delete(e) }
        try? ctx.save()
    }

    static func save(_ record: ScanRecord, in ctx: ModelContext) {
        ctx.insert(record)
        try? ctx.save()   // saved before trimming: an offset fetch over unsaved changes can return the new one too
        let all = (try? ctx.fetch(FetchDescriptor<ScanRecord>(sortBy: [SortDescriptor(\.id, order: .reverse)]))) ?? []
        for old in all.dropFirst(keepRecent) { ctx.delete(old) }
        try? ctx.save()
    }
}
