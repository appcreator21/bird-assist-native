import SwiftUI
import UIKit

// The web app's palette (app.css :root): gold on dark green-black. Controls are gold only, never green.
extension Color {
    static let baBg = Color(hex: 0x0A0D0B)
    static let baDeep = Color(hex: 0x050706)
    static let baSurface = Color(hex: 0x141A16)
    static let baSurface2 = Color(hex: 0x1C2420)
    static let baInk = Color(hex: 0xF4EFE4)
    static let baMuted = Color(hex: 0x9AA69F)
    static let gold = Color(hex: 0xEAB54D)
    static let goldDeep = Color(hex: 0xC98F24)
    static let goldLight = Color(hex: 0xF6CF74)
    static let goldInk = Color(hex: 0x1D1400)       // text on gold
    static let low = Color(hex: 0xE58B5A)           // a doubtful confidence ring

    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

extension LinearGradient {
    static let gold = LinearGradient(colors: [.goldLight, .gold, .goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Font {
    static func serif(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { .system(size: size, weight: weight, design: .serif) }
}

/// The small gold uppercase label above titles (".eyebrow").
struct Eyebrow: View {
    let text: String
    var color: Color = .gold
    init(_ text: String, color: Color = .gold) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.8).foregroundStyle(color)
    }
}

/// Gold capsule: the one main action on a screen.
struct GoldButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(Color.goldInk)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(LinearGradient.gold, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5).blendMode(.overlay))
            .shadow(color: .gold.opacity(0.28), radius: 15, y: 8)
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Glass capsule for secondary actions.
struct GlassCapsuleStyle: ButtonStyle {
    var tint: Color = .baInk
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .semibold))
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 56)
            .glassEffect(.regular.interactive(), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.965 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// Cards and tiles shrink a little under the finger.
struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == GoldButtonStyle { static var gold: GoldButtonStyle { .init() } }
extension ButtonStyle where Self == GlassCapsuleStyle { static var glassCapsule: GlassCapsuleStyle { .init() } }
extension ButtonStyle where Self == PressableStyle { static var pressable: PressableStyle { .init() } }

/// Percent as the web app writes it: never 100, never 0.
func pctNum(_ p: Double) -> Int { p >= 0.995 ? 99 : max(1, Int((p * 100).rounded())) }
func pct(_ p: Double) -> String { p < 0.01 ? "<1%" : "\(pctNum(p))%" }

/// Taps as the Capacitor app made them (native.js): every navigator.vibrate segment became a full-strength impact,
/// light under 20 ms, medium under 60 ms, heavy above.
enum Haptics {
    static var enabled: Bool { !UserDefaults.standard.bool(forKey: "hapticsOff") }   // Settings > Haptics
    private static func impact(_ s: UIImpactFeedbackGenerator.FeedbackStyle) { if enabled { UIImpactFeedbackGenerator(style: s).impactOccurred() } }
    static func tap() { impact(.light) }
    static func soft() { impact(.medium) }
    static func firm() { impact(.medium) }
    static func heavy() { impact(.heavy) }
    static func select() { impact(.light) }
    /// buzz([20, 40, 20]): the answer is in
    static func success() { pattern([20, 40, 20]) }
    /// buzz([30, 60, 30, 60, 90]): a new bird for the life list
    static func lifer() { pattern([30, 60, 30, 60, 90]) }

    static func pattern(_ ms: [Int]) {
        guard enabled else { return }
        var at = 0
        for (i, d) in ms.enumerated() {
            if i % 2 == 0 && d > 0 {
                let style: UIImpactFeedbackGenerator.FeedbackStyle = d >= 60 ? .heavy : d >= 20 ? .medium : .light
                DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(at)) { UIImpactFeedbackGenerator(style: style).impactOccurred() }
            }
            at += d
        }
    }
}

extension UIImage {
    /// Pixels drawn upright (EXIF orientation applied) and no larger than `cap` on the long side, like the web app's crop copy.
    func uprightCapped(_ cap: CGFloat) -> UIImage {
        let k = min(1, cap / max(size.width, size.height))
        let target = CGSize(width: (size.width * k).rounded(), height: (size.height * k).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in draw(in: CGRect(origin: .zero, size: target)) }
    }
}

/// The gold "BETA" tag shown on Sound ID while the sound model is improved.
struct BetaTag: View {
    var body: some View {
        Text("BETA").font(.system(size: 10, weight: .heavy)).tracking(0.8).foregroundStyle(Color.gold)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .overlay(Capsule().strokeBorder(Color.gold, lineWidth: 1))
            .accessibilityLabel("Beta")
    }
}
