import BackgroundTasks
import Photos
import UIKit
import UserNotifications

/// Photo Library Scan: looks through the photos on this iPhone, finds the ones with a bird in them, identifies each
/// bird (with the photo's own place and month for the location filter) and groups them by species, so a life list can
/// be built from photos the person already took. Everything runs on the phone. Photos kept only in iCloud are
/// downloaded at a small size to be looked at; if that can't happen (offline, slow), they're tried again next scan.
/// What has been scanned, and what was found, is kept so the next scan only looks at new photos.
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
    private(set) var access: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    private(set) var total = 0
    private(set) var done = 0
    private(set) var hits: [Hit] = []
    private(set) var excluded: Set<String> = []      // photos the person said aren't that bird
    private(set) var lastScan: Date?
    private(set) var confirmed: Set<String> = []     // doubtful species the person said are right
    /// iCloud photos that couldn't be downloaded in the last scan (they're tried again next time).
    private(set) var cloudSkipped = 0
    /// Why the last scan stopped early, in words for the person; nil when it ran fine.
    private(set) var problem: String?
    private var stopFlag = false
    private var scanned: Set<String> = []
    private var pending: Pending?                     // a scan that hasn't finished: resumed when the app opens

    /// The scope of an unfinished scan, saved so it can carry on after iOS stops the app.
    struct Pending: Codable {
        var kind: String; var from: Date?; var to: Date?; var ids: [String]?
        var total: Int?; var done: Int?               // progress so far, so a resumed scan carries on counting
        var foundBefore: [String]?                    // species already found when the scan began (for "N new" at the end)
    }
    var hasPending: Bool { pending != nil }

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
        var confirmed: [String]?; var pending: Pending?; var cloudSkipped: Int?
    }

    private init() {
        if let d = try? Data(contentsOf: folder.appending(path: "state.json")), let s = try? JSONDecoder().decode(Saved.self, from: d) {
            scanned = Set(s.scanned); hits = s.hits; excluded = Set(s.excluded); lastScan = s.lastScan
            confirmed = Set(s.confirmed ?? []); pending = s.pending; cloudSkipped = s.cloudSkipped ?? 0
            if !hits.isEmpty || lastScan != nil || pending != nil { state = .done }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            self?.log("memory warning at \(self?.done ?? 0)")
            Catalog.shared.dropCache()
        }
        // leaving the app: write progress down now, in case iOS suspends or ends the app before the next save
        NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self, self.state == .scanning else { return }
            self.save()
            self.log("app went to the background at \(self.done) of \(self.total) (background time \(self.bgTask == nil ? "not granted" : "running"))")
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
        checkAccess()
        guard state != .scanning, let p = pending else { return }
        guard access == .authorized || access == .limited else { return }
        log("resuming unfinished scan (\(p.kind)) at \(p.done ?? 0) of \(p.total ?? 0)")
        switch p.kind {
        case "range": if let f = p.from, let t = p.to { scan(.range(from: f, to: t), resuming: p) }
        case "picked": scan(.picked(p.ids ?? []), resuming: p)
        default: scan(.all, resuming: p)
        }
    }

    private func save() {
        if state == .scanning { pending?.total = total; pending?.done = done }
        let s = Saved(scanned: Array(scanned), hits: hits, excluded: Array(excluded), lastScan: lastScan, confirmed: Array(confirmed),
                      pending: pending, cloudSkipped: cloudSkipped)
        do { try JSONEncoder().encode(s).write(to: folder.appending(path: "state.json"), options: .atomic) }
        catch { log("couldn't save: \(error.localizedDescription)") }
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

    /// Photos on this iPhone not looked at yet (what "New photos" scans). Safe to call off the main thread.
    static func newCount() -> Int {
        let seen = Thread.isMainThread ? shared.scanned : DispatchQueue.main.sync { shared.scanned }
        let all = fetch(.all)
        var n = 0
        all.enumerateObjects { a, _, _ in if !seen.contains(a.localIdentifier) && !a.mediaSubtypes.contains(.photoScreenshot) { n += 1 } }
        return n
    }

    // MARK: access

    /// Reads the current photo permission (call when the screen shows and whenever the app comes back from Settings).
    func checkAccess() {
        access = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        switch access {
        case .authorized, .limited: if state == .needsAccess || state == .denied { state = hits.isEmpty && pending == nil ? .idle : .done }
        case .denied, .restricted: if state != .scanning { state = .denied }
        default: if hits.isEmpty && state != .scanning { state = .idle }
        }
    }

    /// With "Limited Access", let the person add more photos to what Bird Assist can see, without leaving the app.
    func pickMorePhotos(then: @escaping () -> Void = {}) {
        guard access == .limited, let root = Self.topViewController() else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: root) { ids in
            DispatchQueue.main.async { self.log("limited library: \(ids.count) photos added"); then() }
        }
    }

    static func openSettings() {
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
    }

    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive } ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var vc = scene?.keyWindow?.rootViewController
        while let next = vc?.presentedViewController { vc = next }
        return vc
    }

    func stop() {
        stopFlag = true
        cancelImageRequest()
    }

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
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard status == .authorized || status == .limited else { return 0 }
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
                self.access = status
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
    private var bgTaskID: String?
    private var pausedByIOS = false
    /// A few seconds from UIKit to save and tidy up after the continued-processing time ends.
    private var wrapUp: UIBackgroundTaskIdentifier = .invalid

    /// Continued-processing tasks are registered when the person starts one, under its own identifier (the
    /// Info.plist allows the "photoscan.*" family), then submitted. If iOS can't run it, the scan carries on in the app
    /// while it's open, and picks up where it left off the next time it's opened.
    private func requestBackgroundTime() {
        guard bgTask == nil else { return }
        let id = "\(Self.taskPrefix).\(UUID().uuidString)"
        let registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: .main) { task in
            guard let task = task as? BGContinuedProcessingTask else { task.setTaskCompleted(success: false); return }
            PhotoScanner.shared.attach(task)
        }
        guard registered else { log("background time: couldn't register \(id)"); return }
        bgTaskID = id
        let req = BGContinuedProcessingTaskRequest(identifier: id, title: "Finding birds in your photos", subtitle: "Starting…")
        req.strategy = .fail     // the scan has already started in the app; this only keeps it going after you leave
        do { try BGTaskScheduler.shared.submit(req) }
        catch { log("background time not available: \(error.localizedDescription)"); bgTaskID = nil }
    }

    private func attach(_ task: BGContinuedProcessingTask) {
        guard state == .scanning else { task.setTaskCompleted(success: true); return }
        bgTask = task
        task.progress.totalUnitCount = Int64(max(total, 1))
        task.progress.completedUnitCount = Int64(done)
        task.expirationHandler = { [weak self] in
            // the Live Activity's Stop, or iOS ending the background time. iOS needs setTaskCompleted straight away,
            // or it ends the whole app (losing the scan). In the app: keep going. Away: save, pause, carry on next open.
            DispatchQueue.main.async { self?.backgroundTimeEnded(task) }
        }
        log("background time granted")
        reportProgress()
    }

    private func backgroundTimeEnded(_ task: BGContinuedProcessingTask) {
        let inApp = UIApplication.shared.applicationState == .active
        log("background time ended at \(done) of \(total) (app \(inApp ? "open" : "in background"))")
        if !inApp && state == .scanning {
            // a short grace period to finish the photo being looked at and write everything down
            wrapUp = UIApplication.shared.beginBackgroundTask(withName: "photoscan-pause") { [weak self] in self?.endWrapUp() }
            pausedByIOS = true
            stopFlag = true
            cancelImageRequest()
            save()
        }
        if bgTask === task { bgTask = nil; bgTaskID = nil }
        task.setTaskCompleted(success: false)
    }

    private func endWrapUp() {
        guard wrapUp != .invalid else { return }
        UIApplication.shared.endBackgroundTask(wrapUp)
        wrapUp = .invalid
    }

    private func reportProgress() {
        guard let t = bgTask else { return }
        t.progress.totalUnitCount = Int64(max(total, 1))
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

    // MARK: loading a photo (from iCloud if need be)

    private enum Loaded { case image(CGImage), notDownloaded, unreadable }
    private let requestLock = NSLock()
    private var currentRequest: PHImageRequestID = PHInvalidImageRequestID

    private func cancelImageRequest() {
        requestLock.lock(); let id = currentRequest; currentRequest = PHInvalidImageRequestID; requestLock.unlock()
        if id != PHInvalidImageRequestID { PHImageManager.default().cancelImageRequest(id) }
    }

    /// The photo at up to 1024 px. Photos kept only in iCloud are downloaded (at that size) when `network` is on;
    /// a download that takes longer than `timeout` is given up on, and the photo is tried again next scan.
    private func loadImage(_ asset: PHAsset, network: Bool, timeout: TimeInterval = 40) async -> Loaded {
        let opts = PHImageRequestOptions()
        opts.isSynchronous = false
        opts.deliveryMode = .highQualityFormat     // one answer, not a blurry one first
        opts.resizeMode = .fast
        opts.isNetworkAccessAllowed = network
        let manager = PHImageManager.default()
        return await withCheckedContinuation { (cont: CheckedContinuation<Loaded, Never>) in
            let once = ResumeOnce(cont)
            let id = manager.requestImage(for: asset, targetSize: CGSize(width: 1024, height: 1024), contentMode: .aspectFit, options: opts) { img, info in
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                if let cg = img?.cgImage { once.resume(.image(cg)); return }
                let inCloud = (info?[PHImageResultIsInCloudKey] as? Bool) == true
                let cancelled = (info?[PHImageCancelledKey] as? Bool) == true
                if let e = info?[PHImageErrorKey] as? Error { self.log("photo \(asset.localIdentifier.prefix(8)): \(e.localizedDescription)") }
                // an iCloud photo that didn't come down (offline, cancelled, slow) is tried again; anything else is unreadable
                once.resume(inCloud || cancelled || network ? .notDownloaded : .unreadable)
            }
            requestLock.lock(); currentRequest = id; requestLock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if once.resume(.notDownloaded) { manager.cancelImageRequest(id); self.log("photo \(asset.localIdentifier.prefix(8)): download timed out") }
            }
        }
    }

    // MARK: the scan

    private func scan(_ scope: Scope, resuming: Pending? = nil) {
        guard state != .scanning else { return }
        let result = Self.fetch(scope)
        var todo: [PHAsset] = []
        result.enumerateObjects { a, _, _ in
            if !self.scanned.contains(a.localIdentifier) && !a.mediaSubtypes.contains(.photoScreenshot) { todo.append(a) }
        }
        // a resumed scan keeps counting from where it stopped
        // (iCloud photos that didn't download are in the list again, so they come off the count already done)
        let base = max(0, (resuming?.done ?? 0) - (resuming == nil ? 0 : cloudSkipped))
        total = base + todo.count; done = base; stopFlag = false; pausedByIOS = false; problem = nil
        foundBefore = resuming?.foundBefore.map(Set.init) ?? (resuming == nil ? Set(hits.map(\.slug)) : foundBefore)
        let skippedBefore = 0          // tried again in this run, so counted afresh
        cloudSkipped = 0
        switch scope {
        case .all: pending = Pending(kind: "all")
        case .range(let f, let t): pending = Pending(kind: "range", from: f, to: t)
        case .picked(let ids): pending = Pending(kind: "picked", ids: ids)
        }
        pending?.foundBefore = Array(foundBefore)
        state = .scanning
        save()
        log("scan \(resuming == nil ? "started" : "resumed"): \(todo.count) photos to look at (access: \(access == .limited ? "limited" : "full"))")
        guard !todo.isEmpty else { finish(notify: false); return }
        askToNotify()
        requestBackgroundTime()

        Task.detached(priority: .userInitiated) { [self] in
            var newHits: [Hit] = [], newScanned: [String] = [], cloud = 0
            var network = true            // turned off after several iCloud downloads in a row fail (offline)
            var cloudFailsInARow = 0, modelFailsInARow = 0
            var stoppedFor: String?
            for (i, asset) in todo.enumerated() {
                if self.stopFlag { break }
                let loaded = await self.loadImage(asset, network: network)
                if self.stopFlag { break }
                var looked = true
                switch loaded {
                case .notDownloaded:
                    looked = false; cloud += 1; cloudFailsInARow += 1
                    if network && cloudFailsInARow >= 6 { network = false; self.log("iCloud downloads keep failing: skipping iCloud photos for the rest of this scan") }
                case .unreadable:
                    break                    // a broken photo: don't keep trying it
                case .image(let cg):
                    cloudFailsInARow = 0
                    autoreleasepool {
                        switch BirdModels.shared.find(cg) {
                        case .failed: looked = false; modelFailsInARow += 1    // try this photo again next time
                        case .none: modelFailsInARow = 0
                        case .bird(let bird):
                            modelFailsInARow = 0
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
                                } else { looked = false; modelFailsInARow += 1 }
                            }
                        }
                    }
                }
                if looked { newScanned.append(asset.localIdentifier) }
                if modelFailsInARow >= 12 {
                    stoppedFor = "Bird Assist couldn’t run its bird finder just now. Your progress is saved; tap Carry on to try again."
                    self.log("bird finder failed \(modelFailsInARow) times in a row: stopping")
                    break
                }
                if i % 8 == 0 || i == todo.count - 1 {
                    let batchHits = newHits, batchScanned = newScanned, count = base + i + 1, skipped = cloud
                    newHits = []; newScanned = []
                    await MainActor.run {
                        let newSpecies = Set(batchHits.map(\.slug)).subtracting(self.hits.map(\.slug))
                        let again = Set(batchHits.map(\.asset))       // a rescan replaces a photo's old answer
                        self.hits.removeAll { again.contains($0.asset) }
                        self.hits += batchHits
                        self.scanned.formUnion(batchScanned)
                        self.done = count
                        self.cloudSkipped = skippedBefore + skipped
                        if !newSpecies.isEmpty && UIApplication.shared.applicationState == .active { Haptics.select() }
                        self.reportProgress()
                        if count % 24 == 0 { self.save() }   // a stop at any point loses very little
                    }
                }
            }
            let rest = newScanned, restHits = newHits, stopped = self.stopFlag, why = stoppedFor
            await MainActor.run {
                let again = Set(restHits.map(\.asset)); self.hits.removeAll { again.contains($0.asset) }
                self.hits += restHits; self.scanned.formUnion(rest)
                if let why { self.problem = why; self.pause(notify: false) }
                else if stopped && self.pausedByIOS { self.pause(notify: true) }
                else { self.finish(notify: !stopped) }
            }
        }
    }

    private var foundBefore: Set<String> = []

    /// Stop for now but keep the scan pending (iOS ended the background time, or something went wrong): it carries
    /// on from here next time the app opens, or straight away if the app is open.
    private func pause(notify: Bool) {
        pending?.total = total; pending?.done = done     // so carrying on keeps counting from here
        state = .done
        save()
        log("paused at \(done) of \(total)\(problem.map { ": \($0)" } ?? "")")
        if bgTask != nil { bgTask?.setTaskCompleted(success: false); bgTask = nil; bgTaskID = nil }
        if notify {
            let c = UNMutableNotificationContent()
            c.title = "Photo scan paused"
            c.body = "Looked at \(done.formatted()) of \(total.formatted()) photos. Open Bird Assist to finish."
            c.userInfo = ["open": "photoscan"]
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "photoscan-paused", content: c, trigger: nil))
        }
        endWrapUp()
        // the app was opened again while the scan was winding down: carry straight on
        if problem == nil && UIApplication.shared.applicationState == .active { resumeIfNeeded() }
    }

    /// Carry on a paused scan (the "Carry on" button).
    func carryOn() { problem = nil; resumeIfNeeded() }

    /// Forget a paused scan without finishing it.
    func dropPending() { pending = nil; problem = nil; save() }

    private func finish(notify: Bool) {
        lastScan = .now
        pending = nil                                     // finished, or stopped on purpose: nothing to resume
        log(stopFlag ? "stopped at \(done) of \(total)" : "finished \(total) photos (\(cloudSkipped) iCloud photos not downloaded)")
        state = .done
        save()
        bgTask?.setTaskCompleted(success: true)
        bgTask = nil; bgTaskID = nil
        endWrapUp()
        guard notify else { return }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: ["photoscan-paused"])
        // the review is one tap away: the notification opens it
        let species = Set(groups.map(\.slug)), new = species.subtracting(foundBefore).count
        let c = UNMutableNotificationContent()
        c.title = species.isEmpty ? "Photo scan finished" : "\(species.count) species found in your photos"
        c.body = species.isEmpty ? "No birds found this time."
            : new > 0 ? "\(new) new this scan. Tap to check them and add them to your life list." : "Tap to see them."
        c.sound = .default
        c.userInfo = ["open": "photoscan"]
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "photoscan-done", content: c, trigger: nil))
    }

    /// Start over: forget what was scanned and found (the life list is untouched).
    func reset() {
        hits = []; excluded = []; scanned = []; lastScan = nil; pending = nil; problem = nil; cloudSkipped = 0; state = .idle
        try? FileManager.default.removeItem(at: folder)
        save()
    }
}

/// Resumes a continuation exactly once (a photo request can answer, time out, or be cancelled).
private final class ResumeOnce<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var cont: CheckedContinuation<T, Never>?
    init(_ c: CheckedContinuation<T, Never>) { cont = c }
    /// True if this call was the one that resumed it.
    @discardableResult func resume(_ value: T) -> Bool {
        lock.lock(); let c = cont; cont = nil; lock.unlock()
        c?.resume(returning: value)
        return c != nil
    }
}
