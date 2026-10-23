import Foundation
import ImageIO

/// What one scan is judged by (app.js scanContext): the photo's own place and month when it has them, else the
/// phone's location and today's month, unless the person chose otherwise in "Where and when".
@Observable final class ScanWhere {
    enum Mode { case auto, pick, none }
    struct Picked: Equatable { let name: String; let lat: Double; let lon: Double }

    /// Read from the photo file (EXIF date and GPS), when it has them.
    let photoMonth: Int?
    let photoCoords: Location.Coords?
    /// true for a live recording: the place is always the phone's and the month is now
    let live: Bool

    var mode: Mode = .auto
    var picked: Picked?
    var month: Int?          // nil = automatic, 0 = "None" (any time), 1-12

    init(photoData: Data? = nil, live: Bool = false) {
        self.live = live
        let info = photoData.flatMap(Self.readPhotoInfo)
        photoMonth = live ? nil : info?.month
        photoCoords = live ? nil : info?.coords
    }

    /// The automatic place: the photo's own, else the phone's (only when location is on).
    var autoCoords: Location.Coords? { photoCoords ?? Location.shared.here }
    var autoIsPhoto: Bool { photoCoords != nil }
    var autoMonth: Int { photoMonth ?? Calendar.current.component(.month, from: .now) }

    /// What the filter gets: month 0-12 and an optional place.
    var context: (month: Int, lat: Double?, lon: Double?) {
        let here: Location.Coords? = switch mode {
        case .pick: picked.map { Location.Coords(lat: $0.lat, lon: $0.lon) }
        case .none: nil
        case .auto: autoCoords
        }
        return (month == 0 ? 0 : month ?? autoMonth, here?.lat, here?.lon)
    }

    /// The pill on the crop and listen screens.
    var pillText: String {
        let ctx = context
        let mo = ctx.month > 0 ? Self.shortMonth(ctx.month) : "Any month"
        var place: String?
        if mode == .pick { place = picked?.name.components(separatedBy: ",").first }
        else if ctx.lat != nil { place = (mode == .auto && autoIsPhoto) ? "Where it was taken" : (Location.shared.placeName?.replacingOccurrences(of: "near ", with: "").components(separatedBy: ",").first ?? "Your location") }
        if let place { return "\(place) · \(mo)" }
        if month == 0 { return "No place or month" }
        if month != nil { return "Any place · \(mo)" }
        return "Add place and month"
    }
    var pillIsSet: Bool { context.lat != nil || month != nil }

    static let months = Calendar.current.monthSymbols
    static func shortMonth(_ m: Int) -> String { Calendar.current.shortMonthSymbols[m - 1] }

    /// Month taken and GPS position from the image file's metadata.
    static func readPhotoInfo(_ data: Data) -> (month: Int?, coords: Location.Coords?)? {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return nil }
        var month: Int?
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        if let date = (exif?[kCGImagePropertyExifDateTimeOriginal] ?? exif?[kCGImagePropertyExifDateTimeDigitized] ?? tiff?[kCGImagePropertyTIFFDateTime]) as? String,
           date.count >= 7, let m = Int(date.dropFirst(5).prefix(2)), (1...12).contains(m) { month = m }   // "YYYY:MM:DD hh:mm:ss"
        var coords: Location.Coords?
        if let gps = props[kCGImagePropertyGPSDictionary] as? [CFString: Any],
           var lat = gps[kCGImagePropertyGPSLatitude] as? Double, var lon = gps[kCGImagePropertyGPSLongitude] as? Double, lat != 0 || lon != 0 {
            if (gps[kCGImagePropertyGPSLatitudeRef] as? String) == "S" { lat = -lat }
            if (gps[kCGImagePropertyGPSLongitudeRef] as? String) == "W" { lon = -lon }
            coords = Location.Coords(lat: lat, lon: lon)
        }
        return month == nil && coords == nil ? nil : (month, coords)
    }
}
