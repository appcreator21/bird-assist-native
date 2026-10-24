import SwiftUI
import SwiftData
import PhotosUI
import Photos

/// "Find the birds in your photos": intro, the scan with birds appearing as they're found, then every species found,
/// ready to add to the life list with the dates the photos were taken.
struct PhotoScanView: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var life: [LifeEntry]
    @State private var scanner = PhotoScanner.shared
    @State private var unticked: Set<String> = []
    @State private var ticked: Set<String> = []        // doubtful ones the person ticked on purpose
    @State private var review: PhotoScanner.Group?
    @State private var added: (count: Int, total: Int, heldBack: Int)?
    @State private var pro: Pro.Reason?
    @State private var confetti = 0
    @State private var choice = Choice.all
    @State private var from = Calendar.current.date(byAdding: .month, value: -6, to: .now)!
    @State private var to = Date.now
    @State private var picked: [PhotosPickerItem] = []
    @State private var showPicker = false
    @State private var counts: (all: Int, range: Int, new: Int) = (0, 0, 0)
    enum Choice: Hashable { case new, all, range, pick }

    private var onList: Set<String> { Set(life.map(\.slug)) }

    var body: some View {
        content
            .overlay { ConfettiView(trigger: confetti).allowsHitTesting(false).ignoresSafeArea() }
            .presentationSizing(.page)
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.baBg)
            .sheet(item: $review) { g in ReviewSheet(group: g) }
            .sheet(item: $pro) { ProView(reason: $0) }
            .onAppear { scanner.checkAccess(); if scanner.lastScan != nil { choice = .new }; recount() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in scanner.checkAccess(); recount() }
            .onChange(of: from) { _, _ in recount() }
            .onChange(of: to) { _, _ in recount() }
            .photosPicker(isPresented: $showPicker, selection: $picked, maxSelectionCount: nil, selectionBehavior: .ordered, matching: .images, photoLibrary: .shared())
            .onChange(of: picked) { _, items in if !items.isEmpty { choice = .pick } }
    }

    private var content: some View {
        NavigationStack {
            Group {
                switch scanner.state {
                case .idle, .needsAccess: intro
                case .denied: denied
                case .scanning: scanning
                case .done: results
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.baBg)
            .navigationTitle(scanner.state == .done ? "Birds in your photos" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { Haptics.tap(); dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel("Close")
                }
                if scanner.state == .done {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button { scanner.chooseAgain() } label: { Label("Scan again", systemImage: "arrow.clockwise") }
                            Button(role: .destructive) { scanner.reset(); unticked = []; ticked = [] } label: { Label("Start over", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis") }
                    }
                }
            }
        }
    }

    // MARK: intro

    private var intro: some View {
        ScrollView {
            VStack(spacing: 16) {
                PhotoStackArt().frame(height: 170).padding(.top, 20)
                Eyebrow("On this \(Device.name)")
                Text("Find the birds in your photos").font(.serif(30)).multilineTextAlignment(.center)
                Text("Bird Assist finds every bird you’ve photographed and adds them to your life list with the day you saw them.")
                    .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)

                VStack(spacing: 0) {
                    if scanner.lastScan != nil {
                        option(.new, "New photos only", counts.new == 0 ? "No new photos since your last scan" : "\(counts.new.formatted()) not looked at yet")
                        Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 52)
                    }
                    option(.all, scanner.lastScan != nil ? "All photos again" : "All photos", counts.all > 0 ? "\(counts.all.formatted()) photos" : "Every photo on this \(Device.name)")
                    Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 52)
                    option(.range, "A date range", choice == .range ? "\(counts.range.formatted()) photos" : "A trip, a season, last year")
                    if choice == .range {
                        VStack(spacing: 4) {
                            DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                            DatePicker("To", selection: $to, in: from...Date.now, displayedComponents: .date)
                        }
                        .tint(.gold).padding(.horizontal, 16).padding(.bottom, 10).padding(.leading, 36)
                    }
                    Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 52)
                    option(.pick, "Choose photos", picked.isEmpty ? "Pick the ones to look through" : "\(picked.count) photo\(picked.count == 1 ? "" : "s") chosen") {
                        showPicker = true
                    }
                }
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                .padding(.top, 6)

                if scanner.access == .limited { limitedCard }

                Button { Haptics.firm(); begin() } label: { Label("Scan", systemImage: "photo.stack") }
                    .buttonStyle(.gold).disabled((choice == .pick && picked.isEmpty) || (choice == .new && counts.new == 0)).padding(.top, 6)
                Text("You can close this while it looks. Photos never leave your \(Device.name). Photos kept in iCloud are downloaded at a small size to look at them.")
                    .font(.system(size: 12)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
            }
            .padding(.horizontal, 22).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    private func option(_ c: Choice, _ title: String, _ sub: String, action: (() -> Void)? = nil) -> some View {
        Button {
            Haptics.select()
            withAnimation(.easeInOut(duration: 0.2)) { choice = c }
            action?()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: choice == c ? "largecircle.fill.circle" : "circle").font(.system(size: 21)).foregroundStyle(choice == c ? Color.gold : Color.baMuted)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text(sub).font(.system(size: 13)).foregroundStyle(Color.baMuted)
                }
                Spacer()
                if c == .pick { Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted) }
            }
            .padding(.horizontal, 16).padding(.vertical, 13).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func recount() {
        DispatchQueue.global(qos: .userInitiated).async {
            let all = PhotoScanner.count(.all), range = PhotoScanner.count(.range(from: from, to: to)), new = PhotoScanner.newCount()
            DispatchQueue.main.async { counts = (all, range, new) }
        }
    }

    private func begin() {
        switch choice {
        case .new: scanner.start(.all)                       // already-scanned photos are skipped
        case .all: scanner.rescanAll()
        case .range: scanner.start(.range(from: from, to: to))
        case .pick: scanner.start(.picked(picked.compactMap(\.itemIdentifier)))
        }
    }

    private var denied: some View {
        let restricted = scanner.access == .restricted
        return ScrollView {
            VStack(spacing: 14) {
                Image(systemName: "photo.badge.exclamationmark").font(.system(size: 44)).foregroundStyle(Color.gold).padding(.top, 50)
                Text(restricted ? "Photos are restricted" : "Photos are off for Bird Assist").font(.serif(26)).multilineTextAlignment(.center)
                Text(restricted
                     ? "Screen Time or a device profile on this \(Device.name) stops apps from seeing your photos. Whoever manages it can allow Bird Assist."
                     : "To find the birds in your photos, Bird Assist needs to see them. They’re looked at on your \(Device.name) and never uploaded.")
                    .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                if !restricted {
                    VStack(alignment: .leading, spacing: 10) {
                        step(1, "Tap Open Settings below")
                        step(2, "Tap Photos")
                        step(3, "Choose Full Access (or Limited Access to pick which photos)")
                        step(4, "Come back here; the scan is ready")
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .padding(.top, 6)
                    Button { Haptics.tap(); PhotoScanner.openSettings() } label: { Label("Open Settings", systemImage: "gear") }
                        .buttonStyle(.gold).padding(.top, 8)
                }
            }
            .padding(.horizontal, 28).padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.baBg)
                .frame(width: 22, height: 22).background(Color.gold, in: Circle())
            Text(text).font(.system(size: 15)).foregroundStyle(Color.baInk)
        }
    }

    /// "Limited Access": only the photos the person picked can be scanned. Add more here, or allow all in Settings.
    private var limitedCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Bird Assist can see only some of your photos", systemImage: "photo.badge.checkmark")
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
            Text("You chose Limited Access, so the scan only looks at the \(counts.all.formatted()) photo\(counts.all == 1 ? "" : "s") you’ve shared. Add more, or allow all photos to scan everything.")
                .font(.system(size: 13)).foregroundStyle(Color.baMuted)
            HStack(spacing: 10) {
                Button { Haptics.tap(); scanner.pickMorePhotos { recount() } } label: { Label("Add photos", systemImage: "plus") }
                    .buttonStyle(.glassCapsule)
                Button { Haptics.tap(); PhotoScanner.openSettings() } label: { Text("Allow all photos") }
                    .buttonStyle(.glassCapsule)
            }
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gold.opacity(0.35), lineWidth: 1))
    }

    /// A scan that stopped part way (iOS ended its background time, or something went wrong), with a way to finish it.
    @ViewBuilder private var pausedCard: some View {
        if scanner.hasPending && scanner.state == .done {
            VStack(alignment: .leading, spacing: 8) {
                Label(scanner.problem == nil ? "Scan paused" : "Scan stopped", systemImage: scanner.problem == nil ? "pause.circle" : "exclamationmark.triangle")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
                Text(scanner.problem ?? "Looked at \(scanner.done.formatted()) of \(scanner.total.formatted()) photos before iOS paused it. Everything found so far is kept.")
                    .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                HStack(spacing: 10) {
                    Button { Haptics.firm(); scanner.carryOn() } label: { Label("Carry on", systemImage: "play.fill") }.buttonStyle(.gold)
                    Button("Not now") { Haptics.tap(); withAnimation { scanner.dropPending() } }.buttonStyle(.glassCapsule)
                }
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
    }

    private var cloudNote: String? {
        let n = scanner.cloudSkipped
        return n > 0 ? "\(n.formatted()) photo\(n == 1 ? "" : "s") in iCloud couldn’t be downloaded. They’ll be looked at next scan; check you’re online." : nil
    }

    // MARK: scanning

    private var scanning: some View {
        VStack(spacing: 0) {
            Spacer()
            ZStack {
                ProgressRing(progress: scanner.total > 0 ? Double(scanner.done) / Double(scanner.total) : 0, lineWidth: 6) {
                    VStack(spacing: 2) {
                        Text("\(Set(scanner.hits.map(\.slug)).count)").font(.serif(44)).monospacedDigit().contentTransition(.numericText())
                        Text("species found").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                    }
                }
                .frame(width: 190, height: 190)
            }
            Text("\(scanner.done.formatted()) of \(scanner.total.formatted()) photos").font(.system(size: 15, weight: .semibold)).monospacedDigit()
                .padding(.top, 22)
            Text("You can close this. Bird Assist keeps looking and lets you know when it’s done.")
                .font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(.horizontal, 30).padding(.top, 4)

            // the newest finds, sliding in
            ScrollView(.horizontal) {
                HStack(spacing: 10) {
                    ForEach(latestSpecies, id: \.self) { slug in
                        if let h = scanner.hits.last(where: { $0.slug == slug }) {
                            VStack(spacing: 6) {
                                Color.baSurface.frame(width: 96, height: 96)
                                    .overlay { if let img = scanner.crop(h.asset) { Image(uiImage: img).resizable().scaledToFill() } }
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                Text(Catalog.shared[slug]?.common ?? "").font(.system(size: 12, weight: .medium)).lineLimit(2).frame(width: 96).multilineTextAlignment(.center)
                            }
                            .transition(.scale(scale: 0.6).combined(with: .opacity))
                        }
                    }
                }
                .padding(.horizontal, 20)
                .animation(.spring(response: 0.4, dampingFraction: 0.7), value: latestSpecies)
            }
            .scrollIndicators(.hidden)
            .frame(height: 140).padding(.top, 30)
            Spacer()
            VStack(spacing: 14) {
                Button { Haptics.tap(); dismiss() } label: { Label("Continue in background", systemImage: "arrow.down.right.and.arrow.up.left") }
                    .buttonStyle(.gold)
                Button("Stop scanning") { Haptics.tap(); scanner.stop() }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baMuted)
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
    }

    private var latestSpecies: [String] {
        var seen = Set<String>(), out: [String] = []
        for h in scanner.hits.reversed() where !seen.contains(h.slug) { seen.insert(h.slug); out.append(h.slug); if out.count == 12 { break } }
        return out
    }

    // MARK: results

    private func isTicked(_ g: PhotoScanner.Group) -> Bool {
        if onList.contains(g.slug) { return false }
        return !scanner.needsCheck(g) ? !unticked.contains(g.slug) : ticked.contains(g.slug)
    }

    private var results: some View {
        let groups = scanner.groups
        let new = groups.filter { !onList.contains($0.slug) }
        let chosen = new.filter(isTicked)
        let photos = groups.reduce(0) { $0 + $1.hits.count }
        return ZStack(alignment: .bottom) {
            if groups.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "binoculars").font(.system(size: 40)).foregroundStyle(Color.gold)
                    Text("No birds found yet").font(.serif(26))
                    Text("Bird Assist didn’t find a bird it was sure of in the photos it looked at.")
                        .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                    if let cloudNote { Text(cloudNote).font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center) }
                    pausedCard.padding(.top, 8)
                    Spacer()
                }
                .padding(.horizontal, 28)
            } else {
                List {
                    Section {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(groups.count) species in \(photos) photo\(photos == 1 ? "" : "s")").font(.serif(26))
                            Text(new.isEmpty ? "Every one is already on your life list." : "\(new.count) new for your life list. Tap one to check its photos.")
                                .font(.system(size: 14)).foregroundStyle(Color.baMuted)
                            if let d = scanner.lastScan { Text("Last scan \(d.formatted(.relative(presentation: .named)))").font(.system(size: 12)).foregroundStyle(Color.baMuted.opacity(0.7)) }
                            if let cloudNote { Text(cloudNote).font(.system(size: 12)).foregroundStyle(Color.baMuted.opacity(0.7)) }
                        }
                        .listRowBackground(Color.clear).listRowInsets(.init(top: 8, leading: 4, bottom: 8, trailing: 4))
                    }
                    if scanner.hasPending {
                        Section { pausedCard }.listRowBackground(Color.clear).listRowInsets(.init(top: 0, leading: 0, bottom: 0, trailing: 0))
                    }
                    if !new.isEmpty {
                        Section("New for your list") { ForEach(new) { row($0) } }
                    }
                    let have = groups.filter { onList.contains($0.slug) }
                    if !have.isEmpty {
                        Section("Already on your list") { ForEach(have) { row($0) } }
                    }
                    Color.clear.frame(height: 90).listRowBackground(Color.clear)
                }
                .scrollContentBackground(.hidden)
            }
            if let added {
                addedCard(added).padding(16).transition(.move(edge: .bottom).combined(with: .opacity))
            } else if !chosen.isEmpty {
                Button { add(chosen) } label: { Text("Add \(chosen.count) bird\(chosen.count == 1 ? "" : "s") to your life list") }
                    .buttonStyle(.gold).padding(.horizontal, 20).padding(.bottom, 12)
                    .background(LinearGradient(colors: [.clear, .baBg], startPoint: .top, endPoint: .center).allowsHitTesting(false))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: added?.count)
    }

    private func row(_ g: PhotoScanner.Group) -> some View {
        let sp = Catalog.shared[g.slug], have = onList.contains(g.slug), on = isTicked(g)
        return HStack(spacing: 12) {
            Button { Haptics.tap(); review = g } label: {
                HStack(spacing: 12) {
                    Color.baSurface2.frame(width: 58, height: 58)
                        .overlay { if let img = scanner.crop(g.best.asset) { Image(uiImage: img).resizable().scaledToFill() } }
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sp?.common ?? g.slug).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                        Text(subtitle(g)).font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        if !have && scanner.needsCheck(g) {
                            Text("Check this one · swipe to confirm or remove").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.gold)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if have {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.gold.opacity(0.6)).font(.system(size: 22))
            } else {
                Button {
                    Haptics.select()
                    if !scanner.needsCheck(g) { if on { unticked.insert(g.slug) } else { unticked.remove(g.slug) } }
                    else { if on { ticked.remove(g.slug) } else { ticked.insert(g.slug) } }
                } label: {
                    Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 24)).foregroundStyle(on ? Color.gold : Color.baMuted)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(on ? "Don’t add" : "Add")
            }
        }
        .listRowBackground(Color.baSurface)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { Haptics.tap(); withAnimation { scanner.dismiss(g.slug) } } label: { Label("Remove", systemImage: "xmark") }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if scanner.needsCheck(g) && !have {
                Button { Haptics.firm(); withAnimation { scanner.confirm(g.slug) } } label: { Label("Confirm", systemImage: "checkmark") }.tint(.gold)
            }
        }
    }

    private func subtitle(_ g: PhotoScanner.Group) -> String {
        let n = g.hits.count
        let when = g.first.map { $0.formatted(.dateTime.month(.abbreviated).day().year()) }
        return "\(n) photo\(n == 1 ? "" : "s")" + (when.map { " · first \($0)" } ?? "")
    }

    private func add(_ chosen: [PhotoScanner.Group]) {
        var count = 0, held = 0
        for g in chosen {   // oldest first (groups are sorted that way), so a full free list keeps the earliest finds
            if LifeList.addFromPhotos(g.slug, first: g.first, last: g.last, in: ctx) { count += 1 } else { held += 1 }
        }
        try? ctx.save()
        SightingsMap.pinFromLibrary(chosen, in: ctx)   // the ones with GPS in the photo go on the map too
        StreakReminder.update(ctx); WidgetData.publish(ctx)
        let total = LifeList.count((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? [])
        if count > 0 { confetti += 1; Haptics.lifer() }
        added = (count, total, held)
    }

    private func addedCard(_ a: (count: Int, total: Int, heldBack: Int)) -> some View {
        VStack(spacing: 10) {
            Text(a.count > 0 ? "\(a.count) bird\(a.count == 1 ? "" : "s") added" : "Your free list is full").font(.serif(24)).foregroundStyle(Color.gold)
            Text("Your life list now has \(a.total) bird\(a.total == 1 ? "" : "s").").font(.system(size: 14)).foregroundStyle(Color.baMuted)
            if a.heldBack > 0 {
                Text("\(a.heldBack) more found in your photos. The free list holds \(Pro.freeLifeList) birds; Pro adds them all.")
                    .font(.system(size: 14)).foregroundStyle(Color.baInk).multilineTextAlignment(.center)
                Button { Haptics.tap(); pro = .lifeList } label: { Text(Store.shared.trialEligible ? "Add them with a 7-day free trial" : "Add them with Pro") }.buttonStyle(.gold)
            }
            Button("Done") { Haptics.tap(); dismiss() }.buttonStyle(.glassCapsule)
        }
        .padding(18)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.gold.opacity(0.4), lineWidth: 1))
        .onChange(of: Pro.shared.isPro) { _, pro in if pro { added = nil } }   // bought Pro: the rest can be added now
    }
}

