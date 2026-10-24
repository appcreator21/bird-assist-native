import SwiftUI
import SwiftData
import MapKit
import PhotosUI

// MARK: add or edit a sighting

/// A sighting by hand: which bird (any of the 829, the ones you've seen first), when, a note, and your own photo if
/// you like. A photo with GPS and a date in it can set both. A bird new to you can go on the life list too.
struct AddSightingSheet: View {
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var life: [LifeEntry]
    private let editing: MapSighting?
    private let onDone: (MapSighting) -> Void

    @State private var coordinate: CLLocationCoordinate2D
    @State private var slug: String?
    @State private var date: Date
    @State private var note: String
    @State private var photo: Data?
    @State private var photoItem: PhotosPickerItem?
    @State private var photoPlace: CLLocationCoordinate2D?
    @State private var photoDated = false
    @State private var choosing: Bool
    @State private var query = ""
    @State private var addToList = true
    @State private var pro: Pro.Reason?
    @State private var saved: MapSighting?
    @FocusState private var searchFocused: Bool

    init(coordinate: CLLocationCoordinate2D, slug: String?, onDone: @escaping (MapSighting) -> Void) {
        editing = nil; self.onDone = onDone
        _coordinate = State(initialValue: coordinate); _slug = State(initialValue: slug)
        _date = State(initialValue: .now); _note = State(initialValue: ""); _photo = State(initialValue: nil)
        _choosing = State(initialValue: slug == nil)
    }

    init(editing s: MapSighting, onDone: @escaping (MapSighting) -> Void) {
        editing = s; self.onDone = onDone
        _coordinate = State(initialValue: s.coordinate); _slug = State(initialValue: s.slug)
        _date = State(initialValue: s.date); _note = State(initialValue: s.note); _photo = State(initialValue: s.photo)
        _choosing = State(initialValue: false)
    }

