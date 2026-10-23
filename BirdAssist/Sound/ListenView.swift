import SwiftUI
import UniformTypeIdentifiers

/// Sound ID (index.html #listen): tap the microphone, record 3-15 s, and the scan screen takes over. Or upload a
/// recording you already have. Free accounts get the Pro screen instead (SoundTabView).
struct ListenView: View {
    @Environment(AppModel.self) private var app
    @State private var recorder = Recorder()
    @State private var where_ = ScanWhere(live: true)
    @State private var showWhere = false
    @State private var importing = false
    @State private var note: (title: String, detail: String)?
    @State private var tick: Task<Void, Never>?
    @State private var pro: Pro.Reason?
    @State private var sideRail = false        // the tab bar is a rail at the side (the folded iPhone Duo), not along the bottom
    @State private var short = false           // under ~700 pt tall: tighter spacing so it all fits
    @State private var big = false             // iPad and Mac: everything a size up, so the screen isn't a small island

    private static let bars = 37
    private static func idleBar(_ i: Int) -> Double { (18 + 82 * abs(sin(Double(i) * 1.7) * sin(Double(i) * 0.17 + 0.2))).rounded() }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: short ? 8 : 20)
            HStack(spacing: 8) {
                Eyebrow("Identify by sound")
                if !Pro.shared.canSound {
                    Text("PRO").font(.system(size: 10, weight: .heavy)).tracking(0.8).foregroundStyle(Color.goldInk)
                        .padding(.horizontal, 6).padding(.vertical, 2).background(Color.gold, in: Capsule())
                }
            }
            HStack(alignment: .center, spacing: 8) {
                Text("Sound ID").font(.serif(big ? 48 : 36))
                BetaTag()
            }
            .padding(.top, 6)
            Text("Record a song or a call to see which bird it is.")
                .font(.system(size: 16)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(.top, 8).padding(.horizontal, 40)
            if !Pro.shared.isPro {
                let left = Pro.shared.soundsLeft
                Button { Haptics.tap(); pro = .sound } label: {
                    Text(left > 0 ? "\(left) of \(Pro.freeSoundsPerMonth) free Sound IDs left this month" : "This month’s free Sound IDs are used")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                }
                .padding(.top, 8)
            }

            WaveBars(heights: recorder.recording ? recorder.history : (0..<Self.bars).map(Self.idleBar), phase: nil, live: recorder.recording)
                .frame(height: short ? 80 : big ? 170 : 110).frame(maxWidth: big ? 640 : 560).padding(.horizontal, 34).padding(.top, short ? 18 : 34)

            Button {
                Haptics.firm()
                guard Pro.shared.canSound || recorder.recording else { pro = .sound; return }
                recorder.recording ? stop() : start()
            } label: {
                Image(systemName: recorder.recording ? "stop.fill" : "mic.fill")
                    .font(.system(size: big ? 44 : 34, weight: .semibold))
                    .foregroundStyle(Color.goldInk)
                    .frame(width: big ? 136 : 104, height: big ? 136 : 104)
                    .background(Circle().fill(Color.gold))
                    .shadow(color: .gold.opacity(recorder.recording ? 0.6 : 0.3), radius: recorder.recording ? 26 : 16)
                    .scaleEffect(recorder.recording ? 1.06 : 1)
                    .animation(.spring(response: 0.35, dampingFraction: 0.6), value: recorder.recording)
            }
            .accessibilityLabel(recorder.recording ? "Stop and identify" : "Start listening")
            .keyboardShortcut(.space, modifiers: [])   // iPad keyboard and Mac: space to start and stop
            .padding(.top, short ? 18 : 30)

            Group {
                if let note {
                    VStack(spacing: 4) {
                        Text(note.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                        Text(note.detail).font(.system(size: 14)).foregroundStyle(Color.baMuted)
                    }
                } else if recorder.recording {
                    Text("Listening… 0:\(String(format: "%02d", Int(recorder.seconds)))  ·  tap to identify")
                        .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk).monospacedDigit()
                } else {
                    Text("Tap the microphone to listen").font(.system(size: 15)).foregroundStyle(Color.baMuted)
                }
            }
            .multilineTextAlignment(.center).padding(.horizontal, 30).frame(minHeight: 50).padding(.top, short ? 10 : 18)

            Spacer(minLength: short ? 8 : 20)
            WherePill(where_: where_) { showWhere = true }
            Button("Upload a recording instead") { Haptics.tap(); if Pro.shared.canSound { importing = true } else { pro = .sound } }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold).padding(.top, 14)
                .disabled(recorder.recording)
            Spacer(minLength: sideRail ? 24 : 110)   // clear of a bottom tab bar
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: [Bool].self) {
            [$0.safeAreaInsets.trailing > 40 || $0.safeAreaInsets.leading > 40, $0.size.height < 700, $0.size.width >= Wide.two && $0.size.height >= 820]
        } action: { v in
            sideRail = v[0]; short = v[1]; big = v[2]
        }
        .background(Color.baBg)
        .sheet(isPresented: $showWhere) { WhereSheet(where_: where_) }
        .sheet(item: $pro) { ProView(reason: $0) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.audio]) { result in
            guard case .success(let url) = result else { return }
            let ok = url.startAccessingSecurityScopedResource()
            defer { if ok { url.stopAccessingSecurityScopedResource() } }
            do {
                let pcm = try AudioIO.decode(url, maxSeconds: SoundID.uploadMax)
                guard Double(pcm.count) >= SoundID.listenMin * SoundID.sr else {
                    note = ("Too short", "That recording is under \(Int(SoundID.listenMin)) seconds. Use a longer one, or tap the microphone to record."); return
                }
                note = nil
                app.scan = ScanSession(sound: pcm, where_: where_, live: false)
            } catch {
                note = ("Can’t read that", "That file isn’t audio this \(Device.name) can open. Try an m4a, mp3 or wav file.")
            }
        }
        .onDisappear { if recorder.recording { _ = recorder.stop() }; tick?.cancel(); HapticHum.shared.stop() }   // leaving drops a recording
        .onChange(of: app.scan == nil) { _, closed in if closed { where_ = ScanWhere(live: true) } }   // fresh after each scan
    }

    private func start() {
        note = nil
        Recorder.permission { ok in
            guard ok else {
                note = ("Microphone is off for Bird Assist", "Turn it on in Settings to identify birds by sound.")
                return
            }
            do {
                try recorder.start()
                Location.shared.refresh()
                SoundID.shared.warmUp()   // start the model while the bird sings
                HapticHum.shared.start(sharpness: 0.25)
                tick = Task {
                    var follow = 0.0
                    while !Task.isCancelled && recorder.recording {
                        // the hum follows the bird: a faint one in silence so you can tell it's listening (native.js)
                        let h = recorder.history.last ?? 6
                        let target = 0.1 + 0.9 * pow(max(0, min(1, (h - 8) / 70)), 0.8)
                        follow += (target - follow) * 0.35
                        HapticHum.shared.set(follow)
                        if recorder.seconds >= SoundID.listenMax { stop(); break }
                        try? await Task.sleep(for: .milliseconds(35))
                    }
                }
            } catch {
                note = ("Something went wrong", "Couldn’t start recording. Tap the microphone to try again.")
            }
        }
    }

    private func stop() {
        tick?.cancel()
        HapticHum.shared.stop()
        let seconds = recorder.seconds
        let pcm = recorder.stop()
        guard seconds >= SoundID.listenMin else {
            note = ("Too short", "Record at least \(Int(SoundID.listenMin)) seconds."); return
        }
        app.scan = ScanSession(sound: pcm, where_: where_, live: true)
    }
}

/// Bars of a waveform (the web app's .wave): gold, rounded, centred. With `phase`, they ripple gently (the scan screen).
struct WaveBars: View {
    let heights: [Double]            // 6...100 each
    var phase: Double?
    var live = false

    var body: some View {
        GeometryReader { g in
            let n = max(1, heights.count), gap = 3.0, w = max(2, (g.size.width - gap * Double(n - 1)) / Double(n))
            HStack(alignment: .center, spacing: gap) {
                ForEach(Array(heights.enumerated()), id: \.offset) { i, h in
                    let ripple = phase.map { 0.75 + 0.25 * sin($0 * 4 - Double(i) * 0.5) } ?? 1
                    Capsule()
                        .fill(LinearGradient(colors: [Color(hex: 0xFFE296), .gold, .goldDeep], startPoint: .top, endPoint: .bottom))
                        .frame(width: min(w, 6), height: max(4, g.size.height * h / 100 * ripple))
                        .opacity(live || phase != nil ? 0.95 : 0.55)
                }
            }
            .frame(width: g.size.width, height: g.size.height)
            .animation(live ? .linear(duration: 0.05) : nil, value: heights)
        }
    }
}
