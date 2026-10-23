import CoreHaptics
import UIKit

/// The smooth vibration while a photo is being identified (the Capacitor app's SweepHapticsPlugin + native.js):
/// one long continuous haptic whose strength is changed ~30 times a second, so it swells and fades with the gold
/// scan line. Falls back to taps on a phone without a haptic engine.
final class HapticHum {
    static let shared = HapticHum()
    private var engine: CHHapticEngine?
    private var player: CHHapticAdvancedPatternPlayer?
    private var sent: Float = -1
    private var follow: Double = 0
    private var tick = 0
    private let supported = CHHapticEngine.capabilitiesForHardware().supportsHaptics

    func start(sharpness: Float = 0.25) {
        guard supported, player == nil, Haptics.enabled else { return }
        do {
            if engine == nil {
                let e = try CHHapticEngine()
                e.playsHapticsOnly = true
                // the system can stop or reset the engine (background, audio interruptions): rebuild on the next start
                e.stoppedHandler = { [weak self] _ in DispatchQueue.main.async { self?.player = nil } }
                e.resetHandler = { [weak self] in DispatchQueue.main.async { self?.player = nil } }
                engine = e
            }
            try engine!.start()
            let event = CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: 1.0),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
            ], relativeTime: 0, duration: 30)
            let p = try engine!.makeAdvancedPlayer(with: CHHapticPattern(events: [event], parameters: []))
            p.loopEnabled = true
            try p.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: 0, relativeTime: 0)], atTime: CHHapticTimeImmediate)
            try p.start(atTime: CHHapticTimeImmediate)
            player = p
            sent = -1; follow = 0
        } catch { player = nil }
    }

    /// Call ~every 35 ms with where the scan line is (0 at one edge, 1 at the other).
    func follow(sweep p: Double) {
        // a swell for each pass: builds as the line speeds across the middle of the photo, fades as it slows at the edge
        let target = 0.12 + 0.88 * pow(sin(Double.pi * p), 1.6)
        follow += (target - follow) * 0.6
        tick += 1
        guard let player else {
            if !supported || !Haptics.enabled { return }
            // no smooth vibration: taps, closer together when stronger
            let every = follow > 0.7 ? 2 : follow > 0.4 ? 3 : 5
            if tick % every == 0 { UIImpactFeedbackGenerator(style: follow > 0.7 ? .medium : .light).impactOccurred() }
            return
        }
        let v = Float((max(0, min(1, follow)) * 50).rounded() / 50)   // only send real changes
        guard v != sent else { return }
        sent = v
        do { try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: v, relativeTime: 0)], atTime: CHHapticTimeImmediate) }
        catch { self.player = nil; start() }   // engine stopped: restart
    }

    /// Set the strength directly (0...1): recording follows the bird's loudness this way.
    func set(_ intensity: Double) {
        guard let player else { return }
        let v = Float((max(0, min(1, intensity)) * 50).rounded() / 50)
        guard v != sent else { return }
        sent = v
        do { try player.sendParameters([CHHapticDynamicParameter(parameterID: .hapticIntensityControl, value: v, relativeTime: 0)], atTime: CHHapticTimeImmediate) }
        catch { self.player = nil; start() }
    }

    func stop() {
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
    }
}

/// The scan line's motion (app.css .sweep): 1.5 s per pass, cubic-bezier(.6, 0, .4, 1), down then back up.
enum Sweep {
    static let pass = 1.5

    /// 0...1: the line's position at time t (seconds since the scan started).
    static func position(_ t: Double) -> Double {
        let n = Int(t / pass), f = (t - Double(n) * pass) / pass
        let eased = bezier(f, 0.6, 0, 0.4, 1)
        return n % 2 == 0 ? eased : 1 - eased
    }

    /// CSS cubic-bezier timing: solve x(s) = f for s, return y(s).
    private static func bezier(_ f: Double, _ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Double {
        func coord(_ s: Double, _ a: Double, _ b: Double) -> Double { 3 * (1 - s) * (1 - s) * s * a + 3 * (1 - s) * s * s * b + s * s * s }
        var lo = 0.0, hi = 1.0, s = f
        for _ in 0..<30 { s = (lo + hi) / 2; if coord(s, x1, x2) < f { lo = s } else { hi = s } }
        return coord(s, y1, y2)
    }
}
