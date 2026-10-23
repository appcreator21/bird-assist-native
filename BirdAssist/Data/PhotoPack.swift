import Foundation
import BackgroundAssets
import System
import UIKit
import ImageIO

/// The 4,637 More looks photos, as an optional download: an Apple-hosted asset pack ("BirdPhotos", on demand, made by
/// AssetPacks/make_pack.sh). Until it is on the device, each photo is shown from iNaturalist, where it came from.
/// Free and Pro get the same photos.
@MainActor @Observable
final class PhotoPack {
    static let shared = PhotoPack()
    static let id = "BirdPhotos"
    static let photoCount = 4637
    static let birdCount = 817

    enum State: Equatable {
        case notDownloaded
        case downloading(Double)     // 0...1
        case downloaded
        case failed(String)
    }

    private(set) var state: State
    /// The pack's download size in bytes (from the App Store once known; the packed size until then).
    private(set) var bytes = 295_338_772
    var sizeText: String { ByteCountFormatter.string(fromByteCount: Int64((Double(bytes) / 1e6).rounded() * 1e6), countStyle: .file) }
    var isDownloaded: Bool { state == .downloaded }
    var isDownloading: Bool { if case .downloading = state { true } else { false } }
    var progress: Double { if case .downloading(let p) = state { p } else if isDownloaded { 1 } else { 0 } }

    /// Asked for the download at least once (onboarding or Settings): an unfinished one picks up again at launch.
    private static let wantedKey = "photoPackWanted"
    private var job: Task<Void, Never>?

    /// The pack is on this device (any thread).
    nonisolated static func isLocal() -> Bool {
        if #available(iOS 26.4, *) { return AssetPackManager.shared.assetPackIsAvailableLocally(withID: id) }
        return (try? AssetPackManager.shared.url(for: FilePath("looks/" + Catalog.sampleLook))) != nil
    }

    private init() {
        state = Self.isLocal() ? .downloaded : .notDownloaded
        Task { await watch() }
        Task { await refresh() }
    }

    /// At launch: carry on with a download that was started and not finished (the app was closed, or it failed).
    func resumeIfWanted() {
        if !isDownloaded && UserDefaults.standard.bool(forKey: Self.wantedKey) { download() }
    }

    func download() {
        guard !isDownloaded, job == nil else { return }
        UserDefaults.standard.set(true, forKey: Self.wantedKey)
        state = .downloading(0)
        job = Task {
            defer { job = nil }
            do {
                let pack = try await AssetPackManager.shared.assetPack(withID: Self.id)
                bytes = pack.downloadSize > 0 ? pack.downloadSize : bytes
                try await AssetPackManager.shared.ensureLocalAvailability(of: pack)
                LookFiles.reset()
                state = .downloaded
            } catch {
                state = Self.isLocal() ? .downloaded : .failed(Self.explain(error))
            }
        }
    }

    func remove() {
        job?.cancel(); job = nil
        UserDefaults.standard.set(false, forKey: Self.wantedKey)
        Task {
            try? await AssetPackManager.shared.remove(assetPackWithID: Self.id)
            LookFiles.reset()
            state = Self.isLocal() ? .downloaded : .notDownloaded
        }
    }

    /// Progress from the system, which does the downloading (it keeps going when the app is closed).
    private func watch() async {
        for await update in AssetPackManager.shared.statusUpdates(forAssetPackWithID: Self.id) {
            switch update {
            case .began: if !isDownloaded { state = .downloading(max(progress, 0)) }
            case .downloading(_, let p): if !isDownloaded { state = .downloading(min(1, max(progress, p.fractionCompleted))) }
            case .finished: LookFiles.reset(); state = .downloaded
            case .failed(_, let error): if job == nil && !isDownloaded { state = .failed(Self.explain(error)) }
            case .paused: break
            @unknown default: break
            }
        }
    }

    private func refresh() async {
        if let pack = try? await AssetPackManager.shared.assetPack(withID: Self.id), pack.downloadSize > 0 { bytes = pack.downloadSize }
    }

    private static func explain(_ error: Error) -> String {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return "No connection. It will pick up where it left off." }
        return "The download didn’t finish. Try again in a moment."
    }
}

/// Where a look's file is: in the downloaded pack, or nowhere yet. Safe from any thread.
enum LookFiles {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var folder: URL??

    static func reset() { lock.withLock { folder = nil } }

    /// The pack's looks/ folder on disk, or nil while it isn't downloaded.
    static var looks: URL? {
        lock.withLock {
            if let f = folder { return f }
            var found: URL?
            if PhotoPack.isLocal() {
                // any one photo gives the folder (all 4,637 sit side by side)
                found = (try? AssetPackManager.shared.url(for: FilePath("looks/" + Catalog.sampleLook)))?.deletingLastPathComponent()
            }
            folder = .some(found)
            return found
        }
    }

    static func url(_ look: Look) -> URL? {
        guard let dir = looks else { return nil }
        let url = dir.appending(path: look.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }
}

/// More looks photos over the network, from iNaturalist (the medium size for the grid, large for the gallery), kept
/// in a disk cache so a photo seen once also shows later without a connection.
final class LookLoader: @unchecked Sendable {
    static let shared = LookLoader()
    private let session: URLSession
    private let memory = NSCache<NSString, UIImage>()

    private init() {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appending(path: "LookCache")
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 16 << 20, diskCapacity: 400 << 20, directory: dir)
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.timeoutIntervalForRequest = 20
        cfg.waitsForConnectivity = false
        session = URLSession(configuration: cfg)
        memory.totalCostLimit = 80 << 20
    }

    /// The photo, local if downloaded, else from the cache or iNaturalist. nil when offline and never seen.
    func image(_ look: Look, hi: Bool) async -> UIImage? {
        let px = hi ? 1400 : 420
        let key = "\(look.url)@\(px)" as NSString
        if let hit = memory.object(forKey: key) { return hit }
        var img: UIImage?
        if let file = LookFiles.url(look) {
            img = Self.decode(CGImageSourceCreateWithURL(file as CFURL, nil), px)
        } else {
            for s in hi ? [look.hi ?? look.url, look.url] : [look.url, look.hi ?? look.url] {
                guard let url = URL(string: s) else { continue }
                if let (data, resp) = try? await session.data(from: url), (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                   let i = Self.decode(CGImageSourceCreateWithData(data as CFData, nil), px) {
                    img = i; break
                }
            }
        }
        if let img { memory.setObject(img, forKey: key, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4)) }
        return img
    }

    /// Already decoded (no flash when a cell comes back on screen).
    func cached(_ look: Look, hi: Bool) -> UIImage? { memory.object(forKey: "\(look.url)@\(hi ? 1400 : 420)" as NSString) }

    private static func decode(_ src: CGImageSource?, _ px: Int) -> UIImage? {
        guard let src, let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                             kCGImageSourceCreateThumbnailWithTransform: true,
                                                                             kCGImageSourceShouldCacheImmediately: true,
                                                                             kCGImageSourceThumbnailMaxPixelSize: px] as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }
}
