import Accelerate
import CoreML
import Foundation

/// Sound ID on the phone: a recording -> the sound model's picture -> the model -> top five.
/// The picture is sound/mel.py re-implemented line for line (as listen-worker.js is). Change a constant there, change it here:
///   mono 32 kHz -> 1024-sample periodic Hann windows every 320 samples (100 columns a second) -> power spectrum ->
///   128 triangular HTK mel bands, 50 Hz to 11 kHz -> decibels -> clipped to [-70, 50] dB as 256 steps -> 0..1,
///   highest band in row 0. The model sees 5 s windows every 2.5 s (at most 8), short recordings looped.
final class SoundID: @unchecked Sendable {
    static let shared = SoundID()
    static let sr = 32000.0, nFFT = 1024, hop = 320, nMels = 128, fMin = 50.0, fMax = 11000.0, dbLo = -70.0, dbHi = 50.0
    static let win = 500, step = 250, maxWindows = 8
    static let listenMin = 3.0, listenMax = 15.0, uploadMax = 22.5   // seconds (app.js)

    struct Config: Decodable { let slugs: [String]; let temperature: Double; let noBirdBelow: Double }
    let config: Config
    private let queue = DispatchQueue(label: "bird.sound", qos: .userInitiated)
    private var model: MLModel?

    // mel.py filterbank(): stored as Float32 like FB there; the periodic Hann window, Float32 like WINDOW
    private let bands: [(first: Int, w: [Double])]
    private let window: [Double]
    private let fftSetup: FFTSetupD
    private let log2n = vDSP_Length(10)

    private init() {
        let url = Bundle.main.url(forResource: "Media", withExtension: "bundle")!.appending(path: "sound.json")
        config = try! JSONDecoder().decode(Config.self, from: Data(contentsOf: url))
        let hz2mel = { (f: Double) in 2595 * log10(1 + f / 700) }, mel2hz = { (m: Double) in 700 * (pow(10, m / 2595) - 1) }
        let lo = hz2mel(Self.fMin), hi = hz2mel(Self.fMax)
        let edges = (0..<(Self.nMels + 2)).map { mel2hz(lo + (hi - lo) * Double($0) / Double(Self.nMels + 1)) }
        let bins = Self.nFFT / 2 + 1
        bands = (0..<Self.nMels).map { m in
            let (a, b, c) = (edges[m], edges[m + 1], edges[m + 2])
            var first = -1, w: [Double] = []
            for k in 0..<bins {
                let f = Double(k) * Self.sr / Double(Self.nFFT)
                let v = Double(Float(max(0, min((f - a) / (b - a), (c - f) / (c - b)))))   // float32 as in mel.py
                if v > 0 { if first < 0 { first = k }; w.append(v) }
            }
            return (max(first, 0), w)
        }
        window = (0..<Self.nFFT).map { Double(Float(0.5 - 0.5 * cos(2 * Double.pi * Double($0) / Double(Self.nFFT)))) }
        fftSetup = vDSP_create_fftsetupD(log2n, FFTRadix(kFFTRadix2))!
    }

    func warmUp() { queue.async { _ = try? self.loadModel() } }

    private func loadModel() throws -> MLModel {
        if let m = model { return m }
        let cfg = MLModelConfiguration()
        #if targetEnvironment(simulator)
        cfg.computeUnits = .cpuOnly
        #else
        cfg.computeUnits = .all
        #endif
        let m = try MLModel(contentsOf: Bundle.main.url(forResource: "BirdSound", withExtension: "mlmodelc")!, configuration: cfg)
        model = m
        return m
    }

    // MARK: the picture

