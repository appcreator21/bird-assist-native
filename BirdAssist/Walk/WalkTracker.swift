import ActivityKit
import CoreLocation
import SwiftData
import SwiftUI
import UserNotifications

/// The walk in progress: started from the walk screen, fed by every "That's my bird" until it ends. Records the route
/// while the phone is in a pocket (a background location session, the blue pill in the status bar), keeps a Live
/// Activity on the Lock Screen and Dynamic Island up to date, and reminds the person if they forget to end it.
@MainActor @Observable final class WalkTracker {
    static let shared = WalkTracker()

    private(set) var walk: Walk?
    private(set) var meters: Double = 0
    private(set) var last: CLLocation?
    private(set) var route: [RoutePoint] = []
    private(set) var justAdded: UUID?          // the newest sighting, for its arrival animation on the walk screen

    var active: Bool { walk != nil }
    @ObservationIgnored private var ctx: ModelContext { BirdAssistApp.container.mainContext }
    @ObservationIgnored private var updates: Task<Void, Never>?
    @ObservationIgnored private var background: CLBackgroundActivitySession?
    @ObservationIgnored private var activity: Activity<WalkAttributes>?
    @ObservationIgnored private var unsaved = 0
    @ObservationIgnored private var sentMeters: Double = 0

    static let staleAfter: TimeInterval = 8 * 3600     // a walk left running overnight is ended where it went quiet

    private init() {}

    // MARK: start, add, end

    func start() {
        guard walk == nil else { return }
        let w = Walk(place: Location.shared.placeName?.replacingOccurrences(of: "near ", with: ""))
        ctx.insert(w); try? ctx.save()
        walk = w; meters = 0; route = []; last = nil; sentMeters = 0
        Pro.shared.countWalk()
        UserDefaults.standard.set(w.id.uuidString, forKey: Self.activeKey)
        track()
        startActivity()
        WalkReminders.askThenArm(w)
        WalkWidgetData.publish()
    }

    /// A bird confirmed on the result screen while a walk is on. Returns how many species the walk has now.
    @discardableResult
    func add(slug: String, kind: String, prob: Double, lifer: Bool, photo: Data?) -> Int? {
        guard let walk else { return nil }
        let s = WalkSighting(slug: slug, kind: kind, prob: prob, lifer: lifer, photo: photo, at: last?.coordinate)
        ctx.insert(s)
        s.walk = walk
        try? ctx.save()
        justAdded = s.id
        WalkReminders.arm(walk)            // the "still walking?" reminder counts from the last bird
        updateActivity()
        WalkWidgetData.publish()
        return walk.species.count
    }

    /// The walk screen plays the newest bird's arrival once.
    func takeJustAdded() -> UUID? { defer { justAdded = nil }; return justAdded }

    /// End and keep it (returns the walk for its trip card), or throw it away.
    @discardableResult
    func end(discard: Bool = false, at: Date = .now) -> Walk? {
        guard let w = walk else { return nil }
        updates?.cancel(); updates = nil
        background?.invalidate(); background = nil
        WalkReminders.disarm()
        UserDefaults.standard.removeObject(forKey: Self.activeKey)
        walk = nil; justAdded = nil
        let final = WalkAttributes.ContentState(species: w.species.count, lifers: w.lifers, meters: meters, lastBird: w.ordered.first.flatMap { Catalog.shared[$0.slug]?.common },
                                               lastSlug: w.ordered.first?.slug, ended: true, endedAt: at)
        let act = activity; activity = nil
        Task { await act?.end(.init(state: final, staleDate: nil), dismissalPolicy: discard ? .immediate : .after(.now + 20 * 60)) }
        if discard { ctx.delete(w); try? ctx.save(); Pro.shared.countWalk(-1); WalkWidgetData.publish(); return nil }
        w.end = at; w.route = route; w.meters = meters
        try? ctx.save()
        WalkWidgetData.publish()
        WalkReminders.scheduleWeekend(ctx)
        return w
    }

