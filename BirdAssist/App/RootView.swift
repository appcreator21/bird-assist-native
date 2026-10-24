import SwiftUI
import PhotosUI
import SwiftData
import UniformTypeIdentifiers

/// The Liquid Glass tab bar: Home · Photo · Sound · Map · List. Photo moves the tab bar onto itself and brings up two
/// choices (Take Photo / Choose Photo); cancelling moves it back to the page you were on, as in the web app.
struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var ctx
    @State private var pickedItem: PhotosPickerItem?
    @State private var dropping = false
    @AppStorage("onboarded") private var onboarded = false
    #if DEBUG
    private let debugInline = ProcessInfo.processInfo.environment["BA_FRAME"] != nil   // DebugFrame shows them inside its frame
    #else
    private let debugInline = false
    #endif

    var body: some View {
        @Bindable var app = app
        // sheets hang off this container, not the TabView: with the walk bar (bottom accessory) on, sheets attached to
        // the TabView itself don't present
        ZStack {
        TabView(selection: Binding(get: { app.tab }, set: { new in
            Haptics.tap()
            if new != .sound { app.returnToWalk = false }   // went somewhere else instead of listening for the walk
            if new == .photo { app.askForPhoto() }
            else if app.showPhotoOptions {   // another tab while the choices are up: cancel them (and spring the slider back)
                app.showPhotoOptions = false
                app.photoOptionsClosed()
                app.tab = new
            } else { app.tab = new }
        })) {
            Tab(value: AppTab.home) { HomeView() } label: { TabIcon("Home", "house.fill") }
            Tab(value: AppTab.photo) { PhotoTabView() } label: { TabIcon("Photo", "camera.fill") }
            Tab(value: AppTab.sound) { SoundTabView() } label: { TabIcon("Sound", "mic.fill") }
            Tab(value: AppTab.map) { SightingsMapView() } label: { TabIcon("Map", "map.fill") }
            Tab(value: AppTab.list) { LifeListView() } label: { TabIcon("List", "list.bullet") }
        }
        .tint(.gold)
        .modifier(WalkBar(active: WalkTracker.shared.active))
        }
        .overlay { if app.showPhotoOptions { PhotoChoices() } }
        .animation(.spring(response: 0.38, dampingFraction: 0.82), value: app.showPhotoOptions)
        // iPad and Mac: drag a bird photo in from Photos, Files, Safari or the Finder and it goes straight to the crop
        .dropDestination(for: DroppedPhoto.self) { items, _ in
            guard let photo = items.first, let img = UIImage(data: photo.data) else { return false }
            Haptics.success()
            app.showPhotoOptions = false
            app.open(img, data: photo.data)
            return true
        } isTargeted: { on in
            if on != dropping { if on { Haptics.soft() }; withAnimation(.spring(response: 0.32, dampingFraction: 0.75)) { dropping = on } }
        }
        .overlay { if dropping { DropGlow().transition(.opacity) } }
        .photosPicker(isPresented: $app.showLibrary, selection: $pickedItem, matching: .images, preferredItemEncoding: .current)
        .onChange(of: app.showLibrary) { _, open in if !open && pickedItem == nil { app.photoOptionsClosed() } }
        .onChange(of: pickedItem) { _, item in
            guard let item else { return }
            Task {
                let data = try? await item.loadTransferable(type: Data.self)
                pickedItem = nil
                if let data, let img = UIImage(data: data) { app.open(img, data: data) } else { app.photoOptionsClosed() }
            }
        }
        .fullScreenCover(isPresented: $app.showLens, onDismiss: { if app.scan == nil { app.photoOptionsClosed() } }) {
            LiveLensView(onPhoto: { img, data in app.open(img, data: data, instant: true) }, onLibrary: { app.showLibrary = true })
        }
        .fullScreenCover(isPresented: $app.showCamera, onDismiss: { if app.scan == nil { app.photoOptionsClosed() } }) {
            CameraPicker { img in app.open(img, data: nil) }.ignoresSafeArea()
        }
        // each sheet gets the app model directly: on a Mac (Designed for iPad) sheets don't always inherit it
        .sheet(item: debugInline ? .constant(nil) : $app.scan, onDismiss: { app.photoOptionsClosed() }) { session in ScanFlowView(session: session).environment(app) }
        .sheet(item: $app.openRecord) { record in ScanFlowView(session: ScanSession(record: record)).environment(app) }
        .sheet(item: debugInline ? .constant(nil) : $app.species) { sp in SpeciesSheet(species: sp) }
        .sheet(isPresented: $app.showPhotoScan) { PhotoScanView().environment(app) }
        .sheet(isPresented: $app.showWalk) { WalkSheet().environment(app) }
        .sheet(isPresented: $app.showWalks) { WalksView().environment(app) }
        .sheet(item: $app.walkSummary) { w in WalkSummaryView(walk: w, celebrate: true) { app.walkSummary = nil }.environment(app).presentationSizing(.page).presentationDragIndicator(.visible) }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { _ in })) {
            OnboardingView { withAnimation { onboarded = true } }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in PhotoScanner.shared.resumeIfNeeded() }
        // widgets and the Control Center button: birdassist://photo, /listen, /photoscan, /map, /list, /species/<slug>;
        // and a .birdmap file opened from Files, AirDrop, Messages or Mail
        .onOpenURL { url in
            if url.isFileURL {
                app.scan = nil; app.species = nil; app.showPhotoOptions = false; app.showWalk = false; app.showWalks = false; app.walkSummary = nil
                app.tab = .map
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.mapImport = url }
                return
            }
            guard url.scheme == "birdassist" else { return }
            app.scan = nil; app.showPhotoOptions = false; app.showWalks = false; app.walkSummary = nil
            if url.host() != "walk" { app.showWalk = false }
            switch url.host() {
            case "photo": app.tab = .home; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.askForPhoto() }
            case "camera": app.tab = .home; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.showCamera = true }
            case "listen": app.tab = .sound
            case "photoscan": app.tab = .home; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.showPhotoScan = true }
            case "list": app.tab = .list
            case "map": app.tab = .map
            case "walk":   // the Live Activity: birdassist://walk, /walk/photo
                app.tab = .home
                if url.lastPathComponent == "photo" && WalkTracker.shared.active { app.showWalk = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.walkPhoto() } }
                else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { app.showWalk = true } }
            case "species": if let sp = Catalog.shared[url.lastPathComponent] { app.species = sp }
            default: app.tab = .home
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: AppDelegate.openWalk)) { _ in
            app.scan = nil; app.species = nil; app.tab = .home
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.showWalk = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: AppDelegate.endWalk)) { _ in   // "End walk" on the reminder
            app.scan = nil; app.species = nil; app.showWalk = false; app.tab = .home
            if let w = WalkTracker.shared.end() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.walkSummary = w } }
        }
        .onReceive(NotificationCenter.default.publisher(for: AppDelegate.openPhotoScan)) { _ in
            app.scan = nil; app.species = nil; app.tab = .home
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { app.showPhotoScan = true }
        }
        #if DEBUG
        .task { app.debugContext = ctx; DebugHooks.run(app) }
        .sheet(isPresented: $app.showPaywall) { ProView(reason: .general) }
        .fullScreenCover(isPresented: $app.showDesign) { if ProcessInfo.processInfo.environment["BA_STREAKMARKS"] != nil { StreakMarkOptions() } else { DesignOptionsView() } }
        .fullScreenCover(isPresented: $app.showHeroReview) { HeroReviewView() }
        #endif
    }
}