    private var onList: Set<String> { Set(life.map(\.slug)) }
    private var species: Species? { slug.flatMap { Catalog.shared[$0] } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header
                    birdSection
                    if slug != nil && !choosing {
                        whenSection
                        noteSection
                        photoSection
                        if editing == nil, let slug, !onList.contains(slug) { lifeToggle }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 24)
                .readable(620)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.baBg)
            .navigationTitle(editing == nil ? "New Sighting" : "Edit Sighting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Color.baInk) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(editing == nil ? "Pin It" : "Save") { save() }.fontWeight(.bold).foregroundStyle(Color.gold).disabled(slug == nil)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if slug != nil && !choosing {
                    Button { save() } label: { Label(editing == nil ? "Pin It to My Map" : "Save Changes", systemImage: editing == nil ? "mappin.and.ellipse" : "checkmark") }
                        .buttonStyle(.gold).frame(maxWidth: 480)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .frame(maxWidth: .infinity)
                        .background(LinearGradient(colors: [.baBg.opacity(0), .baBg], startPoint: .top, endPoint: .center))
                }
            }
        }
        .tint(.gold)
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .sheet(item: $pro, onDismiss: finish) { ProView(reason: $0) }
        .onChange(of: photoItem) { _, item in load(item) }
    }

    // MARK: sections

    private var header: some View {
        Map(initialPosition: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: 650, longitudinalMeters: 650)), interactionModes: []) {
            Annotation("", coordinate: coordinate, anchor: .bottom) {
                VStack(spacing: -1) {
                    ZStack {
                        Circle().fill(LinearGradient.gold)
                        if let d = photo, let img = UIImage(data: d) {
                            Image(uiImage: img).resizable().scaledToFill().frame(width: 42, height: 42).clipShape(Circle())
                        } else if let sp = species {
                            BirdImage(path: sp.thumb).frame(width: 42, height: 42).clipShape(Circle())
                        } else {
                            Image(systemName: "bird.fill").font(.system(size: 19, weight: .semibold)).foregroundStyle(Color.goldInk)
                        }
                    }
                    .frame(width: 48, height: 48)
                    PinPoint().fill(Color.goldDeep).frame(width: 12, height: 8)
                }
                .shadow(color: .black.opacity(0.45), radius: 6, y: 4)
            }
            .annotationTitles(.hidden)
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .including([.park, .nationalPark, .beach, .campground])))
        .id("\(coordinate.latitude),\(coordinate.longitude)")
        .frame(height: 168)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(alignment: .bottomLeading) {
            Label(Places.shared.name(near: .init(lat: coordinate.latitude, lon: coordinate.longitude)) ?? String(format: "%.4f, %.4f", coordinate.latitude, coordinate.longitude),
                  systemImage: "mappin")
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baInk)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .glassEffect(.regular.tint(.black.opacity(0.3)), in: Capsule())
                .padding(10)
        }
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.06)))
        .allowsHitTesting(false)
    }

    @ViewBuilder private var birdSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Which bird")
            if let sp = species, !choosing {
                HStack(spacing: 14) {
                    BirdImage(path: sp.thumb).frame(width: 58, height: 58).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sp.common).font(.serif(22)).foregroundStyle(Color.baInk)
                        Text(sp.scientific).font(.system(size: 13)).italic().foregroundStyle(Color.baMuted)
                    }
                    Spacer()
                    Button("Change") { Haptics.tap(); query = ""; withAnimation(.snappy) { choosing = true }; searchFocused = true }
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold)
                }
                .padding(12)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(Color.baMuted)
                    TextField("", text: $query, prompt: Text("Search \(Catalog.total) birds").foregroundStyle(Color.baMuted))
                        .focused($searchFocused).autocorrectionDisabled().textInputAutocapitalization(.words)
                        .foregroundStyle(Color.baInk)
                    if !query.isEmpty { Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.baMuted) } }
                }
                .padding(.horizontal, 14).frame(height: 48)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                birdList
            }
        }
    }

    @ViewBuilder private var birdList: some View {
        let q = query.trimmingCharacters(in: .whitespaces)
        if q.isEmpty {
            let mine = Catalog.shared.byCommonness.filter { onList.contains($0.slug) }
            if !mine.isEmpty {
                listHeader("Your birds")
                rows(Array(mine.prefix(60)))
            }
            listHeader(mine.isEmpty ? "Common birds" : "Others nearby and common")
            rows(Array(Catalog.shared.byCommonness.lazy.filter { !onList.contains($0.slug) }.prefix(14)))
        } else {
            let hits = Catalog.shared.byCommonness.filter { $0.common.localizedStandardContains(q) || $0.scientific.localizedStandardContains(q) }
            let ordered = hits.filter { onList.contains($0.slug) } + hits.filter { !onList.contains($0.slug) }
            if ordered.isEmpty {
                SearchNote(symbol: "questionmark.circle", title: "No bird by that name", text: "Try the common name, like “Blue Jay”, or the scientific one.")
            } else { rows(Array(ordered.prefix(50))) }
        }
    }

    private func listHeader(_ t: String) -> some View {
        Text(t).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baMuted).padding(.top, 6)
    }

    private func rows(_ list: [Species]) -> some View {
        LazyVStack(spacing: 2) {
            ForEach(list) { sp in
                Button {
                    Haptics.select()
                    slug = sp.slug; searchFocused = false
                    withAnimation(.snappy) { choosing = false }
                } label: {
                    HStack(spacing: 12) {
                        BirdImage(path: sp.thumb).frame(width: 42, height: 42).clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(sp.common).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                            Text(sp.scientific).font(.system(size: 12)).italic().foregroundStyle(Color.baMuted)
                        }
                        Spacer()
                        if onList.contains(sp.slug) { CheckBadge(size: 20) }
                        if sp.slug == slug { Image(systemName: "checkmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.gold) }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.pressable)
            }
        }
    }

    private var whenSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("When")
            DatePicker("Seen", selection: $date, in: ...Date.now, displayedComponents: [.date, .hourAndMinute])
                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                .padding(.horizontal, 14).frame(minHeight: 52)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            if photoDated {
                Label("Set from your photo", systemImage: "camera.fill").font(.system(size: 12)).foregroundStyle(Color.baMuted)
            }
        }
    }

    private var noteSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Notes")
            TextField("", text: $note, prompt: Text("How many, what it was doing, the weather…").foregroundStyle(Color.baMuted), axis: .vertical)
                .lineLimit(2...6)
                .foregroundStyle(Color.baInk)
                .padding(14)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    private var photoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Eyebrow("Your photo")
            if let d = photo, let img = UIImage(data: d) {
                HStack(spacing: 14) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 76, height: 76)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    VStack(alignment: .leading, spacing: 8) {
                        PhotosPicker(selection: $photoItem, matching: .images) { Text("Choose Another") }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold)
                        Button("Remove") { Haptics.tap(); photo = nil; photoItem = nil; photoPlace = nil }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baMuted)
                    }
                    Spacer()
                }
                .padding(12)
                .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                if let p = photoPlace, CLLocation(latitude: p.latitude, longitude: p.longitude).distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)) > 40 {
                    Button {
                        Haptics.firm()
                        withAnimation(.snappy) { coordinate = p }
                    } label: { Label("Pin it where this photo was taken", systemImage: "location.viewfinder") }
                        .buttonStyle(.glassCapsule)
                }
            } else {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    HStack(spacing: 12) {
                        Image(systemName: "photo.badge.plus").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Add a photo").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                            Text("Optional. It stays on this \(Device.name).").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                        }
                        Spacer()
                    }
                    .padding(14)
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
                .buttonStyle(.pressable)
            }
        }
    }

    private var lifeToggle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $addToList) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add to my life list").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text("A new bird for you.").font(.system(size: 13)).foregroundStyle(Color.baMuted)
                }
            }
            .tint(.gold)
            .padding(14)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
    }

    // MARK: actions

    private func load(_ item: PhotosPickerItem?) {
        guard let item else { return }
        Task {
            guard let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else { return }
            photo = SightingsMap.pinPhoto(img)
            let info = ScanWhere.readPhotoInfo(data)
            photoPlace = info?.coords.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
            if let d = SightingsMap.photoDate(data), d <= .now { date = d; photoDated = true }
            Haptics.soft()
        }
    }

    private func save() {
        guard let slug else { return }
        if let s = editing {
            if s.photo != photo || s.slug != slug { PinThumbs.forget(s.id) }
            s.slug = slug; s.date = date; s.note = note.trimmingCharacters(in: .whitespacesAndNewlines); s.photo = photo
            if s.lat != coordinate.latitude || s.lon != coordinate.longitude { s.coordinate = coordinate }
            try? ctx.save()
            Haptics.success()
            onDone(s); dismiss()
            return
        }
        let s = SightingsMap.add(MapSighting(slug: slug, date: date, coordinate: coordinate, source: .manual, kind: photo != nil ? "photo" : nil,
                                             note: note.trimmingCharacters(in: .whitespacesAndNewlines), photo: photo), in: ctx)
        saved = s
        if addToList && !onList.contains(slug) {
            let ok: Bool
            if Calendar.current.isDateInToday(date) {
                ok = LifeList.log(slug, in: ctx) != nil
            } else {
                ok = LifeList.addFromPhotos(slug, first: date, last: date, in: ctx)
                try? ctx.save()
                StreakReminder.update(ctx); WidgetData.publish(ctx)
            }
            if !ok { pro = .lifeList; return }   // pinned anyway; the Pro screen, then back to the map
            Haptics.lifer()
        }
        finish()
    }

    private func finish() {
        if let s = saved { onDone(s) }
        dismiss()
    }
}

