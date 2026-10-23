import SwiftUI

/// One photo on its way through crop -> scanning -> result.
@Observable final class ScanSession: Identifiable {
    enum Phase { case quick, crop, scanning, result, failed }   // quick: Live Lens, straight to the answer
    let id = UUID()
    enum Kind { case photo, sound }
    let kind: Kind
    let image: UIImage
    let data: Data?
    let where_: ScanWhere
    var phase: Phase = .crop

    // crop (app.js `crop`): image pixels shown at scale s, its top-left at (x, y) inside the S x S stage
    var s: CGFloat = 0
    var x: CGFloat = 0
    var y: CGFloat = 0
    var stage: CGFloat = 0
    var bird: BirdModels.Box?
    var touched = false
    var hint: Hint = .finding
    enum Hint: String { case finding = "Finding the bird…", framed = "Framed on the bird. Drag or pinch to adjust", moved = "Tap here to frame the bird again",
                       none = "Couldn't spot the bird. Pinch and drag until it fills the frame" }

    // result
    var square: UIImage?
    var guesses: [Guess] = []
    var ms = 0
    var error: String?
    var record: ScanRecord?
    var showAnyway = false
    var tuned: RangeFilter.Tuned?
    var month = 0
    var lat: Double?
    var lon: Double?
    var fresh = true

    // sound: the recording (mono 32 kHz), its loudness bars, and whether it was made here and now (vs a file)
    var pcm: [Float] = []
    var wave: [Double] = []
    var live = false
    var recordingURL: URL?

    init(image: UIImage, data: Data?) { kind = .photo; self.image = image; self.data = data; where_ = ScanWhere(photoData: data) }

    /// A recording, straight to the scan screen.
    init(sound pcm: [Float], where_: ScanWhere, live: Bool) {
        kind = .sound; image = UIImage(); data = nil
        self.pcm = pcm; self.where_ = where_; self.live = live
        wave = SoundID.loudness(pcm, bars: 37)
        phase = .scanning
    }

    /// A past scan from Recent scans, straight to its result.
    init(record: ScanRecord) {
        kind = record.kind == "sound" ? .sound : .photo
        recordingURL = record.kind == "sound" ? AudioIO.url(for: record.id) : nil
        image = record.photo.flatMap(UIImage.init(data:)) ?? UIImage()
        data = nil
        where_ = ScanWhere()
        tuned = record.tuned.flatMap(RangeFilter.Tuned.init(rawValue:))
        month = record.month; lat = record.lat; lon = record.lon
        square = record.kind == "sound" ? nil : image
        guesses = record.guesses
        ms = record.ms
        self.record = record
        phase = .result
        fresh = false
    }

    static let maxZoom: CGFloat = 8
    static let birdMargin: CGFloat = 1.35   // the frame is this much wider than the bird, so wing tips and tail stay in

    var w: CGFloat { image.size.width }
    var h: CGFloat { image.size.height }
    var minScale: CGFloat { stage > 0 ? max(stage / w, stage / h) : 1 }

    func layout(_ side: CGFloat) {
        guard side > 0, side != stage else { return }
        if s == 0 || stage == 0 {
            stage = side
            s = minScale; x = (stage - w * s) / 2; y = (stage - h * s) / 2
        } else {   // a new size (rotated, resized, the Duo opened): the same crop, at the new scale
            let r = side / stage
            stage = side; s *= r; x *= r; y *= r
        }
        clamp()
    }

    func clamp() {
        s = min(minScale * Self.maxZoom, max(minScale, s))
        x = min(0, max(stage - w * s, x))
        y = min(0, max(stage - h * s, y))
    }

    func zoom(by factor: CGFloat, at p: CGPoint) {
        let ns = min(minScale * Self.maxZoom, max(minScale, s * factor)), r = ns / s
        x = p.x - (p.x - x) * r
        y = p.y - (p.y - y) * r
        s = ns
        clamp()
    }

    func frameBird() {
        guard let b = bird, stage > 0 else { return }
        let short = min(w, h)
        let side = min(short, max(max(b.w, b.h) * Self.birdMargin, short / Self.maxZoom))
        s = stage / side
        x = stage / 2 - b.cx * s
        y = stage / 2 - b.cy * s
        clamp()
    }

    /// The square the user framed, at 448 px (what the web app hands the model and keeps for Recent scans).
    func croppedSquare() -> UIImage {
        guard let cg = image.cgImage else { return image }
        let side = stage / s
        let r = CGRect(x: -x / s, y: -y / s, width: side, height: side).integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard let part = cg.cropping(to: r) else { return image }
        return UIImage(cgImage: BirdModels.resized(part, to: 448))
    }
}