/// All the photos one species was found in; take out any that aren't that bird.
private struct ReviewSheet: View {
    let group: PhotoScanner.Group
    @Environment(\.dismiss) private var dismiss
    @State private var scanner = PhotoScanner.shared
    @State private var species: Species?

    var body: some View {
        let sp = Catalog.shared[group.slug]
        let hits = group.hits.filter { !scanner.excluded.contains($0.asset) }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let sp {
                        Button { species = sp } label: {
                            HStack(spacing: 12) {
                                BirdImage(path: sp.thumb).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sp.common).font(.serif(22)).foregroundStyle(Color.baInk)
                                    Text("Reference photo · tap for the bird’s page").font(.system(size: 12)).foregroundStyle(Color.baMuted)
                                }
                            }
                        }
                    }
                    if scanner.needsCheck(group) {
                        HStack(spacing: 10) {
                            Button { Haptics.firm(); scanner.confirm(group.slug); dismiss() } label: { Label("Confirm", systemImage: "checkmark") }.buttonStyle(.gold)
                            Button { Haptics.tap(); scanner.dismiss(group.slug); dismiss() } label: { Label("Remove", systemImage: "xmark") }.buttonStyle(.glassCapsule)
                        }
                        .padding(.top, 4)
                    }
                    Text("Your photos").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted).padding(.top, 6)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 8)], spacing: 8) {
                        ForEach(hits) { h in
                            VStack(spacing: 4) {
                                Color.baSurface.aspectRatio(1, contentMode: .fit)
                                    .overlay { if let img = scanner.crop(h.asset) { Image(uiImage: img).resizable().scaledToFill() } }
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .overlay(alignment: .topTrailing) { PhotoPill(text: pct(h.prob)).padding(5) }
                                Text(h.date?.formatted(.dateTime.month(.abbreviated).day().year()) ?? "").font(.system(size: 11)).foregroundStyle(Color.baMuted)
                                Button("Not this bird") { Haptics.tap(); withAnimation { scanner.exclude(h.asset) }; if hits.count <= 1 { dismiss() } }
                                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.gold)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(Color.baBg)
            .navigationTitle(sp?.common ?? "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.foregroundStyle(Color.gold) } }
        }
        .presentationDragIndicator(.visible)
        .sheet(item: $species) { SpeciesSheet(species: $0) }
    }
}

/// Three photo cards fanned out, with gold brackets on a bird: the intro picture.
struct PhotoStackArt: View {
    private let birds = Catalog.shared.byCommonness.dropFirst(6).prefix(3).map(\.thumb)
    var body: some View {
        ZStack {
            ForEach(Array(birds.enumerated()), id: \.offset) { i, path in
                BirdImage(path: path).frame(width: 130, height: 150)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.15), lineWidth: 1))
                    .shadow(color: .black.opacity(0.5), radius: 12, y: 8)
                    .overlay { if i == 1 { Brackets(inset: 16, arm: 18).stroke(Color.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round)) } }
                    .rotationEffect(.degrees(Double(i - 1) * 9))
                    .offset(x: CGFloat(i - 1) * 70, y: i == 1 ? -8 : 6)
                    .zIndex(i == 1 ? 1 : 0)
            }
        }
    }
}
