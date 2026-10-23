import SwiftData
import WidgetKit

/// What the widgets need from the app (they can't open its database): the sighting days, the life list count and when
/// each bird was last seen, in the shared App Group. Published whenever a bird is logged or Home appears.
enum WidgetData {
    static let group = "group.com.matthuber.birdassist"

    static func publish(_ ctx: ModelContext) {
        guard let d = UserDefaults(suiteName: group) else { return }
        let days = ((try? ctx.fetch(FetchDescriptor<SightingDay>())) ?? []).map(\.day).sorted().suffix(400)
        let life = (try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []
        let last = Dictionary(life.map { ($0.slug, $0.last) }, uniquingKeysWith: max)
        // newest first finds, for the life list widgets ("slug|YYYY-MM-DD")
        let newest = life.filter { Catalog.shared[$0.slug] != nil }.sorted { ($0.first, $0.slug) > ($1.first, $1.slug) }.prefix(12).map { "\($0.slug)|\($0.first)" }
        if d.stringArray(forKey: "days") == Array(days), d.integer(forKey: "lifeCount") == LifeList.count(life),
           d.dictionary(forKey: "lastSeen") as? [String: String] == last, d.stringArray(forKey: "newest") == Array(newest) { return }   // nothing changed
        d.set(Array(newest), forKey: "newest")
        d.set(Array(days), forKey: "days")
        d.set(LifeList.count(life), forKey: "lifeCount")
        d.set(last, forKey: "lastSeen")
        WidgetCenter.shared.reloadAllTimelines()
    }
}
