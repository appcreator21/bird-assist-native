import BackgroundTasks
import Photos
import UIKit
import UserNotifications

/// Photo Library Scan: looks through the photos on this iPhone, finds the ones with a bird in them, identifies each
/// bird (with the photo's own place and month for the location filter) and groups them by species, so a life list can
/// be built from photos the person already took. Everything runs on the phone. Photos only in iCloud are skipped
/// (nothing is downloaded). What has been scanned, and what was found, is kept so the next scan only looks at new photos.
@Observable final class PhotoScanner {
    static let shared = PhotoScanner()

    struct Hit: Codable, Hashable, Identifiable {
        let asset: String       // PHAsset.localIdentifier
        let slug: String
        let prob: Double
        let date: Date?
        var id: String { asset }
    }

    enum State: Equatable { case idle, needsAccess, denied, scanning, done }
    private(set) var state: State = .idle
    private(set) var total = 0
    private(set) var done = 0
    private(set) var hits: [Hit] = []
    private(set) var excluded: Set<String> = []      // photos the person said aren't that bird
    private(set) var lastScan: Date?
    private(set) var confirmed: Set<String> = []     // doubtful species the person said are right
    private var stopFlag = false
    private var scanned: Set<String> = []
    private var pending: Pending?                     // a scan that hasn't finished: resumed when the app opens

    /// The scope of an unfinished scan, saved so it can carry on after iOS stops the app.
    struct Pending: Codable { var kind: String; var from: Date?; var to: Date?; var ids: [String]? }

    static let minBird = 0.35        // bird finder score to count as "a bird is in this photo"
    static let minSure = 0.5         // identification confidence to report it
    static let sure = 0.7            // above this it's ticked to add by default

    private var folder: URL {
        let f = URL.documentsDirectory.appending(path: "photoscan")
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }
    private struct Saved: Codable {
        var scanned: [String]; var hits: [Hit]; var excluded: [String]; var lastScan: Date?
        var confirmed: [String]?; var pending: Pending?
    }

