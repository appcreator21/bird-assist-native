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

/// One of a species' "More looks" (photos.json): an iNaturalist photo under CC0 / CC BY / CC BY-SA. Not in the app:
/// they come in the optional BirdPhotos download as looks/<photo id>.jpg (1024 px, MozJPEG quality 65), and are shown
/// from iNaturalist until then (PhotoPack.swift).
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
    /// the iNaturalist photo id, which names the file in the download
    var fileName: String { (url.split(separator: "/").drop { $0 != "photos" }.dropFirst().first.map(String.init) ?? "") + ".jpg" }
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

/// Everything shipped in Media.bundle: the species list, their main photos and the hero photos. The bigger data files
/// are stored LZFSE-compressed (name.lzfse) to keep the app small; `data(_:)` reads either.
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

    /// A Media.bundle file's bytes, from name or (smaller) name.lzfse.
    static func data(_ name: String) -> Data? {
        let media = Bundle.main.url(forResource: "Media", withExtension: "bundle")!
        if let d = try? Data(contentsOf: media.appending(path: name)) { return d }
        guard let z = try? Data(contentsOf: media.appending(path: name + ".lzfse")) else { return nil }
        return try? (z as NSData).decompressed(using: .lzfse) as Data
    }

    /// Any one look's file name (PhotoPack uses it to find the downloaded folder).
    static let sampleLook = "10030245.jpg"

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

    /// "/birds/x.jpg" in species.json -> the file in Media.bundle. Thumbnails ("/birds/t/x.jpg") are made from the main
    /// photo the first time and kept in Caches (the app no longer ships them).
    func image(_ path: String) -> UIImage? {
        if let hit = cache.object(forKey: path as NSString) { return hit }
        if let main = Self.mainForThumb(path) {
            guard let img = thumb(main) else { return nil }
            cache.setObject(img, forKey: path as NSString)
            return img
        }
        let url = media.appending(path: path.hasPrefix("/") ? String(path.dropFirst()) : path)
        guard let img = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(img, forKey: path as NSString)
        return img
    }
    func heroImage(_ h: HeroPhoto) -> UIImage? { image("hero/" + h.file) }

    /// More looks for a species (loaded on first use: photos.json is 1.6 MB). The 4,637 photos in the download.
    func looks(_ slug: String) -> [Look] {
        if lookTable == nil {
            lookTable = Self.data("photos.json").flatMap { try? JSONDecoder().decode([String: [Look]].self, from: $0) } ?? [:]
        }
        return lookTable?[slug] ?? []
    }
    private var lookTable: [String: [Look]]?

    // MARK: thumbnails

    static let thumbPixels = 360
    static let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0"
    private static let thumbDir: URL = {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "Thumbs/" + build)   // per build: an update may change a photo
        if let old = try? FileManager.default.contentsOfDirectory(atPath: dir.deletingLastPathComponent().path) {
            for o in old where o != build { try? FileManager.default.removeItem(at: dir.deletingLastPathComponent().appending(path: o)) }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// "/birds/t/x.jpg" -> "birds/x.jpg"
    static func mainForThumb(_ path: String) -> String? {
        let p = path.hasPrefix("/") ? String(path.dropFirst()) : path
        return p.hasPrefix("birds/t/") ? "birds/" + p.dropFirst(8) : nil
    }

    /// A species' 360 px thumbnail: from Caches, or made from the main photo (and saved for next time).
    private func thumb(_ main: String) -> UIImage? {
        let file = Self.thumbDir.appending(path: (main as NSString).lastPathComponent)
        if let img = UIImage(contentsOfFile: file.path) { return img }
        return Self.makeThumb(media.appending(path: main), to: file)
    }

    @discardableResult
    private static func makeThumb(_ src: URL, to file: URL) -> UIImage? {
        guard let s = CGImageSourceCreateWithURL(src as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                 kCGImageSourceCreateThumbnailWithTransform: true,
                                                                 kCGImageSourceThumbnailMaxPixelSize: thumbPixels] as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        if let jpg = img.jpegData(compressionQuality: 0.82) { try? jpg.write(to: file, options: .atomic) }
        return img
    }

    /// Makes every missing thumbnail once, in the background, so lists never wait on one (first launch, ~a few seconds).
    func warmThumbnails() {
        let jobs = species.compactMap { sp -> (URL, URL)? in
            guard let main = Self.mainForThumb(sp.thumb) else { return nil }
            let file = Self.thumbDir.appending(path: (main as NSString).lastPathComponent)
            return FileManager.default.fileExists(atPath: file.path) ? nil : (media.appending(path: main), file)
        }
        guard !jobs.isEmpty else { return }
        Task.detached(priority: .utility) {
            for (src, file) in jobs { autoreleasepool { _ = Self.makeThumb(src, to: file) } }
        }
    }

    /// A bundled photo decoded at no more than `maxPixels` on its long side (tiles don't need the full 1024 px).
    func image(_ path: String, maxPixels: Int) -> UIImage? {
        let key = "\(path)@\(maxPixels)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let url = media.appending(path: Self.mainForThumb(path) ?? (path.hasPrefix("/") ? String(path.dropFirst()) : path)) as CFURL
        guard let src = CGImageSourceCreateWithURL(url, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                   kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key)
        return img
    }

    /// credits.html / privacy.html, shown inside the app (a compressed one is unpacked to Caches first)
    func page(_ name: String) -> URL {
        let plain = media.appending(path: name)
        if FileManager.default.fileExists(atPath: plain.path) { return plain }
        let out = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "Pages/\(Self.build)/" + name)
        if !FileManager.default.fileExists(atPath: out.path), let d = Self.data(name) {
            try? FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? d.write(to: out, options: .atomic)
        }
        return out
    }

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
