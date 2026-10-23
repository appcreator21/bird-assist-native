import SwiftUI
import SwiftData
import WebKit

/// A bird's page (app.js openSpecies), as a native sheet: swipe through its photos, log or remove a sighting,
/// More looks, and the credit for every photo. Drag down to close.
struct SpeciesSheet: View {
    let species: Species
    @Environment(\.modelContext) private var ctx
    @Query private var life: [LifeEntry]
    @State private var page = 0
    @State private var doc: Doc?
    @State private var pro: Pro.Reason?

    private var looks: [Look] { Catalog.shared.looks(species.slug) }
    static let freeLooks = 2
    /// Free shows the main photo and the first two looks; the rest are Pro.
    private func isLocked(_ i: Int) -> Bool { !Pro.shared.isPro && i >= Self.freeLooks }
    private var entry: LifeEntry? { life.first { $0.slug == species.slug } }

    struct Doc: Identifiable { let id: String; let title: String }

    var body: some View {
        ScrollViewReader { reader in
            GeometryReader { g in
                ScrollView {
                    if g.size.width >= 700 {   // iPad and Mac: the photos beside the name and buttons, then the looks across
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(alignment: .top, spacing: 28) {
                                gallery(height: min(600, max(400, g.size.height * 0.62)))
                                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                                    .frame(width: (g.size.width - 76) * 0.56)
                                    .id("top")
                                VStack(alignment: .leading, spacing: 28) { info; fine }
                                    .padding(.top, 6)
                            }
                            .padding(.horizontal, 24).padding(.top, 34)
                            if !looks.isEmpty { moreLooks(reader, wide: true).padding(.top, 34).padding(.horizontal, 8) }
                        }
                        .padding(.bottom, 40)
                    } else {
                        VStack(alignment: .leading, spacing: 0) {
                            gallery(height: 420).id("top")
                            info.padding(.horizontal, 20).padding(.top, 18)
                            if !looks.isEmpty { moreLooks(reader).padding(.top, 28) }
                            fine.padding(.horizontal, 20).padding(.top, 28)
                        }
                        .padding(.bottom, 40)
                        .readable(640)
                    }
                }
                .scrollIndicators(.hidden)
                .ignoresSafeArea(edges: g.size.width >= 700 ? [] : .top)
            }
        }
        .background(Color.baBg)
        .presentationSizing(.page)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .sheet(item: $doc) { d in DocSheet(title: d.title, url: Catalog.shared.page(d.id)) }
        .sheet(item: $pro) { ProView(reason: $0) }
    }

    // MARK: photos: the main one, then every More looks photo

    private func gallery(height: CGFloat) -> some View {
        TabView(selection: $page) {
            photoPage(credit: species.credit, kind: nil) { BirdImage(path: species.img) }.tag(0)
            ForEach(Array(looks.enumerated()), id: \.offset) { i, look in
                if isLocked(i) {
                    Color.baSurface
                        .overlay { LookPhoto(look: look, hi: false).blur(radius: 24) }.clipped()
                        .overlay {
                            VStack(spacing: 10) {
                                Image(systemName: "lock.fill").font(.system(size: 24, weight: .semibold))
                                Text("\(looks.count - Self.freeLooks) more look\(looks.count - Self.freeLooks == 1 ? "" : "s") of this bird").font(.system(size: 16, weight: .semibold))
                                Button("See them with Pro") { Haptics.tap(); pro = .looks }.font(.system(size: 15, weight: .bold)).foregroundStyle(Color.gold)
                            }
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.5), radius: 6)
                        }
                        .tag(i + 1)
                } else {
                    photoPage(credit: look.credit, kind: nil) { LookPhoto(look: look, hi: true) }.tag(i + 1)
                }
            }
        }
        .tabViewStyle(.page(indexDisplayMode: looks.isEmpty ? .never : .automatic))
        .frame(height: height)
        .onChange(of: page) { _, _ in Haptics.tap() }
    }

    private func photoPage<P: View>(credit: String, kind: String?, @ViewBuilder photo: () -> P) -> some View {
        Color.baSurface
            .overlay { photo() }
            .clipped()
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.black.opacity(0.55), .clear], startPoint: .bottom, endPoint: .top).frame(height: 90)
            }
            .overlay(alignment: .bottomLeading) {
                HStack(spacing: 8) {
                    if let kind { Text(kind).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.goldInk)
                        .padding(.horizontal, 9).padding(.vertical, 3).background(LinearGradient.gold, in: Capsule()) }
                    Text(credit).font(.system(size: 10)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                }
                .padding(.horizontal, 16).padding(.bottom, 36)
            }
    }

    // MARK: name, life list, actions

    private var info: some View {
        VStack(alignment: .leading, spacing: 6) {
            Eyebrow(entry != nil ? "On your life list" : "Not found yet")
            Text(species.common).font(.serif(32)).foregroundStyle(Color.baInk)
            Text(species.scientific).font(.system(size: 16)).italic().foregroundStyle(Color.baMuted)
            if let e = entry {
                HStack(spacing: 8) {
                    chip("Seen \(e.count)×", hot: true)
                    chip("First \(Self.niceDay(e.first))")
                    if e.last != e.first { chip("Last \(Self.niceDay(e.last))") }
                }
                .padding(.top, 6)
            }
            VStack(spacing: 10) {
                if entry == nil {
                    Button { log() } label: { Label("I’ve seen this bird", systemImage: "checkmark") }.buttonStyle(.gold)
                } else {
                    Button { log() } label: { Label("Log another sighting", systemImage: "checkmark") }.buttonStyle(.glassCapsule)
                    Button("Remove from life list") { Haptics.tap(); LifeList.remove(species.slug, in: ctx) }.buttonStyle(.glassCapsule)
                }
                if let url = URL(string: "https://www.inaturalist.org/taxa/\(species.taxon)") {
                    Link(destination: url) { Text("Field notes on iNaturalist") }.buttonStyle(.glassCapsule)
                }
            }
            .padding(.top, 16)
        }
    }

    private func chip(_ text: String, hot: Bool = false) -> some View {
        Text(text).font(.system(size: 13, weight: .semibold))
            .foregroundStyle(hot ? Color.goldInk : Color.baInk)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(hot ? AnyShapeStyle(LinearGradient.gold) : AnyShapeStyle(Color.baSurface2), in: Capsule())
    }

    private func log() {
        switch LifeList.log(species.slug, in: ctx) {
        case true?: Haptics.lifer()
        case false?: Haptics.firm()
        case nil: Haptics.tap(); pro = .lifeList
        }
    }

    // MARK: More looks

    private func moreLooks(_ reader: ScrollViewProxy, wide: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("More looks").font(.serif(20)).foregroundStyle(Color.baInk).padding(.horizontal, 20)
            LazyVGrid(columns: wide ? [GridItem(.adaptive(minimum: 150), spacing: 8)] : Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: wide ? 8 : 6) {
                ForEach(Array(looks.enumerated()), id: \.offset) { i, look in
                    Button {
                        Haptics.tap()
                        if isLocked(i) { pro = .looks } else { withAnimation { page = i + 1; reader.scrollTo("top", anchor: .top) } }
                    } label: {
                        Color.baSurface
                            .aspectRatio(1, contentMode: .fit)
                            .overlay { LookPhoto(look: look, hi: false).blur(radius: isLocked(i) ? 12 : 0) }
                            .overlay { if isLocked(i) { Image(systemName: "lock.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(.white).shadow(radius: 4) } }
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.pressable)
                }
            }
            .padding(.horizontal, 16)
            if !Pro.shared.isPro && looks.count > Self.freeLooks {
                Button { Haptics.tap(); pro = .looks } label: {
                    Text("See all \(looks.count) looks of this bird with Pro").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold)
                }
                .padding(.horizontal, 20)
            }
        }
    }

    // MARK: credits

    private var fine: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Main photo: \(species.credit).")
            Text("Every photo here allows commercial use (CC0, CC BY, CC BY-SA or public domain), resized and cropped for the app.")
            HStack(spacing: 14) {
                Button("All photo credits") { doc = Doc(id: "credits.html", title: "Photo credits") }
                Button("Privacy") { doc = Doc(id: "privacy.html", title: "Privacy") }
            }
            .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
        }
        .font(.system(size: 12)).foregroundStyle(Color.baMuted)
    }

    static func niceDay(_ key: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
        return f.date(from: key)?.formatted(.dateTime.month(.abbreviated).day().year()) ?? key
    }
}

/// A More looks photo from Media.bundle: full size in the gallery, small in the grid.
struct LookPhoto: View {
    let look: Look
    let hi: Bool

    var body: some View {
        if let img = Catalog.shared.image(look.file, maxPixels: hi ? 1400 : 420) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Image(systemName: "photo").foregroundStyle(Color.baMuted)
        }
    }
}

/// credits.html / privacy.html from Media.bundle, inside the app.
struct DocSheet: View {
    let title: String
    let url: URL
    var body: some View {
        NavigationStack {
            WebPage(url: url).ignoresSafeArea(edges: .bottom).background(Color.baBg)
                .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
        }
        .presentationDragIndicator(.visible)
    }
}

private struct WebPage: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> WKWebView {
        let v = WKWebView()
        v.isOpaque = false
        v.backgroundColor = UIColor(Color.baBg)
        v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        return v
    }
    func updateUIView(_ v: WKWebView, context: Context) {}
}
