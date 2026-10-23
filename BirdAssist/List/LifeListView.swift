import SwiftUI
import SwiftData

/// Life list: every species, seen ones ticked. (Step 3: free cap, backup and restore.)
struct LifeListView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var ctx
    @Query private var life: [LifeEntry]
    @Query(filter: #Predicate<Walk> { $0.end != nil }, sort: \Walk.start, order: .reverse) private var walks: [Walk]
    @State private var importing = false
    @State private var message: String?
    @State private var pro: Pro.Reason?
    @State private var query = ""
    @State private var gridWidth: CGFloat = 0
    @State private var filter = Filter.all
    @AppStorage("lifeListSort") private var sort = Sort.common
    enum Filter: String, CaseIterable { case all = "All", seen = "Seen", todo = "Still to find" }
    enum Sort: String, CaseIterable {
        case common = "Most seen in the US", name = "Name", scientific = "Scientific name", recent = "Recently seen"
        var symbol: String {
            switch self { case .common: "chart.bar"; case .name: "textformat"; case .scientific: "character.book.closed"; case .recent: "clock" }
        }
    }

    private var seen: Set<String> { Set(life.map(\.slug)) }
    private var shown: [Species] {
        let words = query.lowercased().split(separator: " ")
        let hits = Catalog.shared.byCommonness.filter { sp in
            let k = (sp.common + " " + sp.scientific).lowercased()
            return words.allSatisfy { k.contains($0) } && (filter == .all || (filter == .seen) == seen.contains(sp.slug))
        }
        switch sort {
        case .common: return hits
        case .name: return hits.sorted { $0.common.localizedCaseInsensitiveCompare($1.common) == .orderedAscending }
        case .scientific: return hits.sorted { $0.scientific < $1.scientific }
        case .recent:   // your birds, last seen first; then everything else, most seen first
            let last = Dictionary(life.map { ($0.slug, $0.last) }, uniquingKeysWith: max)
            let mine = hits.filter { last[$0.slug] != nil }.sorted { last[$0.slug]! > last[$1.slug]! }
            return mine + hits.filter { last[$0.slug] == nil }
        }
    }

    /// Your walks: the newest one's map, how many walks and birds, and a way into the folder (or to start one).
    private var walksRow: some View {
        Button { Haptics.tap(); if walks.isEmpty { app.showWalk = true } else { app.showWalks = true } } label: {
            HStack(spacing: 14) {
                Group {
                    if let w = walks.first { WalkMapImage(walk: w, lineWidth: 2.5, dot: 6) }
                    else {
                        ZStack {
                            AreaMap(center: AreaMap.here(), meters: 1000)
                            PlaceholderRoute().stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round)).padding(12)
                                .shadow(color: .gold.opacity(0.5), radius: 4)
                        }
                    }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your walks").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text(walks.isEmpty ? "Go on a bird walk: every bird you find, with your route"
                         : "\(walks.count) walk\(walks.count == 1 ? "" : "s") · \(Set(walks.flatMap { $0.sightings.map(\.slug) }).count) species · \(WalkFormat.distance(walks.map(\.meters).reduce(0, +)))")
                        .font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted.opacity(0.7))
            }
            .padding(10)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.pressable)
    }

    var body: some View {
        let n = LifeList.count(life), next = LifeList.next(after: n)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Columns(from: Wide.two, spacing: 24, split: 0.5, alignment: .center) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text("\(n)").font(.serif(44)).monospacedDigit()
                                Text("/ \(Catalog.total) birds").font(.system(size: 17)).foregroundStyle(Color.baMuted)
                            }
                            ProgressView(value: Double(n), total: Double(Catalog.total)).tint(.gold)
                            Text(n >= Catalog.total ? "Every bird in the country." : n > 0 ? "\(next - n) more to reach \(next)" : "Scan your first bird to begin")
                                .font(.system(size: 14)).foregroundStyle(Color.baMuted)
                            if !Pro.shared.isPro {
                                Button { Haptics.tap(); pro = .lifeList } label: {
                                    Text(n >= Pro.freeLifeList ? "Free list full: \(Pro.freeLifeList) of \(Pro.freeLifeList) birds. Get Pro to keep adding."
                                         : "Free list: \(n) of \(Pro.freeLifeList) birds")
                                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    } second: {
                        walksRow.padding(.top, 6)
                    }
                    Picker("Show", selection: $filter) { ForEach(Filter.allCases, id: \.self) { Text($0.rawValue) } }
                        .pickerStyle(.segmented).padding(.top, 6)
                        .frame(maxWidth: 520)
                        .onChange(of: filter) { _, _ in Haptics.select() }
                }
                .padding(.horizontal, 20)
                .frame(maxWidth: Wide.page)
                .frame(maxWidth: .infinity)

                // phones: three across; bigger screens: bigger photos, and as many across as fit
                LazyVGrid(columns: [GridItem(.adaptive(minimum: gridWidth >= Wide.two ? 150 : 104), spacing: gridWidth >= Wide.two ? 14 : 10)], spacing: gridWidth >= Wide.two ? 18 : 14) {
                    ForEach(shown) { sp in
                        Button { Haptics.tap(); app.species = sp } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                BirdImage(path: sp.thumb).frame(minWidth: 0, maxWidth: .infinity).aspectRatio(1, contentMode: .fill)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                    .overlay(alignment: .topTrailing) { if seen.contains(sp.slug) { CheckBadge(size: 22).padding(6) } }
                                    .opacity(seen.contains(sp.slug) || filter != .all ? 1 : 0.92)
                                Text(sp.common).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.baInk).lineLimit(2, reservesSpace: true)
                            }
                        }
                        .buttonStyle(.pressable)
                    }
                }
                .padding(.horizontal, 16).padding(.top, 16)
                .frame(maxWidth: Wide.page)
                .frame(maxWidth: .infinity)
                .readWidth($gridWidth)

                if shown.isEmpty {
                    Text(!query.isEmpty ? "No birds match that search." : filter == .seen ? "Nothing here yet. Scan a bird and confirm the match to start your life list." : "You found them all.")
                        .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(40)
                }
            }
            .background(Color.baBg)
            .navigationTitle("Life list")
            // always on screen, under the frosted bar as the list scrolls beneath it
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search birds")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { Haptics.tap(); app.showPhotoScan = true } label: { Image(systemName: "photo.stack").font(.system(size: 15, weight: .semibold)) }
                        .accessibilityLabel("Find birds in your photos")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("Sort by", selection: $sort) {
                            ForEach(Sort.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol) }
                        }
                    } label: {
                        Image(systemName: "arrow.up.arrow.down").font(.system(size: 15, weight: .semibold))
                    }
                    .accessibilityLabel("Sort")
                }
            }
            .onChange(of: sort) { _, _ in Haptics.select() }
            .alert(message ?? "", isPresented: Binding(get: { message != nil && pro == nil }, set: { if !$0 { message = nil } })) { Button("OK") {} }
            .sheet(item: $pro, onDismiss: { message = nil }) { ProView(reason: $0) }
        }
    }
}
