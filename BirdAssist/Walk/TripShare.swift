import SwiftUI

/// Which bird photos go on a shared trip card: the person's own (the square each scan saw), or the app's reference
/// photos (each species' main photo, or a More looks photo from the download or iNaturalist), credited on the card.
enum TripPhotos: String, CaseIterable {
    case own, reference
    var label: String { self == .own ? "My photos" : "Reference photos" }
}

/// A reference photo for the card and the credit line it needs.
struct TripRefPhoto { let image: UIImage; let credit: String }

/// Everything the trip card needs, gathered beforehand: ImageRenderer draws one pass and can't wait on a map or a
/// download, so the map picture and the reference photos are fetched first.
enum TripCardMaker {
    /// The map fills the top of the card behind the title and fades into the background; the walk sits in `routeArea`,
    /// the gap between the title and the numbers.
    static let mapSize = CGSize(width: 360, height: 430)
    static let routeArea = CGRect(x: 52, y: 116, width: 256, height: 128)
    static let headerHeight: CGFloat = 104   // logo, title and place, above the route

    @MainActor static func map(_ walk: Walk) async -> WalkSnapshots.Snap? {
        guard walk.route.count > 1 || !walk.sightingsWithPlace.isEmpty else { return nil }
        return await WalkSnapshots.shared.make(walk, size: mapSize, scale: 3, fit: routeArea)
    }

    /// The card's birds' reference photos: the main photo shipped in the app; if one won't open, the first More looks
    /// photo (from the BirdPhotos download when it is on the phone, else iNaturalist or its cache).
    @MainActor static func referencePhotos(_ slugs: [String]) async -> [String: TripRefPhoto] {
        var out: [String: TripRefPhoto] = [:]
        for slug in slugs {
            if let sp = Catalog.shared[slug], let img = Catalog.shared.image(sp.img, maxPixels: 400) {
                out[slug] = TripRefPhoto(image: img, credit: shortCredit(sp.credit, license: sp.lic))
            } else if let look = Catalog.shared.looks(slug).first, let img = await LookLoader.shared.image(look, hi: false) {
                out[slug] = TripRefPhoto(image: img, credit: shortCredit(look.user ?? "iNaturalist", license: look.licenseName))
            }
        }
        return out
    }

    @MainActor static func render(_ walk: Walk, map: WalkSnapshots.Snap?, photos: TripPhotos, reference: [String: TripRefPhoto]) -> UIImage? {
        let r = ImageRenderer(content: TripCard(walk: walk, map: map, photos: photos, reference: reference))
        r.scale = 3                        // 360 x 640 pt -> 1080 x 1920 px, story size
        return r.uiImage
    }

    /// "Richard Bartz (CC BY-SA 2.5)" from the catalog's long credit strings ("(c) X, some rights reserved (CC BY)",
    /// "X from Somewhere, US · CC BY 2.0 · Wikimedia Commons", "No machine-readable author provided. X assumed ...").
    static func shortCredit(_ credit: String, license: String?) -> String {
        var a = credit.components(separatedBy: " · ").first ?? credit
        a = a.components(separatedBy: "\n").first ?? a
        if a.hasPrefix("(c) ") { a = String(a.dropFirst(4)) }
        if let r = a.range(of: ", some rights reserved") { a = String(a[..<r.lowerBound]) }
        if let r = a.range(of: "No machine-readable author provided. ") { a = String(a[r.upperBound...]) }
        if let r = a.range(of: " assumed") { a = String(a[..<r.lowerBound]) }
        if let r = a.range(of: "realized by ") { a = String(a[r.upperBound...]) }
        if let r = a.range(of: " by using") { a = String(a[..<r.lowerBound]) }
        if let r = a.range(of: ": ", options: .backwards) { a = String(a[r.upperBound...]) }
        if let r = a.range(of: " from ") { a = String(a[..<r.lowerBound]) }
        if let r = a.range(of: " (talk)") { a = String(a[..<r.lowerBound]) }
        a = a.trimmingCharacters(in: .whitespacesAndNewlines)
        if a.count > 30 { a = String(a.prefix(28)).trimmingCharacters(in: .whitespaces) + "…" }
        if a.isEmpty { a = "Unknown" }
        guard let license, !license.isEmpty else { return a }
        return "\(a) (\(license))"
    }
}

/// The walk's map behind the top of the card: the Apple Maps picture, darker under the title and fading into the
/// card's background below the route, with the gold route and the birds' spots drawn on it.
struct TripMap: View {
    let snap: WalkSnapshots.Snap

