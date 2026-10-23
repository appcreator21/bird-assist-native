import Foundation

/// Location + season filter, ported line for line from range.js. range.bin holds how often each species is seen in
/// each 2-degree cell in each month (iNaturalist sightings), stored as log10(frequency) scaled to 0..255. The model's
/// probabilities are multiplied by frequency^alpha, so birds that occur there and then move up; nothing is ruled out.
final class RangeFilter {
    static let shared = RangeFilter()

    enum Tuned: String, Codable { case place, season }
    enum Rarity: String { case common, uncommon, rare, unusual }

    private struct Meta: Decodable {
        let step: Double, months: Int, species: Int, logMin: Double, alpha: Double, alphaSeason: Double
        let cells: [String: Int]
    }
    private let meta: Meta?
    private let table: [UInt8]

    private init() {
        let media = Bundle.main.url(forResource: "Media", withExtension: "bundle")!
        meta = try? JSONDecoder().decode(Meta.self, from: Data(contentsOf: media.appending(path: "range.json")))
        table = Catalog.data("range.bin").map { [UInt8]($0) } ?? []   // stored as range.bin.lzfse
    }

    /// The cell's row, looked up by its south-west corner, e.g. "32,-112"; nil outside the table.
    private func row(_ lat: Double, _ lon: Double) -> Int? {
        guard let m = meta else { return nil }
        let key = "\(Self.corner(lat, m.step)),\(Self.corner(lon, m.step))"
        return m.cells[key]
    }
    private static func corner(_ v: Double, _ step: Double) -> String {
        let c = (v / step).rounded(.down) * step
        return c == c.rounded() ? String(Int(c)) : String(c)   // JS prints 32 not 32.0
    }

    /// The n species most often seen there that month (indexes into the species list), or nil outside the table.
    func common(lat: Double, lon: Double, month: Int, n: Int) -> [Int]? {
        guard let m = meta, let r = row(lat, lon) else { return nil }
        let at = (r * m.months + month - 1) * m.species
        return Array((0..<m.species).sorted { table[at + $0] > table[at + $1] || (table[at + $0] == table[at + $1] && $0 < $1) }.prefix(n))
    }

    /// How usual species i is there that month: one of the ~40 most seen, further down, far down, or not seen at all.
    func rarity(lat: Double?, lon: Double?, month: Int, species i: Int?) -> Rarity? {
        guard let m = meta, let lat, let lon, let i, i >= 0, month > 0, let r = row(lat, lon) else { return nil }
        let at = (r * m.months + month - 1) * m.species, v = table[at + i]
        if v == 0 { return .unusual }
        var above = 0
        for j in 0..<m.species where table[at + j] > v { above += 1 }
        return above < 40 ? .common : above < 120 ? .uncommon : .rare
    }

    /// probs: one per species, temperature already applied. month: 0 = "None" (whole year), 1-12; lat/lon optional.
    func apply(_ probs: [Double], month: Int, lat: Double?, lon: Double?) -> (probs: [Double], tuned: Tuned?) {
        guard let m = meta, !table.isEmpty, (0...12).contains(month), probs.count == m.species else { return (probs, nil) }
        if month == 0 && (lat == nil || lon == nil) { return (probs, nil) }   // no month and no place: nothing to go on
        var r = table.count / (m.months * m.species) - 1, alpha = m.alphaSeason, tuned = Tuned.season   // last row: country-wide
        if let lat, let lon, let hit = row(lat, lon) { r = hit; alpha = m.alpha; tuned = .place }
        if alpha == 0 { return (probs, nil) }   // tuning found this case is better left alone
        let f = { (v: UInt8) in pow(10, m.logMin * (1 - Double(v) / 255)) }
        var out = [Double](repeating: 0, count: probs.count), sum = 0.0
        for i in 0..<probs.count {
            var freq: Double
            if month == 0 {
                freq = 0
                for mo in 0..<m.months { freq += f(table[(r * m.months + mo) * m.species + i]) }
                freq /= Double(m.months)
            } else { freq = f(table[(r * m.months + month - 1) * m.species + i]) }
            out[i] = probs[i] * pow(freq, alpha); sum += out[i]
        }
        return (out.map { $0 / sum }, tuned)
    }
}
