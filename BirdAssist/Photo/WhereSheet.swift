import SwiftUI

/// "Where and when": an optional place and month for one scan (index.html #whereSheet). A native sheet.
struct WhereSheet: View {
    @Bindable var where_: ScanWhere
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var choosing = false
    private var loc: Location { Location.shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Optional. Knowing the place and month helps tell look-alikes apart.")
                        .font(.system(size: 14)).foregroundStyle(Color.baMuted).padding(.horizontal, 4).padding(.bottom, 8)

                    label("Place")
                    VStack(spacing: 0) {
                        row("Automatic", autoSub, on: where_.mode == .auto) { where_.mode = .auto; choosing = false }
                        divider
                        row("Choose a place", where_.mode == .pick ? (where_.picked?.name ?? "Type a town below") : "Any town in the US", on: where_.mode == .pick) {
                            where_.mode = .pick; choosing = true
                        }
                        if choosing && where_.mode == .pick { search }
                        divider
                        row("Don’t use a place", "Judge the bird on looks and month only", on: where_.mode == .none) { where_.mode = .none; choosing = false }
                    }
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))

                    if loc.setting != .on {
                        Button {
                            Haptics.tap()
                            loc.turnOn { ok in if ok { where_.mode = .auto; choosing = false } }
                        } label: { Label("Use my location", systemImage: "location.fill").font(.system(size: 15, weight: .semibold)) }
                        .foregroundStyle(Color.gold).padding(.top, 4).padding(.horizontal, 4)
                    }

                    label("Month").padding(.top, 14)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        chip("Auto", ScanWhere.shortMonth(where_.autoMonth), on: where_.month == nil) { where_.month = nil }
                        chip("None", "any time", on: where_.month == 0) { where_.month = 0 }
                        ForEach(1...12, id: \.self) { m in chip(ScanWhere.shortMonth(m), nil, on: where_.month == m) { where_.month = m } }
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 30)
            }
            .background(Color.baBg)
            .navigationTitle("Where and when")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { Haptics.tap(); dismiss() }.foregroundStyle(Color.gold) } }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
    }

    private var autoSub: String {
        if where_.autoIsPhoto { return "Where this photo was taken" }
        if loc.here != nil { return "Your location" + (loc.placeName.map { ": \($0)" } ?? "") }
        return "No location: turn it on below, or choose a place"
    }

    private var search: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.baMuted)
                TextField("Town or city", text: $query).textInputAutocapitalization(.words).autocorrectionDisabled()
            }
            .padding(10).background(Color.baSurface2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .padding(.horizontal, 12).padding(.bottom, 6)
            ForEach(Places.shared.search(query), id: \.self) { p in
                Button {
                    Haptics.tap()
                    where_.picked = .init(name: p.label, lat: p.lat, lon: p.lon)
                    query = ""; choosing = false
                } label: {
                    Text(p.label).font(.system(size: 15)).foregroundStyle(Color.baInk)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 10)
                }
            }
        }
    }

    private var divider: some View { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 16) }

    private func label(_ t: String) -> some View {
        Text(t.uppercased()).font(.system(size: 12, weight: .semibold)).tracking(0.6).foregroundStyle(Color.baMuted).padding(.horizontal, 4)
    }

    private func row(_ title: String, _ sub: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text(sub).font(.system(size: 13)).foregroundStyle(Color.baMuted).multilineTextAlignment(.leading)
                }
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.gold) }
            }
            .padding(.horizontal, 16).padding(.vertical, 12).contentShape(Rectangle())
        }
    }

    private func chip(_ title: String, _ sub: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button { Haptics.tap(); action() } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 15, weight: .semibold))
                if let sub { Text(sub).font(.system(size: 11)).opacity(0.75) }
            }
            .foregroundStyle(on ? Color.goldInk : Color.baInk)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(on ? AnyShapeStyle(Color.gold) : AnyShapeStyle(Color.baSurface), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

/// The pill that shows what a scan will be judged by; tap for "Where and when".
struct WherePill: View {
    let where_: ScanWhere
    let action: () -> Void
    var body: some View {
        Button { Haptics.tap(); action() } label: {
            HStack(spacing: 6) {
                Image(systemName: "mappin.and.ellipse").font(.system(size: 13, weight: .semibold))
                Text(where_.pillText).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.right").font(.system(size: 11, weight: .bold)).opacity(0.6)
            }
            .foregroundStyle(where_.pillIsSet ? Color.gold : Color.baInk.opacity(0.85))
            .padding(.horizontal, 14).frame(height: 36)
            .glassEffect(.regular.interactive(), in: Capsule())
        }
    }
}
