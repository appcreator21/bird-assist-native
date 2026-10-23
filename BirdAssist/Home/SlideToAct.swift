import SwiftUI

/// The home screen's slide controls (app.js slider()): drag the gold knob to the right end to act. Reaching the end
/// locks the knob there and acts at once; it springs back when `resetToken` changes (the photo options closed).
/// A tap nudges the knob to show which way to slide.
struct SlideToAct: View {
    let label: String
    let symbol: String
    var height: CGFloat = 68
    var resetToken: Int
    let action: () -> Void

    @State private var dx: CGFloat = 0
    @State private var locked = false
    @State private var pressed = false
    @State private var nudge = false
    @State private var quarter = 0

    private var knob: CGFloat { height - 12 }

    var body: some View {
        GeometryReader { geo in
            let maxX = max(1, geo.size.width - knob - 12)
            let k = min(1, dx / maxX)
            ZStack(alignment: .leading) {
                // gold light that follows the knob across
                Capsule()
                    .fill(LinearGradient(colors: [Color(hex: 0xFFE296, opacity: 0.05), Color(hex: 0xEAB54D, opacity: 0.45)], startPoint: .leading, endPoint: .trailing))
                    .frame(width: knob + 12 + dx)
                    .opacity(k)
                Text(label).font(.system(size: height > 60 ? 17 : 16, weight: .bold)).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                    .padding(.leading, knob + 8).padding(.trailing, 16)
                    .opacity(1 - k * 1.8)
                GoldKnob(symbol: symbol, size: knob, pressed: pressed || locked)
                    .offset(x: 6 + dx + (nudge ? 12 : 0))
            }
            .frame(height: height)
            .glassEffect(.regular, in: Capsule())
            .overlay(Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        if locked { return }
                        if !pressed { withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) { pressed = true } }
                        dx = min(maxX, max(0, g.translation.width))
                        let q = Int(4 * dx / maxX)            // a light tick at each quarter of the way
                        if q != quarter { quarter = q; if q > 0 && q < 4 { Haptics.select() } }
                        if dx >= maxX - 2 { complete(maxX) }
                    }
                    .onEnded { g in
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { pressed = false }
                        quarter = 0
                        if locked { if abs(g.translation.width) < 6 { action() }; return }  // still across: a tap brings the options back
                        if dx >= maxX * 0.8 { return complete(maxX) }
                        if dx < 6 && abs(g.translation.width) < 6 {
                            Haptics.tap()
                            withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { nudge = true }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { withAnimation(.spring(response: 0.35, dampingFraction: 0.55)) { nudge = false } }
                        }
                        withAnimation(.spring(response: 0.45, dampingFraction: 0.75)) { dx = 0 }
                    }
            )
            .onChange(of: resetToken) { _, _ in
                guard locked else { return }
                locked = false
                withAnimation(.spring(response: 0.5, dampingFraction: 0.78)) { dx = 0 }
            }
        }
        .frame(height: height)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { action() }
    }

    private func complete(_ maxX: CGFloat) {
        guard !locked else { return }
        locked = true
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) { dx = maxX }
        Haptics.firm()
        action()
    }
}

/// The knob: gold-tinted Liquid Glass with a white, layered SF Symbol, so it sits in the glass slider like the rest of the app.
struct GoldKnob: View {
    let symbol: String
    let size: CGFloat
    var pressed = false

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.4, weight: .semibold))
            .foregroundStyle(Color.goldInk)
            .frame(width: size, height: size)
            .glassEffect(.regular.tint(Color.gold.opacity(0.85)).interactive(), in: Circle())
            .scaleEffect(pressed ? 1.06 : 1)
    }
}
