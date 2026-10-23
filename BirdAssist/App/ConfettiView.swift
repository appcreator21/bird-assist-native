import SwiftUI

/// A burst of gold and cream confetti from the top of the screen each time `trigger` changes (a new lifer, a milestone).
struct ConfettiView: View {
    var trigger: Int
    @State private var bursts: [Burst] = []

    struct Piece { let x, vx, vy, spin, size: Double; let color: Color }
    struct Burst: Identifiable { let id = UUID(); let start = Date.now; let pieces: [Piece] }
    private static let colors: [Color] = [.gold, .goldLight, .goldDeep, .baInk, Color(hex: 0xF8DC94)]

    var body: some View {
        TimelineView(.animation(paused: bursts.isEmpty)) { tl in
            Canvas { ctx, size in
                for b in bursts {
                    let t = tl.date.timeIntervalSince(b.start)
                    guard t < 3.2 else { continue }
                    for p in b.pieces {
                        let x = p.x * size.width + p.vx * t * 60
                        let y = -20 + p.vy * t * 60 + 0.5 * 900 * t * t / 3
                        var c = ctx
                        c.opacity = max(0, 1 - max(0, t - 2.2))
                        c.translateBy(x: x, y: y)
                        c.rotate(by: .degrees(p.spin * t * 360))
                        c.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)), with: .color(p.color))
                    }
                }
            }
        }
        .onChange(of: trigger) { _, _ in
            let pieces = (0..<140).map { _ in
                Piece(x: .random(in: 0.1...0.9), vx: .random(in: -4...4), vy: .random(in: 1...7), spin: .random(in: -2...2),
                      size: .random(in: 7...12), color: Self.colors.randomElement()!)
            }
            bursts.append(Burst(pieces: pieces))
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.4) { bursts.removeAll { Date.now.timeIntervalSince($0.start) > 3.2 } }
        }
    }
}
