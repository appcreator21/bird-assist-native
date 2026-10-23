import CoreML
import UIKit

/// The on-device models (made from the web app's ONNX files by Bird Assist Commercial/coreml/c2_convert_mac.py and
/// checked there against them). Loaded once, off the main thread, as the app opens.
final class BirdModels: @unchecked Sendable {
    static let shared = BirdModels()
    static let photoTemperature = 0.75
    static let noBirdBelow = 0.3   // top confidence under this reads "No bird detected"

    private let queue = DispatchQueue(label: "bird.models", qos: .userInitiated)
    private var photo: MLModel?
    private var finder: MLModel?

    func warmUp() { queue.async { _ = try? self.photoModel(); _ = try? self.finderModel() } }

    private func load(_ name: String) throws -> MLModel {
        let cfg = MLModelConfiguration()
        #if targetEnvironment(simulator)
        cfg.computeUnits = .cpuOnly   // the Simulator's GPU path returns zeros; phones use the Neural Engine
        #else
        cfg.computeUnits = .cpuAndNeuralEngine   // the GPU isn't allowed in the background (photo scan keeps going there)
        #endif
        guard let url = Bundle.main.url(forResource: name, withExtension: "mlmodelc") else { throw CocoaError(.fileNoSuchFile) }
        return try MLModel(contentsOf: url, configuration: cfg)
    }
    private func photoModel() throws -> MLModel { if let m = photo { return m }; let m = try load("BirdPhoto"); photo = m; return m }
    private func finderModel() throws -> MLModel { if let m = finder { return m }; let m = try load("BirdFinder"); finder = m; return m }

    // MARK: photo ID

    /// square: the user's crop. Returns probabilities for all 829 species (temperature applied) and the model time.
    func identify(_ square: CGImage) async throws -> (probs: [Double], ms: Int) {
        try await withCheckedThrowingContinuation { done in
            queue.async {
                do {
                    let model = try self.photoModel()
                    let input = Self.resized(square, to: 224)
                    let value = try MLFeatureValue(cgImage: input, constraint: model.modelDescription.inputDescriptionsByName["image"]!.imageConstraint!)
                    let t0 = CFAbsoluteTimeGetCurrent()
                    let out = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": value]))
                    let ms = Int((CFAbsoluteTimeGetCurrent() - t0) * 1000)
                    let logits = out.featureValue(for: "logits")!.multiArrayValue!.floats()
                    done.resume(returning: (softmax(logits.map(Double.init), temperature: Self.photoTemperature), ms))
                } catch { done.resume(throwing: error) }
            }
        }
    }

    // MARK: bird finder (detect.js)

    struct Box { var cx, cy, w, h, score: Double }
    private static let det = 416, birdClass = 14, sure = 0.3, maybe = 0.15
    private static let grid: [(Double, Double, Double)] = [8, 16, 32].flatMap { s in
        (0..<(416 / s)).flatMap { y in (0..<(416 / s)).map { x in (Double(x), Double(y), Double(s)) } }
    }

    /// The bird the photo is of, in image pixels, or nil. Five close-up looks when the first look isn't sure.
    func findBird(in image: CGImage) async -> Box? {
        await withCheckedContinuation { done in
            queue.async {
                guard let model = try? self.finderModel() else { return done.resume(returning: nil) }
                let W = Double(image.width), H = Double(image.height)
                var boxes = self.look(model, image, CGRect(x: 0, y: 0, width: W, height: H))
                if !boxes.contains(where: { $0.score >= Self.sure }) {
                    let tw = (W * 0.6).rounded(.down), th = (H * 0.6).rounded(.down)
                    for (x, y) in [(0, 0), (W - tw, 0), (0, H - th), (W - tw, H - th), ((W - tw) / 2, (H - th) / 2)] {
                        boxes += self.look(model, image, CGRect(x: x.rounded(.down), y: y.rounded(.down), width: tw, height: th))
                    }
                }
                // a confident bird that also fills more of the photo wins (the one the photo is of, not one behind it)
                let best = boxes.max { a, b in Self.rank(a, W, H) < Self.rank(b, W, H) }
                done.resume(returning: best)
            }
        }
    }

    // MARK: fast paths for the photo library scan and Live Lens (call from a background thread, never from `queue`)

    /// One look at the whole image (no close-ups): the best bird, or nil. ~5 ms on the Neural Engine.
    func quickFind(_ image: CGImage) -> Box? { if case .bird(let b) = find(image) { return b }; return nil }

    enum Find { case bird(Box), none, failed }
    /// Like quickFind, but tells "no bird" apart from "the model couldn't run" (so a photo isn't marked as looked at).
    func find(_ image: CGImage) -> Find {
        queue.sync {
            guard let model = try? finderModel() else { return .failed }
            let W = Double(image.width), H = Double(image.height)
            lookFailed = false
            let best = look(model, image, CGRect(x: 0, y: 0, width: W, height: H)).max { Self.rank($0, W, H) < Self.rank($1, W, H) }
            if lookFailed { return .failed }
            return best.map(Find.bird) ?? .none
        }
    }
    private var lookFailed = false

