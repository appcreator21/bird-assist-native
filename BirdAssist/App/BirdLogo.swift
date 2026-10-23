import SwiftUI

/// The app icon's mark (www/icons/icon.svg), drawn as vectors: the gold bird inside grey corner brackets.
struct BirdLogo: View {
    var brackets = true

    var body: some View {
        Canvas { ctx, size in
            let k = min(size.width, size.height) / 100
            ctx.scaleBy(x: k, y: k)
            if brackets {
                ctx.stroke(BirdLogo.bracketPath, with: .color(Color(hex: 0x8E8B84)),
                           style: StrokeStyle(lineWidth: max(1.8, 1.1 / k), lineCap: .round))   // at least ~1 pt when drawn small
            }
            ctx.fill(BirdLogo.birdPath, with: .linearGradient(Gradient(colors: [Color(hex: 0xFFE296), Color(hex: 0xD68E1E)]),
                                                               startPoint: CGPoint(x: 20, y: 0), endPoint: CGPoint(x: 70, y: 100)))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityHidden(true)
    }

    static let birdPath: Path = {
        var p = Path()
        p.move(to: CGPoint(x: 80, y: 40))
        p.addCurve(to: CGPoint(x: 62.5, y: 36), control1: CGPoint(x: 75, y: 34.5), control2: CGPoint(x: 68, y: 33.5))
        p.addCurve(to: CGPoint(x: 35, y: 7), control1: CGPoint(x: 57, y: 27), control2: CGPoint(x: 49, y: 15))
        p.addCurve(to: CGPoint(x: 45.5, y: 42.5), control1: CGPoint(x: 40, y: 20), control2: CGPoint(x: 43.5, y: 32))
        p.addCurve(to: CGPoint(x: 11, y: 61.5), control1: CGPoint(x: 36, y: 45.5), control2: CGPoint(x: 25, y: 51))
        p.addCurve(to: CGPoint(x: 43.5, y: 55.5), control1: CGPoint(x: 24, y: 59), control2: CGPoint(x: 35, y: 57.5))
        p.addCurve(to: CGPoint(x: 53, y: 93), control1: CGPoint(x: 43.5, y: 67), control2: CGPoint(x: 46, y: 79))
        p.addCurve(to: CGPoint(x: 64, y: 51.5), control1: CGPoint(x: 56.5, y: 78), control2: CGPoint(x: 60.5, y: 64))
        p.addCurve(to: CGPoint(x: 80, y: 40), control1: CGPoint(x: 70.5, y: 49.5), control2: CGPoint(x: 76, y: 45.5))
        p.closeSubpath()
        return p
    }()

    /// "M21 34V27a6 6 0 0 1 6 -6H34", turned to each corner
    static let bracketPath: Path = {
        var corner = Path()
        corner.move(to: CGPoint(x: 21, y: 34))
        corner.addLine(to: CGPoint(x: 21, y: 27))
        corner.addArc(center: CGPoint(x: 27, y: 27), radius: 6, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        corner.addLine(to: CGPoint(x: 34, y: 21))
        var all = Path()
        for turn in 0..<4 {
            let t = CGAffineTransform(translationX: 50, y: 50).rotated(by: CGFloat(turn) * .pi / 2).translatedBy(x: -50, y: -50)
            all.addPath(corner, transform: t)
        }
        return all
    }()
}

/// The web app's flame (index.html i-flame), 24-unit grid.
struct WebFlame: Shape {
    func path(in r: CGRect) -> Path {
        let k = min(r.width, r.height) / 24
        var p = Path()
        p.move(to: CGPoint(x: 12.5, y: 2))
        p.addCurve(to: CGPoint(x: 9.9, y: 9), control1: CGPoint(x: 13.1, y: 5.4), control2: CGPoint(x: 11.5, y: 7.2))
        p.addCurve(to: CGPoint(x: 7, y: 15), control1: CGPoint(x: 8.3, y: 10.8), control2: CGPoint(x: 7, y: 12.5))
        p.addArc(center: CGPoint(x: 12, y: 15), radius: 5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
        p.addCurve(to: CGPoint(x: 15.8, y: 11.4), control1: CGPoint(x: 17, y: 13.6), control2: CGPoint(x: 16.5, y: 12.4))
        p.addCurve(to: CGPoint(x: 13.7, y: 13.3), control1: CGPoint(x: 15.3, y: 12.4), control2: CGPoint(x: 14.6, y: 13))
        p.addCurve(to: CGPoint(x: 12.5, y: 2), control1: CGPoint(x: 14.4, y: 9.7), control2: CGPoint(x: 13.6, y: 5.5))
        p.closeSubpath()
        return p.applying(CGAffineTransform(scaleX: k, y: k).concatenating(CGAffineTransform(translationX: r.minX, y: r.minY)))
    }
}
