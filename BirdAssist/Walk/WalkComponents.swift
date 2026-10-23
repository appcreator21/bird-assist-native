import SwiftUI
import MapKit

/// The route as a line fitted into its frame (north up, true proportions): the trip card and walk tiles draw it
/// without a map, so no map tiles end up in a shared image.
struct RouteShape: Shape {
    let points: [CLLocationCoordinate2D]
    var inset: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let pts = Self.fit(points, in: rect.insetBy(dx: inset, dy: inset))
        guard pts.count > 1 else { return p }
        p.move(to: pts[0])
        for q in pts.dropFirst() { p.addLine(to: q) }
        return p
    }

    /// Projects coordinates into the rect, centred, keeping the shape's real proportions.
    static func fit(_ cs: [CLLocationCoordinate2D], in rect: CGRect) -> [CGPoint] {
        guard let lat0 = cs.first?.latitude else { return [] }
        let k = cos(lat0 * .pi / 180)
        let xy = cs.map { CGPoint(x: $0.longitude * k, y: -$0.latitude) }
        let minX = xy.map(\.x).min()!, maxX = xy.map(\.x).max()!, minY = xy.map(\.y).min()!, maxY = xy.map(\.y).max()!
        let w = max(maxX - minX, 1e-9), h = max(maxY - minY, 1e-9)
        let s = min(rect.width / w, rect.height / h)
        let ox = rect.minX + (rect.width - w * s) / 2, oy = rect.minY + (rect.height - h * s) / 2
        return xy.map { CGPoint(x: ox + ($0.x - minX) * s, y: oy + ($0.y - minY) * s) }
    }
}

/// A walk with too few points for a route: a soft gold loop, so the tile isn't empty.
struct PlaceholderRoute: Shape {
    static func start(in r: CGRect) -> CGPoint { CGPoint(x: r.minX + r.width * 0.12, y: r.minY + r.height * 0.78) }
    static func end(in r: CGRect) -> CGPoint { CGPoint(x: r.minX + r.width * 0.88, y: r.minY + r.height * 0.24) }

    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: Self.start(in: r))
        p.addCurve(to: CGPoint(x: r.minX + r.width * 0.55, y: r.minY + r.height * 0.3),
                   control1: CGPoint(x: r.minX + r.width * 0.2, y: r.minY + r.height * 0.2), control2: CGPoint(x: r.minX + r.width * 0.42, y: r.minY + r.height * 0.62))
        p.addCurve(to: Self.end(in: r),
                   control1: CGPoint(x: r.minX + r.width * 0.66, y: r.minY + r.height * 0.05), control2: CGPoint(x: r.minX + r.width * 0.8, y: r.minY + r.height * 0.45))
        return p
    }
}

/// The gold route on a dark tile, drawn in when it first appears.
struct RouteArt: View {
    let walk: Walk
    var lineWidth: CGFloat = 3
    var animate = false
    @State private var drawn: CGFloat = 1

    var body: some View {
        let pts = walk.route.map(\.coordinate)
        ZStack {
            if pts.count > 1 {
                RouteShape(points: pts, inset: lineWidth * 3).trim(from: 0, to: drawn)
                    .stroke(LinearGradient.gold, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                    .shadow(color: .gold.opacity(0.5), radius: lineWidth * 2)
            } else {
                PlaceholderRoute().trim(from: 0, to: drawn)
                    .stroke(Color.gold.opacity(0.45), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, dash: [lineWidth * 0.1, lineWidth * 2.6]))
            }
        }
        .onAppear {
            guard animate else { return }
            drawn = 0
            withAnimation(.timingCurve(0.45, 0, 0.2, 1, duration: 1.6).delay(0.25)) { drawn = 1 }
        }
    }
}

/// The breathing gold dot that says a walk is live.
struct LiveDot: View {
    var size: CGFloat = 9
    @State private var on = false
    var body: some View {
        Circle().fill(Color.gold).frame(width: size, height: size)
            .background(Circle().fill(Color.gold.opacity(0.45)).scaleEffect(on ? 2.6 : 1).opacity(on ? 0 : 1))
            .onAppear { withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { on = true } }
    }
}