    /// pcm (mono, 32 kHz) -> the 256-step values (0...255), row 0 = highest band, `frames` columns. No padding past
    /// the end: frames = 1 + (len - 1024) / 320, as mel.py.
    func logmel(_ input: [Float]) -> (q: [UInt8], frames: Int) {
        var pcm = input
        if pcm.count < Self.nFFT { pcm += [Float](repeating: 0, count: Self.nFFT - pcm.count) }
        let frames = 1 + (pcm.count - Self.nFFT) / Self.hop
        var out = [UInt8](repeating: 0, count: Self.nMels * frames)
        let half = Self.nFFT / 2
        var re = [Double](repeating: 0, count: half), im = [Double](repeating: 0, count: half)
        var frame = [Double](repeating: 0, count: Self.nFFT), power = [Double](repeating: 0, count: half + 1)
        let scale = 255.0 / (Self.dbHi - Self.dbLo)
        for t in 0..<frames {
            let at = t * Self.hop
            for i in 0..<Self.nFFT { frame[i] = Double(Float(pcm[at + i] * Float(window[i]))) }   // float32 product, as numpy
            re.withUnsafeMutableBufferPointer { rp in
                im.withUnsafeMutableBufferPointer { ip in
                    var split = DSPDoubleSplitComplex(realp: rp.baseAddress!, imagp: ip.baseAddress!)
                    frame.withUnsafeBufferPointer { fp in
                        fp.baseAddress!.withMemoryRebound(to: DSPDoubleComplex.self, capacity: half) { vDSP_ctozD($0, 2, &split, 1, vDSP_Length(half)) }
                    }
                    vDSP_fft_zripD(fftSetup, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
                    // zrip returns 2x the DFT, DC and Nyquist packed into element 0
                    power[0] = pow(rp[0] / 2, 2)
                    power[half] = pow(ip[0] / 2, 2)
                    for k in 1..<half { power[k] = (rp[k] * rp[k] + ip[k] * ip[k]) / 4 }
                }
            }
            for m in 0..<Self.nMels {
                let b = bands[m]
                var e = 0.0
                for k in 0..<b.w.count { e += power[b.first + k] * b.w[k] }
                let db = 10 * log10(e + 1e-10)
                let v = ((db - Self.dbLo) * scale).rounded(.toNearestOrEven)   // numpy round: half to even
                out[(Self.nMels - 1 - m) * frames + t] = UInt8(min(255, max(0, v)))
            }
        }
        return (out, frames)
    }

    // MARK: identify

    struct Result { let guesses: [Guess]; let ms: Int; let tuned: RangeFilter.Tuned? }

    /// pcm: mono 32 kHz. month/lat/lon: what the location + season filter uses (month 0 = stay out).
    func identify(_ pcm: [Float], month: Int, lat: Double?, lon: Double?) async throws -> Result {
        try await withCheckedThrowingContinuation { done in
            queue.async {
                do {
                    let model = try self.loadModel()
                    let t0 = CFAbsoluteTimeGetCurrent()
                    let (q, frames) = self.logmel(pcm)
                    var starts: [Int] = []
                    var s = 0
                    while s <= max(0, frames - Self.win) && starts.count < Self.maxWindows { starts.append(s); s += Self.step }
                    var avg = [Double](repeating: 0, count: self.config.slugs.count)
                    let arr = try MLMultiArray(shape: [1, 1, NSNumber(value: Self.nMels), NSNumber(value: Self.win)], dataType: .float32)
                    for st in starts {
                        arr.withUnsafeMutableBufferPointer(ofType: Float.self) { buf, _ in
                            for r in 0..<Self.nMels {
                                for c in 0..<Self.win {   // short recordings are looped
                                    buf[r * Self.win + c] = Float(q[r * frames + (frames >= Self.win ? st + c : c % frames)]) / 255
                                }
                            }
                        }
                        let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["mel": MLFeatureValue(multiArray: arr)]))
                        let p = softmax(out.featureValue(for: "logits")!.multiArrayValue!.floats().map(Double.init))
                        for i in 0..<avg.count { avg[i] += p[i] / Double(starts.count) }
                    }
                    let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                    // sharpen with the temperature fitted on held-out recordings, then lay the 488 sound species onto the
                    // full 829-species list so the location + season filter applies exactly as for photos
                    let sharp = avg.map { pow($0, 1 / self.config.temperature) }, sum = sharp.reduce(0, +)
                    var full = [Double](repeating: 0, count: Catalog.shared.species.count)
                    for (i, slug) in self.config.slugs.enumerated() { if let k = Catalog.shared.index(of: slug) { full[k] = sharp[i] / sum } }
                    let filtered = RangeFilter.shared.apply(full, month: month, lat: lat, lon: lon)
                    let top = filtered.probs.enumerated().sorted { $0.element > $1.element }.prefix(5)
                    done.resume(returning: Result(guesses: top.map { Guess(slug: Catalog.shared.species[$0.offset].slug, prob: $0.element) }, ms: ms, tuned: filtered.tuned))
                } catch { done.resume(throwing: error) }
            }
        }
    }

    /// n bar heights (6...100) tracing how loud the recording is from start to end (app.js loudness()).
    static func loudness(_ pcm: [Float], bars n: Int) -> [Double] {
        let size = max(1, pcm.count / n)
        var bars: [Double] = [], top = 1e-6
        for i in 0..<n {
            var sum = 0.0, k = i * size
            while k < min(pcm.count, (i + 1) * size) { sum += Double(pcm[k] * pcm[k]); k += 4 }
            let v = sqrt(sum / Double(max(1, size / 4))); bars.append(v); top = max(top, v)
        }
        return bars.map { (6 + 94 * pow($0 / top, 0.7)).rounded() }
    }
}
