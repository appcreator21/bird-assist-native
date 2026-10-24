import SwiftUI

/// One bird on the map: the person's own photo (or the reference one) in a gold ring, with a point at the spot.
/// Selected, it lifts and shows the bird's name. A pin just added drops in from above with a bounce.
struct MapPin: View {
    let sighting: MapSighting
    var selected = false
    var dropIn = false
    var dimmed = false
    @State private var landed = false

    var body: some View {
        VStack(spacing: -1) {
            ZStack {
                Circle().fill(LinearGradient.gold)
                PinPhoto(sighting: sighting)
                    .frame(width: 42, height: 42).clipShape(Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.25), lineWidth: 0.5))
            }
            .frame(width: 48, height: 48)
            PinPoint().fill(Color.goldDeep).frame(width: 12, height: 8)
        }
        .shadow(color: .black.opacity(0.45), radius: selected ? 10 : 5, y: selected ? 6 : 3)
        .overlay(alignment: .top) {
            if selected, let sp = sighting.species {
                Text(sp.common).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .glassEffect(.regular, in: Capsule())
                    .offset(y: -34)
                    .transition(.scale(scale: 0.6, anchor: .bottom).combined(with: .opacity))
            }
        }
        .scaleEffect(selected ? 1.22 : 1, anchor: .bottom)
        .opacity(dimmed ? 0.35 : 1)
        .offset(y: dropIn && !landed ? -60 : 0)
        .scaleEffect(dropIn && !landed ? 0.4 : 1, anchor: .bottom)
        .animation(.spring(response: 0.34, dampingFraction: 0.62), value: selected)
        .onAppear {
            guard dropIn else { return }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.5).delay(0.05)) { landed = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(sighting.species?.common ?? "Bird")
        .accessibilityValue(sighting.date.formatted(date: .abbreviated, time: .omitted))
        .accessibilityAddTraits(.isButton)
    }
}

/// Several birds close together: their photos fanned like a little stack of prints, and how many there are.
struct ClusterPin: View {
    let cluster: PinCluster
    var dimmed = false

    var body: some View {
        let top = Array(cluster.members.prefix(3))
        ZStack {
            ForEach(Array(top.enumerated().reversed()), id: \.offset) { i, s in
                ZStack {
                    Circle().fill(LinearGradient.gold)
                    PinPhoto(sighting: s).frame(width: 40, height: 40).clipShape(Circle())
                }
                .frame(width: 46, height: 46)
                .rotationEffect(.degrees(Double(i) * 9 - 9))
                .offset(x: CGFloat(i) * 9 - 9, y: CGFloat(i) * -2)
                .shadow(color: .black.opacity(0.4), radius: 4, y: 2)
            }
        }
        .frame(width: 70, height: 56)
        .overlay(alignment: .topTrailing) {
            Text(cluster.members.count < 1000 ? "\(cluster.members.count)" : "999+")
                .font(.system(size: 13, weight: .heavy, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color.goldInk)
                .padding(.horizontal, 7).frame(minWidth: 24, minHeight: 24)
                .background(Color.goldLight, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.baBg, lineWidth: 2))
                .offset(x: 6, y: -6)
        }
        .opacity(dimmed ? 0.35 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(cluster.members.count) sightings")
        .accessibilityHint("Zooms in")
        .accessibilityAddTraits(.isButton)
    }
}

/// The photo inside a pin: the person's own when there is one, else the bird's reference photo (with a small
/// waveform for a bird that was heard).
struct PinPhoto: View {
    let sighting: MapSighting
    var pixels = 132
    var body: some View {
        if let img = PinThumbs.image(for: sighting, pixels: pixels) {
            Image(uiImage: img).resizable().scaledToFill()
                .overlay(alignment: .bottom) {
                    if sighting.photo == nil && sighting.kind == "sound" {
                        Image(systemName: "waveform").font(.system(size: 8, weight: .heavy)).foregroundStyle(Color.goldInk)
                            .padding(3).background(Color.gold, in: Circle()).padding(.bottom, 2)
                    }
                }
        } else { Color.baSurface2 }
    }
}

/// The little point under a pin.
struct PinPoint: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.midX - r.width * 0.12, y: r.minY + r.height * 0.5))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX + r.width * 0.12, y: r.minY + r.height * 0.5))
        p.closeSubpath()
        return p
    }
}

/// The target in the middle of the map while placing a sighting: a gold pin floating over a shadow, which bobs while
/// the map moves and settles when it stops.
struct PlacingTarget: View {
    let moving: Bool
    var body: some View {
        ZStack {
            Ellipse().fill(.black.opacity(0.35)).frame(width: moving ? 14 : 20, height: moving ? 5 : 7).blur(radius: 2)
            VStack(spacing: -1) {
                ZStack {
                    Circle().fill(LinearGradient.gold)
                    Image(systemName: "bird.fill").font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.goldInk)
                }
                .frame(width: 48, height: 48)
                PinPoint().fill(Color.goldDeep).frame(width: 12, height: 8)
            }
            .shadow(color: .black.opacity(0.45), radius: 6, y: 4)
            .offset(y: moving ? -42 : -30)
        }
        .animation(.spring(response: 0.3, dampingFraction: 0.6), value: moving)
        .allowsHitTesting(false)
    }
}
