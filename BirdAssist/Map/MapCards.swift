import SwiftUI

/// The card for a tapped pin: the photo, the bird, when and where, and what can be done with it. Pins on the same
/// spot page sideways.
struct SightingCard: View {
    let stack: [MapSighting]
    @Binding var selected: MapSighting?
    let all: [MapSighting]
    let onSpecies: (MapSighting) -> Void
    let onEdit: (MapSighting) -> Void
    let onMove: (MapSighting) -> Void
    let onDelete: (MapSighting) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if stack.count > 1 {
                TabView(selection: Binding(get: { selected?.id }, set: { id in
                    if let s = stack.first(where: { $0.id == id }) { Haptics.select(); selected = s }
                })) {
                    ForEach(stack) { s in page(s).tag(Optional(s.id)) }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .frame(height: 214)
                HStack(spacing: 6) {
                    ForEach(stack.prefix(12)) { s in
                        Capsule().fill(s.id == selected?.id ? Color.gold : Color.white.opacity(0.2))
                            .frame(width: s.id == selected?.id ? 16 : 6, height: 6)
                    }
                }
                .padding(.bottom, 12)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: selected?.id)
            } else if let s = selected {
                page(s)
            }
        }
        .glassEffect(.regular.tint(.black.opacity(0.28)), in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .gesture(DragGesture(minimumDistance: 20).onEnded { g in   // flick it down to put it away
            if g.translation.height > 50 && abs(g.translation.width) < 80 { Haptics.tap(); onClose() }
        })
    }

    private func page(_ s: MapSighting) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 14) {
                Button { Haptics.tap(); onSpecies(s) } label: {
                    PinPhoto(sighting: s, pixels: 320)
                        .frame(width: 88, height: 88)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gold.opacity(0.6), lineWidth: 1.5))
                }
                .buttonStyle(.pressable)
                .accessibilityLabel("Open \(s.species?.common ?? "bird") page")
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Eyebrow(s.sourceLabel)
                        if let n = firstOf(s) {
                            Text("FIRST OF \(n)").font(.system(size: 9, weight: .heavy)).tracking(0.8).foregroundStyle(Color.goldInk)
                                .padding(.horizontal, 6).padding(.vertical, 2).background(LinearGradient.gold, in: Capsule())
                        }
                    }
                    Text(s.species?.common ?? "Unknown bird").font(.serif(23)).foregroundStyle(Color.baInk)
                        .lineLimit(2).minimumScaleFactor(0.8)
                    Text(s.date.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().year().hour().minute()))
                        .font(.system(size: 13)).foregroundStyle(Color.baMuted)
                    if let place = s.place {
                        Label(place, systemImage: "mappin").font(.system(size: 13)).foregroundStyle(Color.baMuted).lineLimit(1)
                            .labelStyle(MapTightLabel())
                    }
                }
                Spacer(minLength: 0)
                Button { Haptics.tap(); onClose() } label: {
                    Image(systemName: "xmark").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.baInk.opacity(0.8))
                        .frame(width: 30, height: 30).background(.white.opacity(0.1), in: Circle())
                }
                .accessibilityLabel("Close")
            }
            if !s.note.isEmpty {
                Text(s.note).font(.system(size: 14)).foregroundStyle(Color.baInk.opacity(0.85)).lineLimit(2)
            }
            HStack(spacing: 8) {
                action("bird.fill", "Bird") { onSpecies(s) }
                action("pencil", "Edit") { onEdit(s) }
                action("arrow.up.and.down.and.arrow.left.and.right", "Move") { onMove(s) }
                action("trash", "Delete", tint: .low) { onDelete(s) }
            }
        }
        .padding(16)
    }

    /// "First of 4" on the earliest of several sightings of one bird.
    private func firstOf(_ s: MapSighting) -> Int? {
        let same = all.filter { $0.slug == s.slug }
        guard same.count > 1, same.min(by: { $0.date < $1.date })?.id == s.id else { return nil }
        return same.count
    }

    private func action(_ symbol: String, _ title: String, tint: Color = .baInk, _ run: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); run() } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                Text(title).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