    private init() {
        if let d = try? Data(contentsOf: folder.appending(path: "state.json")), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            scanned = Set(s.scanned); hits = s.hits; excluded = Set(s.excluded); lastScan = s.lastScan
            confirmed = Set(s.confirmed ?? []); pending = s.pending
            if !hits.isEmpty || lastScan != nil { state = .done }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log("memory warning at \(self?.done ?? 0)")
            Catalog.shared.dropCache()
        }
    }

    /// Lines in Documents/photoscan/scan.log: what happened to each scan, for working out a failure.
    func log(_ line: String) {
        let url = folder.appending(path: "scan.log"), text = "\(Date.now.formatted(.iso8601)) \(line)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(text.utf8)); try? h.close() }
        else { try? Data(text.utf8).write(to: url) }
    }

    /// An unfinished scan (stopped by iOS, or the app was closed) carries on when the app is opened again.
    func resumeIfNeeded() {
        guard state != .scanning, let p = pending else { return }
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return }
        log("resuming unfinished scan (\(p.kind))")
        switch p.kind {
        case "range": if let f = p.from, let t = p.to { scan(.range(from: f, to: t)) }
        case "picked": scan(.picked(p.ids ?? []))
        default: scan(.all)
        }
    }

    private func save() {
        let s = Saved(scanned: Array(scanned), hits: hits, excluded: Array(excluded), lastScan: lastScan, confirmed: Array(confirmed), pending: pending)
        try? JSONEncoder().encode(s).write(to: folder.appending(path: "state.json"))
    }

    func cropURL(_ asset: String) -> URL { folder.appending(path: asset.replacingOccurrences(of: "/", with: "_") + ".jpg") }
    func crop(_ asset: String) -> UIImage? { UIImage(contentsOfFile: cropURL(asset).path) }

    // MARK: results, grouped

    struct Group: Identifiable {
        let slug: String
        let hits: [Hit]
        var id: String { slug }
        var best: Hit { hits.max { $0.prob < $1.prob }! }
        var first: Date? { hits.compactMap(\.date).min() }
        var last: Date? { hits.compactMap(\.date).max() }
        var confidence: Double { best.prob }
    }

    var groups: [Group] {
        Dictionary(grouping: hits.filter { !excluded.contains($0.asset) }, by: \.slug)
            .map { Group(slug: $0.key, hits: $0.value.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) }
            .sorted { ($0.first ?? .distantFuture) < ($1.first ?? .distantFuture) }   // oldest find first
    }

    func exclude(_ asset: String) { excluded.insert(asset); save() }
    /// "Not this bird" for every photo of a species.
    func dismiss(_ slug: String) { for h in hits where h.slug == slug { excluded.insert(h.asset) }; confirmed.remove(slug); save() }
    /// "Yes, that's it" for a doubtful species: it no longer asks to be checked.
    func confirm(_ slug: String) { confirmed.insert(slug); save() }
    func needsCheck(_ g: Group) -> Bool { g.confidence < Self.sure && !confirmed.contains(g.slug) }

    /// Photos on this iPhone not looked at yet (what "New photos" scans).
    static func newCount() -> Int {
        let all = fetch(.all)
        var n = 0
        all.enumerateObjects { a, _, _ in if !shared.scanned.contains(a.localIdentifier) && !a.mediaSubtypes.contains(.photoScreenshot) { n += 1 } }
        return n
    }

    // MARK: access

    func checkAccess() {
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized, .limited: if state == .needsAccess || state == .denied { state = hits.isEmpty ? .idle : .done }
        case .denied, .restricted: state = .denied
        default: if hits.isEmpty { state = .idle }
        }
    }

    func stop() { stopFlag = true }

    /// Look at every photo again (finds are kept; "Not this bird" choices too).
    func rescanAll() { scanned = []; save(); start(.all) }

    /// Back to the choices (all, a date range, chosen photos); results so far are kept.
    func chooseAgain() { if state == .done { state = .idle } }

    /// Which photos to look through.
    enum Scope: Equatable {
        case all
        case range(from: Date, to: Date)
        case picked([String])          // localIdentifiers from the photo picker
    }

    /// How many photos a scope covers (for the choices on the intro screen).
    static func count(_ scope: Scope) -> Int {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized || PHPhotoLibrary.authorizationStatus(for: .readWrite) == .limited else { return 0 }
        return fetch(scope).count
    }

    private static func fetch(_ scope: Scope) -> PHFetchResult<PHAsset> {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        switch scope {
        case .picked(let ids):
            return PHAsset.fetchAssets(withLocalIdentifiers: ids, options: opts)
        case .range(let from, let to):
            let end = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: to))!
            opts.predicate = NSPredicate(format: "mediaType == %d AND creationDate >= %@ AND creationDate < %@",
                                         PHAssetMediaType.image.rawValue, Calendar.current.startOfDay(for: from) as NSDate, end as NSDate)
        case .all:
            opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        }
        return PHAsset.fetchAssets(with: opts)
    }

    /// Ask for the photo library (first time), then scan.
    func start(_ scope: Scope = .all) {
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                switch status {
                case .authorized, .limited: self.scan(scope)
                default: self.state = .denied
                }
            }
        }
    }

    // MARK: running in the background (iOS 26 continued processing: progress shows as a Live Activity)

    static let taskPrefix = "com.matthuber.birdassist.app.photoscan"
    private var bgTask: BGContinuedProcessingTask?
    private var pausedByIOS = false

    /// Continued-processing tasks are registered when the person starts one, under its own identifier (the
    /// Info.plist allows the "photoscan.*" family), then submitted. If iOS can't run it, the scan carries on in the app.
    private func requestBackgroundTime() {
        let id = "\(Self.taskPrefix).\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            PhotoScanner.shared.attach(task)
        }
        guard registered else { return }
        let req = BGContinuedProcessingTaskRequest(identifier: id, title: "Finding birds in your photos", subtitle: "Starting…")
        req.strategy = .fail     // the scan has already started in the app; this only keeps it going after you leave
        do { try BGTaskScheduler.shared.submit(req) } catch { print("continued processing not available: \(error)") }
    }

    private func attach(_ task: BGContinuedProcessingTask) {
        guard state == .scanning else { task.setTaskCompleted(success: true); return }
        bgTask = task
        task.progress.totalUnitCount = Int64(total)
        task.progress.completedUnitCount = Int64(done)
        task.expirationHandler = { [weak self] in
            // the Live Activity's Stop, or iOS ending the background time. In the app: keep going. Away: pause,
            // keep what's done, and carry on next time the app opens.
            DispatchQueue.main.async {
                guard let self else { return }
                self.log("background time ended at \(self.done) of \(self.total) (app \(UIApplication.shared.applicationState == .active ? "open" : "in background"))")
                self.bgTask = nil
                if UIApplication.shared.applicationState != .active { self.pausedByIOS = true; self.stopFlag = true }
            }
        }
        reportProgress()
    }

    private func reportProgress() {
        guard let t = bgTask else { return }
        t.progress.completedUnitCount = Int64(done)
        let n = Set(hits.map(\.slug)).count
        t.updateTitle("Finding birds in your photos", subtitle: "\(done.formatted()) of \(total.formatted()) · \(n) species found")
    }

    /// Ask (once) to send a notification when the scan is done.
    private func askToNotify() {
        UNUserNotificationCenter.current().getNotificationSettings { s in
            if s.authorizationStatus == .notDetermined { UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in } }
        }
    }

    // MARK: the scan

    private func scan(_ scope: Scope) {
        guard state != .scanning else { return }
        let result = Self.fetch(scope)
        var todo: [PHAsset] = []
        result.enumerateObjects { a, _, _ in
            if !self.scanned.contains(a.localIdentifier) && !a.mediaSubtypes.contains(.photoScreenshot) { todo.append(a) }
        }
        total = todo.count; done = 0; stopFlag = false; pausedByIOS = false; foundBefore = Set(hits.map(\.slug))
        switch scope {
        case .all: pending = Pending(kind: "all")
        case .range(let f, let t): pending = Pending(kind: "range", from: f, to: t)
        case .picked(let ids): pending = Pending(kind: "picked", ids: ids)
        }
        state = .scanning
        log("scan started: \(todo.count) photos to look at")
        guard !todo.isEmpty else { finish(notify: false); return }
        askToNotify()
        requestBackgroundTime()

        Task.detached(priority: .userInitiated) { [self] in
            let manager = PHImageManager.default()
            let req = PHImageRequestOptions()
            req.isSynchronous = true
            req.deliveryMode = .highQualityFormat
            req.resizeMode = .fast
            req.isNetworkAccessAllowed = false      // iCloud-only photos are skipped, nothing is downloaded
            var newHits: [Hit] = [], newScanned: [String] = []
            for (i, asset) in todo.enumerated() {
                if self.stopFlag { break }
                autoreleasepool {
                    var image: UIImage?
                    manager.requestImage(for: asset, targetSize: CGSize(width: 1024, height: 1024), contentMode: .aspectFit, options: req) { img, _ in image = img }
                    var looked = true
                    if let cg = image?.cgImage {
                        switch BirdModels.shared.find(cg) {
                        case .failed: looked = false            // try this photo again next time
                        case .none: break
                        case .bird(let bird):
                            if bird.score >= Self.minBird, let sq = BirdModels.square(around: bird, in: cg) {
                                if let probs = BirdModels.shared.classify(sq) {
                                    // the photo's own month and place sharpen the answer, as for a single scan
                                    let month = asset.creationDate.map { Calendar.current.component(.month, from: $0) } ?? 0
                                    let loc = asset.location?.coordinate
                                    let tuned = RangeFilter.shared.apply(probs, month: month, lat: loc?.latitude, lon: loc?.longitude).probs
                                    if let best = tuned.indices.max(by: { tuned[$0] < tuned[$1] }), tuned[best] >= Self.minSure {
                                        let hit = Hit(asset: asset.localIdentifier, slug: Catalog.shared.species[best].slug, prob: tuned[best], date: asset.creationDate)
                                        let small = UIImage(cgImage: BirdModels.resized(sq, to: 360))
                                        try? small.jpegData(compressionQuality: 0.8)?.write(to: self.cropURL(asset.localIdentifier))
                                        newHits.append(hit)
                                    }
                                } else { looked = false }
                            }
                        }
                    }
                    if looked { newScanned.append(asset.localIdentifier) }
                }
                if i % 8 == 0 || i == todo.count - 1 {
                    let batchHits = newHits, batchScanned = newScanned, count = i + 1
                    newHits = []; newScanned = []
                    await MainActor.run {
                        let newSpecies = Set(batchHits.map(\.slug)).subtracting(self.hits.map(\.slug))
                        let again = Set(batchHits.map(\.asset))       // a rescan replaces a photo's old answer
                        self.hits.removeAll { again.contains($0.asset) }
                        self.hits += batchHits
                        self.scanned.formUnion(batchScanned)
                        self.done = count
                        if !newSpecies.isEmpty && UIApplication.shared.applicationState == .active { Haptics.select() }
                        self.reportProgress()
                        if count % 24 == 0 { self.save() }   // a stop at any point loses very little
                    }
                }
            }
            let rest = newScanned, restHits = newHits, stopped = self.stopFlag
            await MainActor.run {
                let again = Set(restHits.map(\.asset)); self.hits.removeAll { again.contains($0.asset) }
                self.hits += restHits; self.scanned.formUnion(rest)
                if stopped && self.pausedByIOS { self.pause() } else { self.finish(notify: !stopped) }
            }
        }
    }

    private var foundBefore: Set<String> = []

    /// iOS ended the background time: keep the scan pending and say how to finish it.
    private func pause() {
        state = .done
        save()
        log("paused at \(done) of \(total)")
        let c = UNMutableNotificationContent()
        c.title = "Photo scan paused"
        c.body = "Looked at \(done.formatted()) of \(total.formatted()) photos. Open Bird Assist to finish."
        c.userInfo = ["open": "photoscan"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "photoscan-paused", content: c, trigger: nil))
    }

    private func finish(notify: Bool) {
        lastScan = .now
        pending = nil                                     // finished, or stopped on purpose: nothing to resume
        log(stopFlag ? "stopped at \(done) of \(total)" : "finished \(total) photos")
        state = .done
        save()
        bgTask?.setTaskCompleted(success: true)
        bgTask = nil
        guard notify else { return }
        // the review is one tap away: the notification opens it
        let species = Set(groups.map(\.slug)), new = species.subtracting(foundBefore).count
        let c = UNMutableNotificationContent()
        c.title = species.isEmpty ? "Photo scan finished" : "\(species.count) species found in your photos"
        c.body = species.isEmpty ? "No birds found this time. Photos only in iCloud are skipped."
            : new > 0 ? "\(new) new this scan. Tap to check them and add them to your life list." : "Tap to see them."
        c.sound = .default
        c.userInfo = ["open": "photoscan"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "photoscan-done", content: c, trigger: nil))
    }

    /// Start over: forget what was scanned and found (the life list is untouched).
    func reset() {
        hits = []; excluded = []; scanned = []; lastScan = nil; state = .idle
        try? FileManager.default.removeItem(at: folder)
        save()
    }
}