// MARK: export

/// Share the map as a .birdmap file: everything, or just the bird picked in search, with or without your photos.
struct MapShareSheet: View {
    let all: [MapSighting]
    let focus: String?
    @Environment(\.dismiss) private var dismiss
    @State private var onlyFocus = true
    @State private var photos = true

    private var pins: [MapSighting] {
        if onlyFocus, let f = focus { return all.filter { $0.slug == f } }
        return all
    }

    var body: some View {
        let chosen = pins
        let bytes = chosen.compactMap { $0.photo?.count }.reduce(0, +)
        let places = Set(chosen.compactMap(\.place)).count
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    fan(chosen).padding(.top, 10)
                    VStack(spacing: 6) {
                        Text("Share your map").font(.serif(30)).foregroundStyle(Color.baInk)
                        Text("A .birdmap file you can save to Files, AirDrop or send. Open it in Bird Assist on any iPhone, iPad or Mac, on any Apple Account, to add these sightings to that map.")
                            .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                    }
                    HStack(spacing: 10) {
                        stat(chosen.count, "sightings")
                        stat(Set(chosen.map(\.slug)).count, "species")
                        stat(places, "places")
                    }
                    VStack(spacing: 2) {
                        if let f = focus, let sp = Catalog.shared[f] {
                            Picker("What to share", selection: $onlyFocus) {
                                Text("Only \(sp.common)").tag(true)
                                Text("Everything").tag(false)
                            }
                            .pickerStyle(.segmented)
                            .padding(.bottom, 12)
                        }
                        Toggle(isOn: $photos) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Include my photos").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                                Text(bytes == 0 ? "No photos on these pins" : "Adds about \(ByteCountFormatter.string(fromByteCount: Int64(Double(bytes) * 1.34), countStyle: .file))")
                                    .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                            }
                        }
                        .tint(.gold)
                        .disabled(bytes == 0)
                        .padding(14)
                        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    ShareLink(item: MapDocument(file: MapFile.make(chosen, photos: photos && bytes > 0)),
                              preview: SharePreview("Bird Assist map · \(chosen.count) sighting\(chosen.count == 1 ? "" : "s")", image: Image(systemName: "map.fill"))) {
                        Label("Share Map", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.gold)
                    .simultaneousGesture(TapGesture().onEnded { Haptics.firm() })
                    Label("The file goes only where you send it. Bird Assist never uploads your map.", systemImage: "lock.fill")
                        .font(.system(size: 12)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 22).padding(.bottom, 24)
                .readable(560)
            }
            .background(Color.baBg)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.foregroundStyle(Color.gold) } }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }

    private func fan(_ pins: [MapSighting]) -> some View {
        let top = Array(pins.prefix(5))
        return HStack(spacing: -16) {
            ForEach(Array(top.enumerated()), id: \.offset) { i, s in
                ZStack {
                    Circle().fill(LinearGradient.gold)
                    PinPhoto(sighting: s, pixels: 200).frame(width: 58, height: 58).clipShape(Circle())
                }
                .frame(width: 64, height: 64)
                .offset(y: abs(Double(i) - Double(top.count - 1) / 2) * 8)
                .shadow(color: .black.opacity(0.45), radius: 6, y: 4)
            }
        }
        .frame(height: 90)
    }

    private func stat(_ n: Int, _ label: String) -> some View {
        VStack(spacing: 2) {
            Text("\(n)").font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk).monospacedDigit()
            Text(label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: import

/// What's in a map file before it's added: where the birds are, how many are new, and whether they should join the
/// life list too.
struct MapImportSheet: View {
    let preview: MapFile.Preview
    let onDone: ([MapSighting], String) -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @Query private var life: [LifeEntry]
    @State private var addToList = false

    var body: some View {
        let new = preview.new
        let onList = Set(life.map(\.slug))
        let newBirds = Set(new.map(\.slug)).subtracting(onList).count
        let dupes = preview.incoming.count - new.count
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    Map(initialPosition: SightingsMap.rect(preview.incoming.map(\.coordinate)).map { MapCameraPosition.rect($0) } ?? .automatic) {
                        ForEach(Array(preview.incoming.prefix(400).enumerated()), id: \.offset) { _, x in
                            Annotation("", coordinate: x.coordinate, anchor: .center) {
                                Circle().fill(x.duplicate ? AnyShapeStyle(Color.white.opacity(0.5)) : AnyShapeStyle(LinearGradient.gold))
                                    .frame(width: 12, height: 12).overlay(Circle().strokeBorder(Color.baBg, lineWidth: 2))
                            }
                            .annotationTitles(.hidden)
                        }
                    }
                    .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))

                    VStack(spacing: 6) {
                        Eyebrow(preview.fromBirdAssist ? "Bird Assist map" : "GeoJSON file")
                        Text("\(preview.incoming.count) sighting\(preview.incoming.count == 1 ? "" : "s") of \(preview.species) species")
                            .font(.serif(26)).foregroundStyle(Color.baInk).multilineTextAlignment(.center)
                        if let d = preview.exported {
                            Text("Exported \(d.formatted(date: .abbreviated, time: .shortened))").font(.system(size: 14)).foregroundStyle(Color.baMuted)
                        }
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        line("plus.circle.fill", new.isEmpty ? "Nothing new: every sighting is already on your map." : "\(new.count) new to your map")
                        if dupes > 0 { line("checkmark.circle", "\(dupes) already on your map, skipped") }
                        if preview.skipped > 0 { line("questionmark.circle", "\(preview.skipped) point\(preview.skipped == 1 ? "" : "s") without a bird Bird Assist knows, skipped") }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16)
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if newBirds > 0 {
                        Toggle(isOn: $addToList) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Add to my life list too").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                                Text("\(newBirds) bird\(newBirds == 1 ? " isn’t" : "s aren’t") on your list yet. Leave this off for a friend’s map.")
                                    .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                            }
                        }
                        .tint(.gold)
                        .padding(14)
                        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if new.isEmpty {
                        Button("Done") { dismiss() }.buttonStyle(.gold)
                    } else {
                        Button { add() } label: { Label("Add \(new.count) Sighting\(new.count == 1 ? "" : "s")", systemImage: "square.and.arrow.down") }
                            .buttonStyle(.gold)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
                .readable(560)
            }
            .background(Color.baBg)
            .navigationTitle("Import Map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.foregroundStyle(Color.baInk) } }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }

    private func line(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).foregroundStyle(Color.baInk) } icon: { Image(systemName: symbol).foregroundStyle(Color.gold) }
            .font(.system(size: 15))
    }

    private func add() {
        let added = MapFile.add(preview, in: ctx)
        var listed = 0, held = 0
        if addToList {
            let onList = Set(life.map(\.slug))
            for (slug, xs) in Dictionary(grouping: added, by: \.slug) where !onList.contains(slug) {
                let dates = xs.map(\.date)
                if LifeList.addFromPhotos(slug, first: dates.min(), last: dates.max(), in: ctx) { listed += 1 } else { held += 1 }
            }
            try? ctx.save()
            StreakReminder.update(ctx); WidgetData.publish(ctx)
        }
        if listed > 0 { Haptics.lifer() } else { Haptics.success() }
        var msg = "\(added.count) sighting\(added.count == 1 ? "" : "s") added"
        if listed > 0 { msg += " · \(listed) new on your life list" }
        if held > 0 { msg += " · \(held) need Pro" }
        onDone(added, msg)
        dismiss()
    }
}