/// Icon and text close together, for small lines.
private struct MapTightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.icon.font(.system(size: 11, weight: .semibold)); configuration.title }
    }
}

/// A bird you've seen, in the search list.
struct SeenRow: View {
    let species: Species
    let count: Int
    let last: Date?
    let query: String

    var body: some View {
        HStack(spacing: 12) {
            BirdImage(path: species.thumb).frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(species.common).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.baMuted).lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: count > 0 ? "chevron.right" : "plus.circle.fill")
                .font(.system(size: count > 0 ? 13 : 18, weight: .semibold))
                .foregroundStyle(count > 0 ? Color.baMuted : Color.gold)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .contentShape(Rectangle())
    }

    private var subtitle: String {
        guard count > 0 else { return "On your life list · pin it" }
        let when = last.map { " · last \($0.formatted(.dateTime.month(.abbreviated).day()))" } ?? ""
        return "\(count) on your map" + when
    }
}

/// An empty search, explained.
struct SearchNote: View {
    let symbol: String
    let title: String
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(Color.gold).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
                Text(text).font(.system(size: 13)).foregroundStyle(Color.baMuted).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
    }
}

/// A short message under the search bar ("12 sightings added").
struct ToastPill: View {
    let text: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.gold)
            Text(text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(2)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .glassEffect(.regular.tint(.black.opacity(0.25)), in: Capsule())
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(.isStaticText)
    }
}

/// The first visit to the Map (for people who had the app before it): what it does, in five lines.
struct MapIntro: View {
    let onDone: () -> Void
    @State private var shown = false
    private let birds = ["cyanocitta_cristata", "cardinalis_cardinalis", "sialia_sialis"].compactMap { Catalog.shared[$0] }

    var body: some View {
        ZStack {
            Color.black.opacity(0.5).ignoresSafeArea()
            ScrollView {
                VStack(spacing: 18) {
                    HStack(spacing: -10) {
                        ForEach(Array(birds.enumerated()), id: \.offset) { i, sp in
                            VStack(spacing: -1) {
                                ZStack {
                                    Circle().fill(LinearGradient.gold)
                                    BirdImage(path: sp.thumb).frame(width: 52, height: 52).clipShape(Circle())
                                }
                                .frame(width: 58, height: 58)
                                PinPoint().fill(Color.goldDeep).frame(width: 14, height: 9)
                            }
                            .offset(y: i == 1 ? -14 : 0)
                            .scaleEffect(shown ? 1 : 0.3, anchor: .bottom).opacity(shown ? 1 : 0)
                            .animation(.spring(response: 0.45, dampingFraction: 0.55).delay(0.12 * Double(i)), value: shown)
                            .shadow(color: .black.opacity(0.4), radius: 6, y: 4)
                        }
                    }
                    .padding(.top, 8)
                    VStack(spacing: 6) {
                        Eyebrow("New")
                        Text("Your bird map").font(.serif(30)).foregroundStyle(Color.baInk)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        row("mappin.and.ellipse", "Every sighting, pinned", "Birds you confirm with location on land right where you saw them. Walks and your photos add theirs too.")
                        row("hand.tap.fill", "Add any bird, anywhere", "Press and hold the map, or tap +.")
                        row("magnifyingglass", "Search your birds", "Find every place you’ve seen one.")
                        row("square.and.arrow.up.on.square", "Take it with you", "Export your map as a file and open it on another device or Apple Account.")
                        row("lock.fill", "Yours alone", "Your map stays on this \(Device.name) unless you share the file.")
                    }
                    Button { Haptics.firm(); onDone() } label: { Text("Start Exploring") }.buttonStyle(.gold).padding(.top, 4)
                }
                .padding(24)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxWidth: 440)
            .fixedSize(horizontal: false, vertical: true)
            .glassEffect(.regular.tint(.black.opacity(0.3)), in: RoundedRectangle(cornerRadius: 34, style: .continuous))
            .padding(.horizontal, 18)
            .scaleEffect(shown ? 1 : 0.94)
        }
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { shown = true }; Haptics.soft() }
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.gold).frame(width: 26)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
                Text(text).font(.system(size: 13)).foregroundStyle(Color.baMuted).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
