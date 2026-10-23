import SwiftUI

/// Gold progress ring (".ring"): a faint track and a gold arc that fills from the top.
struct ProgressRing<Label: View>: View {
    var progress: Double
    var lineWidth: CGFloat = 5
    var color: Color = .gold
    @ViewBuilder var label: Label
    @State private var shown = 0.0

    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.1), lineWidth: lineWidth)
            Circle().trim(from: 0, to: shown).stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)).rotationEffect(.degrees(-90))
            label
        }
        .onAppear { withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.2)) { shown = min(1, progress) } }
        .onChange(of: progress) { _, p in withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 1.2)) { shown = min(1, p) } }
    }
}

/// A bird photo from Media.bundle, filling its frame.
struct BirdImage: View {
    let path: String
    var body: some View {
        if let img = Catalog.shared.image(path) {
            Image(uiImage: img).resizable().scaledToFill()
        } else {
            Color.baSurface
        }
    }
}

/// The tall photo tiles of the home strips (".tile").
struct Tile<Badge: View>: View {
    let image: Image?
    let title: String
    let sub: String
    var check = false
    @ViewBuilder var badge: Badge
    let action: () -> Void

    var body: some View {
        Button(action: { Haptics.tap(); action() }) {
            ZStack(alignment: .bottomLeading) {
                Color.baSurface
                if let image { image.resizable().scaledToFill().frame(width: 148, height: 196).clipped() }
                LinearGradient(colors: [.black.opacity(0.82), .clear], startPoint: .bottom, endPoint: .init(x: 0.5, y: 0.45))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                    Text(sub).font(.system(size: 12)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                .padding(.horizontal, 12).padding(.bottom, 11)
            }
            .frame(width: 148, height: 196)
            .overlay(alignment: .topLeading) { badge.padding(10) }
            .overlay(alignment: .topTrailing) { if check { CheckBadge().padding(10) } }
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.pressable)
    }
}

extension Tile where Badge == EmptyView {
    init(image: Image?, title: String, sub: String, check: Bool = false, action: @escaping () -> Void) {
        self.init(image: image, title: title, sub: sub, check: check, badge: { EmptyView() }, action: action)
    }
}

/// Gold tick in a circle: "on your life list".
struct CheckBadge: View {
    var size: CGFloat = 24
    var body: some View {
        Image(systemName: "checkmark").font(.system(size: size * 0.5, weight: .heavy)).foregroundStyle(Color.goldInk)
            .frame(width: size, height: size).background(LinearGradient.gold, in: Circle())
    }
}

/// Small dark glass pill on photos (".pill").
struct PhotoPill: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(.black.opacity(0.45), in: Capsule()).background(.ultraThinMaterial, in: Capsule())
    }
}

/// Section header row: title on the left, a gold link on the right.
struct RowHead: View {
    let title: String
    var link: String?
    var action: (() -> Void)?
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.serif(22)).foregroundStyle(Color.baInk)
            Spacer()
            if let link, let action { Button(link) { Haptics.tap(); action() }.font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold) }
        }
        .padding(.horizontal, 20)
    }
}
