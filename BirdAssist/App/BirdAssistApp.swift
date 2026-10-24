import SwiftUI
import SwiftData
import UserNotifications

@main
struct BirdAssistApp: App {
    @State private var app = AppModel()
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    /// One store for the whole app, so the walk tracker can save while its screen is closed.
    static let container = try! ModelContainer(for: LifeEntry.self, SightingDay.self, ScanRecord.self, Walk.self, WalkSighting.self, MapSighting.self)

    var body: some Scene {
        WindowGroup {
            RootView()
                #if DEBUG
                .modifier(DebugFrame())
                #endif
                .environment(app)
                .preferredColorScheme(.dark)
                .tint(.gold)
                .task { Store.shared.start(); BirdModels.shared.warmUp(); if Pro.shared.isPro { SoundID.shared.warmUp() }; WalkTracker.shared.restore()
                       Catalog.shared.warmThumbnails(); PhotoPack.shared.resumeIfWanted() }
        }
        .modelContainer(Self.container)
        .commands { BirdCommands(app: app) }
    }
}

/// The menu bar on a Mac and on iPad (hold ⌘ to see the shortcuts): identify a photo, move between tabs, start a walk.
struct BirdCommands: Commands {
    let app: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Identify a Photo…") { app.fromMenu { app.showLibrary = true } }
                .keyboardShortcut("o")
            Button("Identify Copied Photo") {
                app.fromMenu { if let img = UIPasteboard.general.image { app.open(img, data: nil) } }
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])
        }
        CommandMenu("Birds") {
            Button("Home") { app.fromMenu { app.tab = .home } }.keyboardShortcut("1")
            Button("Sound ID") { app.fromMenu { app.tab = .sound } }.keyboardShortcut("2")
            Button("Bird Map") { app.fromMenu { app.tab = .map } }.keyboardShortcut("3")
            Button("Life List") { app.fromMenu { app.tab = .list } }.keyboardShortcut("4")
            Divider()
            Button(WalkTracker.shared.active ? "Open Bird Walk" : "Start a Bird Walk") { app.fromMenu { app.showWalk = true } }
                .keyboardShortcut("w", modifiers: [.command, .shift])
            Button("Your Walks") { app.fromMenu { app.showWalks = true } }
            Button("Find Birds in Your Photos") { app.fromMenu { app.showPhotoScan = true } }
        }
    }
}

/// Launch-time setup the system needs before the app finishes launching, and taps on notifications.
final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    static let openPhotoScan = Notification.Name("openPhotoScan")
    static let openWalk = Notification.Name("openWalk")
    static let endWalk = Notification.Name("endWalk")

    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        WalkReminders.registerCategory()
        return true
    }

    /// The scan-finished notification opens the review screen; the walk's open the walk, or end it from its button.
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let open = response.notification.request.content.userInfo["open"] as? String
        await MainActor.run {
            switch open {
            case "photoscan": NotificationCenter.default.post(name: Self.openPhotoScan, object: nil)
            case "walk", "walkstart":
                let name = response.actionIdentifier == WalkReminders.endAction ? Self.endWalk : Self.openWalk
                NotificationCenter.default.post(name: name, object: nil)
            default: break
            }
        }
    }

    /// In the app: still show it as a banner.
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]   // and keep it in Notification Center
    }
}

enum AppTab: Hashable { case home, photo, sound, map, list }

/// What the whole app shares: the selected tab, and the photo being identified.
@Observable final class AppModel {
    var tab: AppTab = .home
    var tabBeforePhoto: AppTab = .home  // where the tab bar goes back to when the photo options close
    var showPhotoOptions = false      // the "Add a photo" sheet: Take Photo / Choose Photo
    var photoChoice: PhotoChoice?     // tapped in the choices sheet, opened once that sheet has gone
    enum PhotoChoice { case lens, camera, library }
    var showLibrary = false
    var showCamera = false            // the system camera
    var showLens = false              // Live Lens
    var scan: ScanSession?            // a photo on its way through crop -> scan -> result
    var openRecord: ScanRecord?       // a past scan reopened from Recent scans
    var species: Species?             // the bird sheet
    var showPhotoScan = false         // "Find the birds in your photos" (also opened from its notification)
    var showWalk = false              // the walk sheet: start, live walk, trip card
    var showWalks = false             // the folder of past walks
    var walkSummary: Walk?            // a trip card opened on its own (a walk ended from its notification)
    var mapImport: URL?               // a .birdmap opened from Files, AirDrop or Messages: the Map tab shows what's in it
    var returnToWalk = false          // a scan started from the walk: back to the walk when it's done
    var showPaywall = false           // debug-only: the paywall at launch (BA_PAYWALL=1)
    var showDesign = false            // debug-only design board (BA_DESIGN=1)
    var showHeroReview = false        // debug-only hero photo review (BA_HEROREVIEW=1)
    #if DEBUG
    var debugContext: ModelContext?
    #endif
    var sliderReset = 0               // bumped when the photo options close, so the home slider springs back

    /// A menu command or keyboard shortcut: close whatever is on top first (a sheet can't open over another), then act.
    func fromMenu(_ action: @escaping () -> Void) {
        let covered = scan != nil || openRecord != nil || species != nil || showPhotoScan || showWalk || showWalks || walkSummary != nil || showPhotoOptions
        scan = nil; openRecord = nil; species = nil; showPhotoScan = false; showWalk = false; showWalks = false; walkSummary = nil
        if showPhotoOptions { showPhotoOptions = false; photoOptionsClosed() }
        if covered { DispatchQueue.main.asyncAfter(deadline: .now() + 0.45, execute: action) } else { action() }
    }

    /// The Photo tab, or slide-to-scan: the tab bar moves onto Photo and the two choices come up.
    func askForPhoto() {
        if tab != .photo { tabBeforePhoto = tab }
        tab = .photo
        showPhotoOptions = true
    }

    /// Nothing picked (or the scan is over): the tab bar goes back to where it was and the slider springs back.
    func photoOptionsClosed() {
        if tab == .photo { tab = tabBeforePhoto }
        sliderReset += 1
        guard returnToWalk else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [self] in   // once the camera or result has fully gone
            guard returnToWalk, scan == nil, !showCamera, !showLibrary, !showPhotoOptions else { return }
            returnToWalk = false
            if WalkTracker.shared.active { showWalk = true }
        }
    }

    /// Photo ID from the walk (its screen, the bar above the tab bar): straight to the camera, then back to the walk.
    func walkPhoto() {
        let wasOpen = showWalk
        showWalk = false
        returnToWalk = true
        DispatchQueue.main.asyncAfter(deadline: .now() + (wasOpen ? 0.45 : 0.05)) { [self] in
            if UIImagePickerController.isSourceTypeAvailable(.camera) { showCamera = true } else { showLibrary = true }
        }
    }

    /// Sound ID from the walk: the Sound tab, then back to the walk after the result.
    func walkListen() {
        showWalk = false
        returnToWalk = true
        tab = .sound
    }

    /// instant: from Live Lens, straight to the answer (no crop screen, no scan animation)
    func open(_ image: UIImage, data: Data?, instant: Bool = false) {
        let s = ScanSession(image: image.uprightCapped(2048), data: data)
        if instant { s.phase = .quick }
        scan = s
        if tab == .photo { tab = tabBeforePhoto }
        sliderReset += 1
    }
}