    /// At launch: carry on with a walk that was running, or end one that was forgotten.
    func restore() {
        guard walk == nil, let id = UserDefaults.standard.string(forKey: Self.activeKey).flatMap(UUID.init) else {
            WalkReminders.scheduleWeekend(ctx); WalkWidgetData.publish(); return
        }
        guard let w = try? ctx.fetch(FetchDescriptor<Walk>(predicate: #Predicate { $0.id == id })).first, w.end == nil else {
            UserDefaults.standard.removeObject(forKey: Self.activeKey); return
        }
        walk = w; route = w.route; meters = w.meters; sentMeters = meters
        last = route.last.map { CLLocation(latitude: $0.lat, longitude: $0.lon) }
        let lastSign = max(w.start, w.sightings.map(\.time).max() ?? w.start, route.last.map { Date(timeIntervalSince1970: $0.t) } ?? w.start)
        activity = Activity<WalkAttributes>.activities.first
        if Date.now.timeIntervalSince(lastSign) > Self.staleAfter { end(at: max(lastSign, w.start + 60)); return }
        track()
        if activity == nil { startActivity() }
        WalkWidgetData.publish()
    }

    private static let activeKey = "activeWalk"

    #if DEBUG
    /// Simulator screenshots: a walk already under way.
    func debugSet(route r: [RoutePoint], meters m: Double, startedAgo: TimeInterval) {
        route = r; meters = m; sentMeters = m
        last = r.last.map { CLLocation(latitude: $0.lat, longitude: $0.lon) }
        walk?.start = .now - startedAgo; walk?.route = r; walk?.meters = m
        try? ctx.save(); updateActivity()
    }
    #endif

    // MARK: the route

    private func track() {
        guard Location.shared.setting != .off, !Location.shared.denied else { return }   // no location: a walk without a route
        if Location.shared.setting == nil { Location.shared.turnOn() }                    // first time: the usual permission prompt
        background = CLBackgroundActivitySession()
        updates = Task { [weak self] in
            do {
                for try await u in CLLocationUpdate.liveUpdates(.fitness) {
                    guard !Task.isCancelled else { break }
                    if let loc = u.location { self?.fix(loc) }
                }
            } catch {}
        }
    }

    private func fix(_ loc: CLLocation) {
        guard walk != nil, loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 50 else { return }
        if let prev = last {
            let d = loc.distance(from: prev), dt = loc.timestamp.timeIntervalSince(prev.timestamp)
            guard d >= 8 else { return }                       // standing still: GPS wander is not walking
            if dt > 0 && d / dt < 15 { meters += d }           // a jump faster than 15 m/s (a car, a bad fix) isn't counted
        }
        last = loc
        route.append(RoutePoint(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, t: loc.timestamp.timeIntervalSince1970))
        unsaved += 1
        if unsaved >= 12, let walk { walk.route = route; walk.meters = meters; try? ctx.save(); unsaved = 0 }
        if meters - sentMeters > 80 { sentMeters = meters; updateActivity(); WalkWidgetData.publish() }
    }

    // MARK: the Live Activity

    private var state: WalkAttributes.ContentState {
        let w = walk
        return .init(species: w?.species.count ?? 0, lifers: w?.lifers ?? 0, meters: meters,
                     lastBird: w?.ordered.first.flatMap { Catalog.shared[$0.slug]?.common }, lastSlug: w?.ordered.first?.slug, ended: false, endedAt: nil)
    }

    private func startActivity() {
        guard let walk, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: WalkAttributes(start: walk.start, title: walk.title, place: walk.place),
                                         content: .init(state: state, staleDate: nil))
    }

    private func updateActivity() {
        guard let activity else { return }
        let s = state
        Task { await activity.update(.init(state: s, staleDate: nil)) }
    }
}

/// The walk's notifications, all local (scheduled on this iPhone, nothing is sent from a server):
///  - 90 minutes after the last bird: "Still on your walk?", with an End walk button
///  - Saturday at 8 am, once someone has been on a walk: the birds being seen nearby this month, still to find
enum WalkReminders {
    static let idleID = "walk.idle", weekendID = "walk.weekend", category = "WALK", endAction = "END_WALK"
    static let idleAfter: TimeInterval = 90 * 60

    static func registerCategory() {
        let end = UNNotificationAction(identifier: endAction, title: "End walk", options: [.foreground])
        let open = UNNotificationAction(identifier: "OPEN_WALK", title: "Keep walking", options: [])
        UNUserNotificationCenter.current().setNotificationCategories([
            UNNotificationCategory(identifier: category, actions: [end, open], intentIdentifiers: [])
        ])
    }

    /// The walk is the moment the reminder makes sense: ask for permission then.
    @MainActor static func askThenArm(_ w: Walk) {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings { s in
            if s.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound]) { ok, _ in if ok { Task { @MainActor in arm(w) } } }
            } else { Task { @MainActor in arm(w) } }
        }
    }

    @MainActor static func arm(_ w: Walk) {
        let n = w.species.count
        let c = UNMutableNotificationContent()
        c.title = "Still on your walk?"
        c.body = n == 0 ? "Your \(w.title.lowercased()) is still running. End it if you’re done birding."
            : "\(n) \(n == 1 ? "species" : "species") so far. End the walk to save your trip card."
        c.sound = .default
        c.categoryIdentifier = category
        c.userInfo = ["open": "walk"]
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [idleID])
        center.add(UNNotificationRequest(identifier: idleID, content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: idleAfter, repeats: false)))
    }

    static func disarm() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [idleID])
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [idleID])
    }

    /// Next Saturday 8 am: what's around this month that isn't on the list yet. Rewritten each launch so the numbers
    /// stay current; only for people who have been on a walk and haven't turned walk reminders off.
    @MainActor static func scheduleWeekend(_ ctx: ModelContext) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [weekendID])
        guard !UserDefaults.standard.bool(forKey: Prefs.walkRemindersOff),
              ((try? ctx.fetchCount(FetchDescriptor<Walk>(predicate: #Predicate { $0.end != nil }))) ?? 0) > 0 else { return }
        let cal = Calendar.current
        guard let at = cal.nextDate(after: .now, matching: DateComponents(hour: 8, minute: 0, weekday: 7), matchingPolicy: .nextTime) else { return }
        let month = cal.component(.month, from: at)
        let c = UNMutableNotificationContent()
        c.title = "Bird walk this morning?"
        if let h = Location.shared.here, let idx = RangeFilter.shared.common(lat: h.lat, lon: h.lon, month: month, n: 30) {
            let seen = Set(((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? []).map(\.slug))
            let missing = idx.map { Catalog.shared.species[$0] }.filter { !seen.contains($0.slug) }
            let place = Location.shared.placeName?.replacingOccurrences(of: "near ", with: "").components(separatedBy: ",").first ?? "you"
            c.body = missing.isEmpty ? "You’ve found all 30 of the most-seen birds near \(place) this month."
                : "\(missing.count) of the 30 most-seen birds near \(place) aren’t on your list yet, like the \(missing[0].common)."
        } else {
            c.body = "Start a walk and every bird you identify is saved together, with your route."
        }
        c.sound = .default
        c.userInfo = ["open": "walkstart"]
        center.add(UNNotificationRequest(identifier: weekendID, content: c,
                                         trigger: UNCalendarNotificationTrigger(dateMatching: cal.dateComponents([.year, .month, .day, .hour, .minute], from: at), repeats: false)))
    }
}