    var body: some View {
        ZStack {
            Image(uiImage: snap.image).resizable()
                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.42),
                                             .init(color: .black.opacity(0.3), location: 0.6), .init(color: .clear, location: 0.76)],
                                     startPoint: .top, endPoint: .bottom))
            LinearGradient(stops: [.init(color: Color.baBg.opacity(0.85), location: 0), .init(color: Color.baBg.opacity(0.25), location: 0.32),
                                   .init(color: .clear, location: 0.45)], startPoint: .top, endPoint: .bottom)
            if snap.route.count > 1 {
                route.stroke(Color.gold.opacity(0.35), style: StrokeStyle(lineWidth: 10, lineCap: .round, lineJoin: .round))
                route.stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
                    .shadow(color: .gold.opacity(0.6), radius: 5)
                Circle().fill(Color.baInk).frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2)).position(snap.route[0])
            }
            ForEach(Array(snap.birds.enumerated()), id: \.offset) { _, q in
                Circle().fill(Color.gold).frame(width: 10, height: 10)
                    .overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2.2))
                    .shadow(color: .gold.opacity(0.7), radius: 4)
                    .position(q)
            }
        }
        .frame(width: TripCardMaker.mapSize.width, height: TripCardMaker.mapSize.height)
    }

    private var route: Path {
        Path { p in p.move(to: snap.route[0]); snap.route.dropFirst().forEach { p.addLine(to: $0) } }
    }
}

/// Share: a preview of the story-sized card, a choice of whose bird photos go on it, and the share button.
struct TripShareSheet: View {
    let walk: Walk
    @Environment(\.dismiss) private var dismiss
    @AppStorage("tripCardPhotos") private var chosen = TripPhotos.own.rawValue
    @State private var map: WalkSnapshots.Snap?
    @State private var reference: [String: TripRefPhoto] = [:]
    @State private var ready = false
    @State private var image: UIImage?

    private var hasOwn: Bool { walk.sightings.contains { $0.photo != nil } }
    private var photos: TripPhotos { hasOwn ? (TripPhotos(rawValue: chosen) ?? .own) : .reference }
    private var heardOnly: Bool { walk.species.prefix(6).contains { $0.latest.photo == nil } }

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("Share your walk").font(.serif(24)).foregroundStyle(Color.baInk)
                Spacer()
                Button { Haptics.tap(); dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.baInk).frame(width: 36, height: 36)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Close")
            }

            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.baSurface)
                if let image {
                    Image(uiImage: image).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .transition(.opacity)
                } else {
                    ProgressView().tint(.gold)
                }
            }
            .aspectRatio(9 / 16, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .shadow(color: .black.opacity(0.5), radius: 18, y: 8)

            if !walk.species.isEmpty {
                VStack(spacing: 8) {
                    Picker("Bird photos", selection: Binding(get: { photos }, set: { chosen = $0.rawValue; Haptics.tap() })) {
                        ForEach(TripPhotos.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(!hasOwn)
                    Text(note).font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).fixedSize(horizontal: false, vertical: true)
                }
            }

            Group {
                if let image {
                    let pic = Image(uiImage: image)
                    ShareLink(item: pic, preview: SharePreview(walk.title, image: pic)) {
                        Label("Share trip card", systemImage: "square.and.arrow.up")
                    }
                    .simultaneousGesture(TapGesture().onEnded { Haptics.tap() })
                } else {
                    Button {} label: { ProgressView().tint(.goldInk) }.disabled(true)
                }
            }
            .buttonStyle(.gold)
        }
        .frame(maxWidth: 480)
        .padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.baBg)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .task {
            let slugs = walk.species.prefix(6).map(\.slug)
            async let m = TripCardMaker.map(walk)
            async let r = TripCardMaker.referencePhotos(slugs)
            map = await m; reference = await r
            ready = true
            render()
        }
        .onChange(of: chosen) { render() }
    }

    private var note: String {
        if !hasOwn { return "No photos of your own on this walk, so the card uses reference photos. Their credits are printed on it." }
        if photos == .reference { return "Each bird’s reference photo, with the photographers credited on the card." }
        return heardOnly ? "Your own photos. Birds you heard show their name." : "The photos you took on this walk."
    }

    @MainActor private func render() {
        guard ready else { return }
        let ui = TripCardMaker.render(walk, map: map, photos: photos, reference: reference)
        withAnimation(.easeOut(duration: 0.2)) { image = ui }
    }
}
