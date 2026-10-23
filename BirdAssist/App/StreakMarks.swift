import SwiftUI

/// Candidate marks for the streak (replacing the flame).

/// A bird's footprint: three toes forward, one back, like a track left in the mud. Drawn as strokes.
struct BirdTrack: Shape {
    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + r.width * x, y: r.minY + r.height * y) }
        var p = Path()
        let heel = pt(0.5, 0.56)
        // three toes forward, splayed wide, each with a slight curve; a short one back
        p.move(to: heel); p.addQuadCurve(to: pt(0.5, 0.04), control: pt(0.53, 0.3))
        p.move(to: heel); p.addQuadCurve(to: pt(0.08, 0.3), control: pt(0.26, 0.5))
        p.move(to: heel); p.addQuadCurve(to: pt(0.92, 0.3), control: pt(0.74, 0.5))
        p.move(to: heel); p.addLine(to: pt(0.5, 0.86))
        return p
    }
}

/// A single feather: a long narrow vane with a split, around a curved quill, leaning right.
struct Feather: Shape {
    func path(in r: CGRect) -> Path {
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        var vane = Path()
        vane.move(to: pt(0.5, 0.0))
        vane.addCurve(to: pt(0.53, 0.76), control1: pt(0.7, 0.14), control2: pt(0.68, 0.56))
        vane.addLine(to: pt(0.5, 0.79))
        vane.addCurve(to: pt(0.42, 0.42), control1: pt(0.36, 0.66), control2: pt(0.34, 0.52))   // left edge, lower part
        vane.addLine(to: pt(0.47, 0.4))                                                        // the split
        vane.addLine(to: pt(0.37, 0.36))
        vane.addCurve(to: pt(0.5, 0.0), control1: pt(0.32, 0.2), control2: pt(0.4, 0.06))
        vane.closeSubpath()
        var quill = Path()
        quill.move(to: pt(0.5, 0.08)); quill.addQuadCurve(to: pt(0.48, 1.0), control: pt(0.52, 0.6))
        let shape = vane.subtracting(quill.strokedPath(StrokeStyle(lineWidth: 0.03, lineCap: .round)))
            .union(Path { $0.move(to: pt(0.5, 0.77)); $0.addQuadCurve(to: pt(0.48, 1.0), control: pt(0.505, 0.9)) }
                .strokedPath(StrokeStyle(lineWidth: 0.045, lineCap: .round)))
        let t = CGAffineTransform(translationX: r.minX + r.width / 2, y: r.minY + r.height / 2)
            .rotated(by: .pi / 6).translatedBy(x: -r.width / 2, y: -r.height / 2).scaledBy(x: r.width, y: r.height)
        return shape.applying(t)
    }
}

#if DEBUG
/// BA_STREAKMARKS=1: the four options side by side, each as the Home chip, the streak screen ring and the Welcome
/// Tour's big mark.
struct StreakMarkOptions: View {
    enum Mark: CaseIterable { case track, feather, sunrise, ring
        var name: String { switch self { case .track: "A · Bird track"; case .feather: "B · Feather"; case .sunrise: "C · Sun on the horizon"; case .ring: "D · Day ring, no icon" } }
    }

    @ViewBuilder static func icon(_ m: Mark, _ size: CGFloat, fill: AnyShapeStyle = AnyShapeStyle(LinearGradient.gold)) -> some View {
        switch m {
        case .track: BirdTrack().stroke(fill, style: StrokeStyle(lineWidth: max(1.6, size * 0.11), lineCap: .round, lineJoin: .round)).frame(width: size, height: size)
        case .feather: Feather().fill(fill).frame(width: size, height: size)
        case .sunrise: Image(systemName: "sun.horizon.fill").font(.system(size: size * 0.82, weight: .semibold)).foregroundStyle(fill).frame(width: size, height: size)
        case .ring: Circle().trim(from: 0, to: 0.72).stroke(fill, style: StrokeStyle(lineWidth: max(2, size * 0.16), lineCap: .round)).rotationEffect(.degrees(-90)).padding(size * 0.1).frame(width: size, height: size)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Mark.allCases, id: \.self) { m in
                    VStack(alignment: .leading, spacing: 12) {
                        Text(m.name).font(.system(size: 15, weight: .bold)).foregroundStyle(Color.gold)
                        HStack(spacing: 18) {
                            // Home chip
                            HStack(spacing: 5) {
                                Self.icon(m, 15, fill: AnyShapeStyle(Color.gold))
                                Text("12 days").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                            }
                            .padding(.leading, 9).padding(.trailing, 12).frame(height: 32)
                            .glassEffect(.regular, in: Capsule())
                            // streak screen ring
                            ProgressRing(progress: 0.6, lineWidth: 7) {
                                VStack(spacing: -2) {
                                    Self.icon(m, 18)
                                    Text("12").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk)
                                    Text("days").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.baMuted)
                                }
                            }
                            .frame(width: 104, height: 104)
                            // Welcome Tour mark
                            Self.icon(m, 64).shadow(color: .gold.opacity(0.6), radius: 18)
                                .frame(width: 90, height: 90)
                        }
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                }
            }
            .padding(16).padding(.top, 40)
        }
        .background {
            ZStack { Color.baBg; Image(uiImage: Catalog.shared.image("onboarding/guillemots.jpg") ?? UIImage()).resizable().scaledToFill().opacity(0.08) }.ignoresSafeArea()
        }
    }
}
#endif