/// Hold to end: the capsule fills with gold while held, the phone hums stronger as it fills, and a heavy tap
/// lands when it's done. Letting go early springs it back, so a walk is never ended by a stray touch.
struct HoldToEnd: View {
    var label = "Hold to end walk"
    var seconds = 1.1
    let onDone: () -> Void
    @State private var progress: CGFloat = 0
    @State private var holding = false
    @State private var task: Task<Void, Never>?

    var body: some View {
        ZStack(alignment: .leading) {
            Capsule().fill(Color.white.opacity(0.07))
            GeometryReader { g in
                Capsule().fill(LinearGradient.gold).frame(width: max(56, g.size.width * progress)).opacity(progress > 0 ? 1 : 0)
            }
            HStack(spacing: 8) {
                Image(systemName: progress >= 1 ? "checkmark" : "stop.fill").font(.system(size: 14, weight: .bold))
                Text(progress >= 1 ? "Walk ended" : holding ? "Keep holding…" : label).font(.system(size: 16, weight: .semibold))
            }
            .foregroundStyle(progress > 0.45 ? Color.goldInk : Color.baInk)
            .frame(maxWidth: .infinity)
            .contentTransition(.opacity)
        }
        .frame(height: 56)
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Color.gold.opacity(0.35), lineWidth: 1))
        .scaleEffect(holding ? 0.97 : 1)
        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: holding)
        .contentShape(Capsule())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in if !holding { begin() } }
            .onEnded { _ in if progress < 1 { cancel() } })
        .accessibilityElement()
        .accessibilityLabel("End walk")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { onDone() }
    }

    private func begin() {
        holding = true
        Haptics.tap()
        HapticHum.shared.start(sharpness: 0.4)
        task = Task { @MainActor in
            let t0 = Date.now
            while !Task.isCancelled {
                let p = min(1, Date.now.timeIntervalSince(t0) / seconds)
                progress = p
                HapticHum.shared.set(0.15 + 0.7 * p * p)
                if p >= 1 {
                    HapticHum.shared.stop()
                    Haptics.heavy()
                    holding = false
                    try? await Task.sleep(for: .milliseconds(250))
                    onDone()
                    return
                }
                try? await Task.sleep(for: .milliseconds(16))
            }
        }
    }

    private func cancel() {
        task?.cancel(); task = nil
        HapticHum.shared.stop()
        holding = false
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75)) { progress = 0 }
    }
}

/// A number that rolls up from zero when it first shows (the trip card's stats).
struct CountUp: View {
    let value: Double
    var format: (Double) -> String = { String(Int($0.rounded())) }
    var run = true
    var delay = 0.0
    @State private var shown = 0.0

    var body: some View {
        Text(format(shown)).contentTransition(.numericText(value: shown)).monospacedDigit()
            .task {
                guard run else { shown = value; return }
                try? await Task.sleep(for: .seconds(delay))
                let steps = 24
                for i in 1...steps {
                    let t = Double(i) / Double(steps)
                    withAnimation(.snappy(duration: 0.08)) { shown = value * (1 - pow(1 - t, 3)) }
                    try? await Task.sleep(for: .milliseconds(38))
                }
                shown = value
            }
    }
}

/// The walk, everywhere in the app, above the tab bar (like Now Playing in Music): live dot, time, species, and a
/// camera button. Tap to open the walk.
struct WalkAccessory: View {
    @Environment(AppModel.self) private var app
    private var tracker: WalkTracker { .shared }

    var body: some View {
        if let w = tracker.walk {
            HStack(spacing: 12) {
                LiveDot(size: 8).padding(.leading, 4)
                VStack(alignment: .leading, spacing: 0) {
                    Text(w.title).font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk).lineLimit(1)
                    HStack(spacing: 4) {
                        Text(timerInterval: w.start...Date.distantFuture, countsDown: false).monospacedDigit()
                        Text("·")
                        Text("\(w.species.count) species").contentTransition(.numericText())
                    }
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.baMuted)
                }
                Spacer(minLength: 0)
                Button { Haptics.tap(); app.walkPhoto() } label: {
                    Image(systemName: "camera.fill").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.goldInk)
                        .frame(width: 34, height: 34).background(LinearGradient.gold, in: Circle())
                }
                .accessibilityLabel("Identify a bird on this walk")
            }
            .padding(.horizontal, 10)
            .contentShape(Rectangle())
            .onTapGesture { Haptics.tap(); app.showWalk = true }
            .animation(.snappy, value: w.species.count)
        }
    }
}