/// During a walk: the walk bar above the tab bar (iOS 26.1's bottom accessory, which can come and go).
private struct WalkBar: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        if #available(iOS 26.1, *) {
            content.tabViewBottomAccessory(isEnabled: active) { WalkAccessory() }
        } else if active {
            content.tabViewBottomAccessory { WalkAccessory() }
        } else { content }
    }
}

/// Just the two choices, in a glass card floating above the tab bar (which stays on Photo).
/// Tap outside, swipe the card down, or pick another tab to cancel.
private struct PhotoChoices: View {
    @Environment(AppModel.self) private var app
    @Environment(\.horizontalSizeClass) private var hsc
    @State private var drag: CGFloat = 0
    @State private var shown = false
    @State private var sideRail = false
    private let camera = UIImagePickerController.isSourceTypeAvailable(.camera)

    var body: some View {
        if hsc == .regular { centred } else { sheet }
    }

    /// iPad and Mac (the tab bar is at the top there): a card in the middle of the screen, with a word about dropping photos.
    private var centred: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { cancel() }
            VStack(spacing: 12) {
                Image(systemName: "camera.viewfinder").font(.system(size: 40, weight: .light)).foregroundStyle(Color.gold)
                    .symbolEffect(.bounce, value: shown)
                Text("Identify a bird").font(.serif(26)).foregroundStyle(Color.baInk)
                Text("Choose a photo, or drag one onto Bird Assist from anywhere.")
                    .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true).padding(.bottom, 8)
                if camera {
                    Button { choose(.camera) } label: { Label("Take Photo", systemImage: "camera.fill") }.buttonStyle(.gold)
                }
                Button { choose(.library) } label: { Label("Choose Photo", systemImage: "photo.on.rectangle") }
                    .buttonStyle(camera ? AnyButtonStyle(.glassCapsule) : AnyButtonStyle(.gold))
                    .keyboardShortcut(.defaultAction)
                Button("Cancel") { cancel() }.keyboardShortcut(.cancelAction)
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baMuted).padding(.top, 4)
            }
            .padding(24)
            .frame(maxWidth: 400)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
            .scaleEffect(shown ? 1 : 0.92)
            .transition(.scale(scale: 0.92).combined(with: .opacity))
        }
        .transition(.opacity)
        .onAppear { withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) { shown = true } }
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Color.black.opacity(0.35)
                .contentShape(Rectangle())
                .onTapGesture { cancel() }
                .overlay(alignment: .bottom) {
                    VStack(spacing: 12) {
                        if camera {
                            // Live Lens (LiveLens.swift) is kept but hidden until it works at a distance and on moving birds
                            Button { choose(.camera) } label: { Label("Take Photo", systemImage: "camera.fill") }.buttonStyle(.gold)
                        }
                        Button { choose(.library) } label: { Label("Choose Photo", systemImage: "photo.on.rectangle") }.buttonStyle(.glassCapsule)
                    }
                    .padding(14)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 34, style: .continuous))
                    .padding(.horizontal, 16).padding(.bottom, 12)
                    .offset(y: max(0, drag))
                    .gesture(DragGesture().onChanged { drag = $0.translation.height }.onEnded { g in
                        if g.translation.height > 60 || g.predictedEndTranslation.height > 140 { cancel() }
                        else { withAnimation(.spring(response: 0.3, dampingFraction: 0.75)) { drag = 0 } }
                    })
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            // the tab bar stays visible and tappable (unless it is a rail at the side, as on the folded iPhone Duo)
            Color.clear.frame(height: sideRail ? 0 : 92).allowsHitTesting(false)
        }
        .ignoresSafeArea(edges: .top)
        .onGeometryChange(for: Bool.self) { $0.safeAreaInsets.trailing > 40 || $0.safeAreaInsets.leading > 40 } action: { sideRail = $0 }
        .transition(.opacity)
    }

    private func choose(_ c: AppModel.PhotoChoice) {
        Haptics.tap()
        app.showPhotoOptions = false
        switch c {
        case .lens: app.showLens = true
        case .camera: app.showCamera = true
        case .library: app.showLibrary = true
        }
    }

    private func cancel() {
        Haptics.tap()
        app.showPhotoOptions = false
        app.photoOptionsClosed()
    }
}