// MARK: every sighting

/// Every pin as a list, newest first by month, to find one or tidy up.
struct MapListSheet: View {
    @Query(sort: \MapSighting.date, order: .reverse) private var pins: [MapSighting]
    let onPick: (MapSighting) -> Void
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var months: [(key: String, title: String, pins: [MapSighting])] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let list = q.isEmpty ? pins : pins.filter {
            ($0.species?.common.localizedStandardContains(q) ?? false) || ($0.place?.localizedStandardContains(q) ?? false) || $0.note.localizedStandardContains(q)
        }
        let byMonth = Dictionary(grouping: list) { p in
            let c = Calendar.current.dateComponents([.year, .month], from: p.date)
            return String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
        }
        return byMonth.keys.sorted(by: >).map { k in
            let ps = byMonth[k]!.sorted { $0.date > $1.date }
            return (k, ps[0].date.formatted(.dateTime.month(.wide).year()), ps)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                ForEach(months, id: \.key) { m in
                    Section(m.title) {
                        ForEach(m.pins) { s in
                            Button { Haptics.tap(); onPick(s) } label: {
                                HStack(spacing: 12) {
                                    PinPhoto(sighting: s).frame(width: 44, height: 44).clipShape(Circle())
                                        .overlay(Circle().strokeBorder(Color.gold, lineWidth: 1.5))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(s.species?.common ?? "Bird").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                                        Text([s.place, s.date.formatted(.dateTime.month(.abbreviated).day())].compactMap { $0 }.joined(separator: " · "))
                                            .font(.system(size: 13)).foregroundStyle(Color.baMuted).lineLimit(1)
                                    }
                                }
                            }
                            .listRowBackground(Color.baSurface)
                            .swipeActions {
                                Button(role: .destructive) { SightingsMap.remove(s, in: ctx) } label: { Label("Delete", systemImage: "trash") }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.baBg)
            .searchable(text: $query, prompt: "Bird, place or note")
            .navigationTitle("All Sightings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.foregroundStyle(Color.gold) } }
        }
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }
}