    /// The square around a bird, as the crop screen frames it (1.35x the bird, at least 1/8 of the short side).
    static func square(around b: Box, in image: CGImage) -> CGImage? {
        let W = Double(image.width), H = Double(image.height), short = min(W, H)
        let side = min(short, max(max(b.w, b.h) * 1.35, short / 8))
        let x = min(max(0, b.cx - side / 2), W - side), y = min(max(0, b.cy - side / 2), H - side)
        return image.cropping(to: CGRect(x: x, y: y, width: side, height: side).integral)
    }

    /// Photo ID without the async wrapper: probabilities for the 829 species, temperature applied.
    func classify(_ square: CGImage) -> [Double]? {
        queue.sync {
            guard let model = try? photoModel(),
                  let c = model.modelDescription.inputDescriptionsByName["image"]?.imageConstraint,
                  let v = try? MLFeatureValue(cgImage: Self.resized(square, to: 224), constraint: c),
                  let out = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": v])),
                  let logits = out.featureValue(for: "logits")?.multiArrayValue else { return nil }
            return softmax(logits.floats().map(Double.init), temperature: Self.photoTemperature)
        }
    }

    private static func rank(_ b: Box, _ W: Double, _ H: Double) -> Double { b.score * sqrt(sqrt(b.w * b.h) / max(W, H)) }

    /// One look at region r of the image: letterboxed top-left on grey 114 at 416 px, as the detector was trained.
    private func look(_ model: MLModel, _ image: CGImage, _ r: CGRect) -> [Box] {
        let det = Double(Self.det), k = det / max(r.width, r.height)
        let ctx = CGContext(data: nil, width: Self.det, height: Self.det, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.setFillColor(CGColor(srgbRed: 114 / 255, green: 114 / 255, blue: 114 / 255, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: det, height: det))
        ctx.interpolationQuality = .medium
        guard let part = image.cropping(to: r) else { return [] }
        let w = (r.width * k).rounded(), h = (r.height * k).rounded()
        ctx.draw(part, in: CGRect(x: 0, y: det - h, width: w, height: h))   // Core Graphics counts y from the bottom
        guard let canvas = ctx.makeImage(),
              let value = try? MLFeatureValue(cgImage: canvas, constraint: model.modelDescription.inputDescriptionsByName["images"]!.imageConstraint!),
              let out = try? model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["images": value])),
              let arr = out.featureValue(for: "output")?.multiArrayValue else { lookFailed = true; return [] }
        let o = arr.floats()
        var boxes: [Box] = []
        for (a, g) in Self.grid.enumerated() {
            let i = a * 85
            let score = Double(o[i + 4] * o[i + 5 + Self.birdClass])
            if score < Self.maybe { continue }
            let s = g.2
            boxes.append(Box(cx: r.minX + (Double(o[i]) + g.0) * s / k, cy: r.minY + (Double(o[i + 1]) + g.1) * s / k,
                             w: exp(Double(o[i + 2])) * s / k, h: exp(Double(o[i + 3])) * s / k, score: score))
        }
        return boxes
    }

    /// A square image scaled to side x side with high-quality filtering (the web app's canvas drawImage).
    static func resized(_ img: CGImage, to side: Int) -> CGImage {
        if img.width == side && img.height == side { return img }
        let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: side, height: side))
        return ctx.makeImage()!
    }
}

func softmax(_ z: [Double], temperature t: Double = 1) -> [Double] {
    let m = z.max() ?? 0
    let e = z.map { exp(($0 - m) / t) }
    let s = e.reduce(0, +)
    return e.map { $0 / s }
}

extension MLMultiArray {
    /// All values as Float, in logical (row-major) order, whatever the storage type.
    func floats() -> [Float] {
        let n = count, dims = shape.map(\.intValue)
        var expect = 1, contiguous = true
        for d in stride(from: dims.count - 1, through: 0, by: -1) {
            if dims[d] > 1 && strides[d].intValue != expect { contiguous = false }
            expect *= dims[d]
        }
        if contiguous {
            switch dataType {
            case .float16: return withUnsafeBufferPointer(ofType: Float16.self) { $0.prefix(n).map(Float.init) }
            case .float32: return withUnsafeBufferPointer(ofType: Float.self) { Array($0.prefix(n)) }
            case .double: return withUnsafeBufferPointer(ofType: Double.self) { $0.prefix(n).map(Float.init) }
            default: break
            }
        }
        // padded or unusual layout: walk the logical indices
        var out = [Float](repeating: 0, count: n), idx = [Int](repeating: 0, count: dims.count)
        for k in 0..<n {
            var r = k
            for d in stride(from: dims.count - 1, through: 0, by: -1) { idx[d] = r % dims[d]; r /= dims[d] }
            out[k] = self[idx.map { NSNumber(value: $0) }].floatValue
        }
        return out
    }
}