/// What sits behind the photo choices while the Photo tab is selected.
private struct PhotoTabView: View {
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.viewfinder").font(.system(size: 54, weight: .light)).foregroundStyle(Color.gold)
            Text("Photo ID").font(.serif(28))
            Text("Bird Assist finds the bird in your photo and frames it for you.").font(.system(size: 15)).foregroundStyle(Color.baMuted)
                .multilineTextAlignment(.center).padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.bottom, 160)
        .background(Color.baBg)
    }
}

/// The system camera (UIImagePickerController): the plain iOS camera screen.
struct CameraPicker: UIViewControllerRepresentable {
    var onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let p = UIImagePickerController()
        p.sourceType = .camera
        p.delegate = context.coordinator
        return p
    }
    func updateUIViewController(_ vc: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ p: CameraPicker) { parent = p }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            let img = info[.originalImage] as? UIImage
            parent.dismiss()
            if let img { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.parent.onPhoto(img) } }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// A tab: just its icon in the bar (no word under it). VoiceOver still reads the name.
private struct TabIcon: View {
    let name: String
    let symbol: String
    init(_ name: String, _ symbol: String) { self.name = name; self.symbol = symbol }
    var body: some View { Label(name, systemImage: symbol).labelStyle(.iconOnly).accessibilityLabel(name) }
}

/// A photo dropped onto the app (iPad, Mac).
struct DroppedPhoto: Transferable {
    let data: Data
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(importedContentType: .image) { DroppedPhoto(data: $0) }
    }
}

/// While a photo is dragged over the app: a gold frame and a glowing target, so it is clear it can be let go.
private struct DropGlow: View {
    @State private var pulse = false
    var body: some View {
        ZStack {
            Color.black.opacity(0.45)
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .strokeBorder(LinearGradient.gold, style: StrokeStyle(lineWidth: 3, dash: [14, 10]))
                .padding(18)
                .shadow(color: .gold.opacity(0.6), radius: 16)
            VStack(spacing: 14) {
                Image(systemName: "viewfinder").font(.system(size: 64, weight: .light)).foregroundStyle(LinearGradient.gold)
                    .scaleEffect(pulse ? 1.08 : 0.94)
                Text("Drop to identify").font(.serif(30)).foregroundStyle(Color.baInk)
                Text("Bird Assist will find the bird and frame it.").font(.system(size: 15)).foregroundStyle(Color.baMuted)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { pulse = true } }
    }
}

/// Lets one button pick between two styles.
struct AnyButtonStyle: ButtonStyle {
    private let make: (Configuration) -> AnyView
    init<S: ButtonStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}
