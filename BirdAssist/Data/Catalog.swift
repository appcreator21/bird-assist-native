import UIKit
import ImageIO

/// One of the 829 species, in the photo model's class order (species.json, same order as the range table).
struct Species: Codable, Identifiable, Hashable {
    let slug: String
    let common: String
    let scientific: String
    let taxon: Int
    let img: String
    let thumb: String
    let credit: String
    let lic: String?
    let licUrl: String?
    let src: String?
    var id: String { slug }
}

/// One of a species' "More looks" (photos.json): an iNaturalist photo under CC0 / CC BY / CC BY-SA, shipped in
/// Media.bundle/looks/<photo id>.jpg (1024 px, recompressed at the Lightpress default: MozJPEG quality 65).
struct Look: Codable, Hashable {
    let url: String
    let hi: String?
    let user: String?
    let license: String
    let license_url: String?
    let page: String?
    let kind: String?

    var licenseName: String { ["cc0": "CC0", "cc-by": "CC BY", "cc-by-sa": "CC BY-SA"][license] ?? license.uppercased() }
    var kindName: String? { kind.flatMap { ["male": "Male", "female": "Female", "juvenile": "Juvenile"][$0] } }
    var credit: String { (user.map { "© \($0) · " } ?? "") + licenseName }
    /// the iNaturalist photo id, which names the bundled file
    var file: String { "looks/" + (url.split(separator: "/").drop { $0 != "photos" }.dropFirst().first.map(String.init) ?? "") + ".jpg" }
}

/// A home slideshow photo (hero.json). Only the tall phone ones ("p") ship in the app.
struct HeroPhoto: Codable, Hashable {
    let slug: String
    let common: String
    let kind: String
    let file: String
    let credit: String
    let license_name: String?
    let source: String?

    /// "Blue Jay · © Mdf", as the web app's caption.
    var caption: String {
        let who = credit.replacingOccurrences(of: "(c)", with: "©").components(separatedBy: ",").first ?? credit
        return "\(common) · \(who.trimmingCharacters(in: .whitespaces))"
    }
}

/// Everything shipped in Media.bundle: the species list, their photos and the hero photos.
final class Catalog {
    static let shared = Catalog()
    static let total = 829

    let species: [Species]
    let hero: [HeroPhoto]
    private let bySlug: [String: Int]
    private let media: URL
    private let cache = NSCache<NSString, UIImage>()

    private init() {
        media = Bundle.main.url(forResource: "Media", withExtension: "bundle")!
        struct File: Codable { let species: [Species] }
        species = (try? JSONDecoder().decode(File.self, from: Data(contentsOf: media.appending(path: "species.json"))).species) ?? []
        hero = ((try? JSONDecoder().decode([HeroPhoto].self, from: Data(contentsOf: media.appending(path: "hero/hero.json")))) ?? []).filter { $0.kind == "p" }
        bySlug = Dictionary(uniqueKeysWithValues: species.enumerated().map { ($1.slug, $0) })
    }

    func dropCache() { cache.removeAllObjects() }

    subscript(slug: String) -> Species? { bySlug[slug].map { species[$0] } }

    /// Most seen in the US first (species.json order), except the Mallard: the most seen bird, but a dull one to lead
    /// with, so it sits a few places down.
    lazy var byCommonness: [Species] = Catalog.mallardNotFirst(species)

    /// Any most-seen list (national or local): the Mallard moved down to sixth if it is near the top.
    static func mallardNotFirst(_ list: [Species]) -> [Species] {
        var list = list
        if let i = list.firstIndex(where: { $0.slug == "anas_platyrhynchos" }), i < 5, list.count > 5 { list.insert(list.remove(at: i), at: 5) }
        return list
    }
    func index(of slug: String) -> Int? { bySlug[slug] }

    /// "/birds/t/x.jpg" in species.json -> the file in Media.bundle
    func image(_ path: String) -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        let url = media.appending(path: path.hasPrefix("/") ? String(path.dropFirst()) : path)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }
    func heroImage(_ h: HeroPhoto) -> UIImage? { image("hero/" + h.file) }

    /// More looks for a species (loaded on first use: photos.json is 1 MB). Only the ones shipped in the app.
    func looks(_ slug: String) -> [Look] {
        if lookTable == nil {
            let all = (try? JSONDecoder().decode([String: [Look]].self, from: Data(contentsOf: media.appending(path: "photos.json")))) ?? [:]
            lookTable = all.mapValues { $0.filter { FileManager.default.fileExists(atPath: media.appending(path: $0.file).path) } }
        }
        return lookTable?[slug] ?? []
    }
    private var lookTable: [String: [Look]]?

    /// A bundled photo decoded at no more than `maxPixels` on its long side (tiles don't need the full 1024 px).
    func image(_ path: String, maxPixels: Int) -> UIImage? {
        let key = "\(path)@\(maxPixels)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let url = media.appending(path: path) as CFURL
        guard let src = CGImageSourceCreateWithURL(url, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }

    /// credits.html / privacy.html, shown inside the app
    func page(_ name: String) -> URL { media.appending(path: name) }

    /// Same bird for everyone all day, the same one the web app picks: a cheap hash of the date.
    func dailyBird(_ day: String = DayKey.today) -> Species? {
        guard !species.isEmpty else { return nil }
        var seed: UInt32 = 7
        for c in day.unicodeScalars { seed = seed &* 31 &+ c.value }
        return species[Int(seed % UInt32(species.count))]
    }
}

/// "YYYY-MM-DD" in local time: the day key the streak and the free scan count use.
enum DayKey {
    static func of(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static var today: String { of(.now) }
}
