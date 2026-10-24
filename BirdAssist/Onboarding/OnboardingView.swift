import SwiftUI

/// First launch: a walkthrough that shows the app doing its thing, one step at a time, with the same haptics the
/// real screens use. Each page plays its demo, then "Continue" takes you on. Ends with the offer to download every
/// bird photo for offline use, then location, then Home. (The bird map has its own page, after walks.)
struct OnboardingView: View {
    let onDone: () -> Void
    @State private var page: Int = {
        #if DEBUG
        if let p = ProcessInfo.processInfo.environment["BA_ONBOARDPAGE"].flatMap(Int.init) { return p }   // jump to a page (Simulator)
        #endif
        return 0
    }()
    @State private var ready = false        // the demo on this page has played: Continue appears

    private let pages = 10
    private let demos = 8     // pages 0-7 play a demo and share the dots, Skip and Continue

    var body: some View {
        ZStack {
            Color.baBg.ignoresSafeArea()
            Group {
                switch page {
                case 0: WelcomePage(ready: $ready)
                case 1: PhotoDemoPage(ready: $ready)
                case 2: SoundDemoPage(ready: $ready)
                case 3: LifeListDemoPage(ready: $ready)
                case 4: StreakDemoPage(ready: $ready)
                case 5: PhotoScanDemoPage(ready: $ready)
                case 6: WalkDemoPage(ready: $ready)
                case 7: MapDemoPage(ready: $ready)
                case 8: OfflinePhotosPage(onNext: next)
                default: LocationPage(onDone: finish)
                }
            }
            .id(page)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))

            if page < demos {
                VStack {
                    HStack {
                        dots
                        Spacer()
                        Button("Skip") { Haptics.tap(); withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { page = demos } }
                            .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baMuted)
                    }
                    .padding(.horizontal, 24).padding(.top, 12)
                    Spacer()
                    Button { next() } label: { Text("Continue") }
                        .buttonStyle(.gold)
                        .keyboardShortcut(.defaultAction)
                        .frame(maxWidth: 480)   // a thumb's width on iPad and Mac too
                        .padding(.horizontal, 24).padding(.bottom, 20)
                        .opacity(ready ? 1 : 0)
                        .offset(y: ready ? 0 : 20)
                        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: ready)
                        .allowsHitTesting(ready)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(0..<demos, id: \.self) { i in
                Capsule().fill(i == page ? Color.gold : Color.white.opacity(0.18))
                    .frame(width: i == page ? 20 : 7, height: 7)
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.8), value: page)
    }

    private func next() {
        Haptics.firm()
        ready = false
        withAnimation(.spring(response: 0.5, dampingFraction: 0.85)) { page += 1 }
    }

    private func finish() {
        Haptics.lifer()
        onDone()
    }
}

// MARK: shared bits

/// Title and line under the demo, the same on every page.
private struct Caption: View {
    let eyebrow: String
    let title: String
    let text: String
    var beta = false
    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) { Eyebrow(eyebrow); if beta { BetaTag() } }
            Text(title).font(.serif(32)).multilineTextAlignment(.center).foregroundStyle(Color.baInk)
            Text(text).font(.system(size: 16)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(.horizontal, 12)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: 560)
    }
}

/// Runs a sequence of timed steps once, on appear.
private func play(_ steps: [(Double, () -> Void)]) async {
    for (wait, step) in steps {
        try? await Task.sleep(for: .seconds(wait))
        if Task.isCancelled { return }
        await MainActor.run { step() }
    }
}

// MARK: 1. welcome

private struct WelcomePage: View {
    @Binding var ready: Bool
    @State private var logo = false
    @State private var title = false
    @State private var drift = false

    var body: some View {
        ZStack {
            GeometryReader { g in
                if let sp = Catalog.shared["cardinalis_cardinalis"] {
                    BirdImage(path: sp.img).frame(width: g.size.width, height: g.size.height).clipped()
                        .scaleEffect(drift ? 1.08 : 1)
                }
            }
            .ignoresSafeArea()
            .animation(.easeInOut(duration: 12), value: drift)
            LinearGradient(stops: [.init(color: .baBg.opacity(0.3), location: 0), .init(color: .clear, location: 0.3),
                                   .init(color: .baBg.opacity(0.85), location: 0.62), .init(color: .baBg, location: 0.85)],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            VStack(spacing: 16) {
                Spacer()
                BirdLogo().frame(width: 92, height: 92)
                    .scaleEffect(logo ? 1 : 0.4).opacity(logo ? 1 : 0)
                    .rotationEffect(.degrees(logo ? 0 : -25))
                VStack(spacing: 10) {
                    Text("Bird Assist").font(.serif(42)).foregroundStyle(Color.baInk)
                    Text("Name any bird in the United States from a photo or its song. Right on your \(Device.name), even offline.")
                        .font(.system(size: 17)).foregroundStyle(Color.baInk.opacity(0.8)).multilineTextAlignment(.center).padding(.horizontal, 30)
                }
                .opacity(title ? 1 : 0).offset(y: title ? 0 : 16)
                Spacer().frame(height: 120)
            }
        }
        .onAppear { drift = true }
        .task {
            await play([
                (0.3, { withAnimation(.spring(response: 0.6, dampingFraction: 0.6)) { logo = true }; Haptics.heavy() }),
                (0.5, { withAnimation(.easeOut(duration: 0.6)) { title = true }; Haptics.soft() }),
                (0.6, { ready = true }),
            ])
        }
    }
}

// MARK: 2. photo ID

private struct PhotoDemoPage: View {
    @Binding var ready: Bool
    @State private var shown = false
    @State private var found = false        // brackets around the two tiny birds
    @State private var zoomed = false       // ...then the photo zooms in on them
    @State private var scanning = false
    @State private var started = Date.now
    @State private var step = -1
    @State private var result = false
    @State private var pct = 0
    private let sp = Catalog.shared["cepphus_columba"]!   // Pigeon Guillemot
    private let photo = Catalog.shared.image("onboarding/guillemots.jpg")
    private let steps = ScanFlowView.steps   // the real scanner's five steps
    // where the birds are in the photo (fractions of its width and height), and how far to zoom
    private let bird = UnitPoint(x: 0.416, y: 0.452)
    private let zoom: CGFloat = 6.5
    private let w: CGFloat = 300, h: CGFloat = 200

    var body: some View {
        VStack(spacing: 22) {
            Spacer().frame(height: 50)
            ZStack {
                TimelineView(.animation(paused: !scanning)) { tl in
                    let p = Sweep.position(tl.date.timeIntervalSince(started))
                    Color.baSurface
                        .overlay {
                            if let photo {
                                Image(uiImage: photo).resizable().scaledToFill().frame(width: w, height: h)
                                    .scaleEffect(zoomed ? zoom : 1, anchor: bird)
                            }
                        }
                        .overlay(alignment: .top) {
                            if scanning {
                                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .gold.opacity(0.25), location: 0.8),
                                                       .init(color: Color(hex: 0xFFE296, opacity: 0.95), location: 1)], startPoint: .top, endPoint: .bottom)
                                    .frame(height: 90).offset(y: -90 + p * (h + 90)).blendMode(.screen)
                            }
                        }
                        .overlay {
                            // small around the birds first, then opening out to the frame as the photo zooms
                            let box = zoomed ? CGSize(width: w - 40, height: h - 40) : CGSize(width: 64, height: 40)
                            Brackets(inset: 0, arm: zoomed ? 28 : 12).stroke(Color.gold, style: StrokeStyle(lineWidth: zoomed ? 3 : 2.5, lineCap: .round))
                                .frame(width: box.width, height: box.height)
                                .position(x: zoomed ? w / 2 : bird.x * w, y: zoomed ? h / 2 : bird.y * h)
                                .opacity(found ? 1 : 0).scaleEffect(found ? 1 : 1.6, anchor: bird)
                        }
                }
                .frame(width: w, height: h)
                .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                .shadow(color: .gold.opacity(scanning ? 0.3 : 0.1), radius: 40)
                .scaleEffect(shown ? 1 : 0.85).opacity(shown ? 1 : 0)
                .scaleEffect(result ? 0.92 : 1).offset(y: result ? -40 : 0)

                if result {
                    resultCard.offset(y: 95).transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(height: 330)
            .padding(.bottom, 40)

            ZStack {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, t in
                        HStack(spacing: 10) {
                            Image(systemName: i < step ? "checkmark.circle.fill" : "circle").foregroundStyle(i < step ? Color.gold : Color.white.opacity(0.2))
                            Text(t).font(.system(size: 15, weight: i == step ? .semibold : .regular)).foregroundStyle(i <= step ? Color.baInk : Color.white.opacity(0.3))
                        }
                    }
                }
                .opacity(step >= 0 && !result ? 1 : 0)
                Caption(eyebrow: "Photo ID", title: "Even far-off, blurry birds.", text: "Bird Assist finds the bird in an everyday photo, zooms in and names it, even when it’s tiny, blurry or pixelated.")
                    .opacity(result ? 1 : 0)
            }
            .animation(.easeInOut(duration: 0.3), value: step)
            .animation(.easeInOut(duration: 0.4), value: result)
            Spacer()
        }
        .task {
            await play([
                (0.3, { withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { shown = true }; Haptics.soft() }),
                // "Locating the bird": the brackets snap onto the two tiny birds
                (0.8, { step = 0; withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { found = true }; Haptics.pattern([15, 70, 25]) }),
            ])
            // the zoom: a hum that swells as the photo closes in, then a firm lock-on
            try? await Task.sleep(for: .milliseconds(700))
            withAnimation(.timingCurve(0.6, 0, 0.25, 1, duration: 1.3)) { zoomed = true }
            HapticHum.shared.start(sharpness: 0.55)
            let z0 = Date.now
            while Date.now.timeIntervalSince(z0) < 1.3 {
                let t = Date.now.timeIntervalSince(z0) / 1.3
                HapticHum.shared.set(0.12 + 0.8 * pow(t, 1.8))
                try? await Task.sleep(for: .milliseconds(25))
            }
            HapticHum.shared.stop()
            Haptics.heavy()
            // the scan: the sweep and its hum, the remaining four steps ticking off at the real scanner's pace
            try? await Task.sleep(for: .milliseconds(350))
            started = .now; scanning = true; step = 1; HapticHum.shared.start()
            let hum = Task { while !Task.isCancelled { HapticHum.shared.follow(sweep: Sweep.position(Date.now.timeIntervalSince(started))); try? await Task.sleep(for: .milliseconds(35)) } }
            for k in 2...steps.count {
                try? await Task.sleep(for: .seconds(ScanFlowView.stepTime))
                step = k; Haptics.select()
            }
            hum.cancel(); HapticHum.shared.stop()
            await play([(0.3, { scanning = false; Haptics.success(); withAnimation(.spring(response: 0.55, dampingFraction: 0.75)) { result = true } })])
            for k in 1...20 { try? await Task.sleep(for: .milliseconds(30)); pct = Int((89 * (1 - pow(1 - Double(k) / 20, 3))).rounded()) }
            await play([(0.4, { ready = true })])
        }
        .onDisappear { HapticHum.shared.stop() }
    }

    private var resultCard: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Eyebrow("It’s a match")
                Text(sp.common).font(.serif(22)).foregroundStyle(Color.baInk)
                Text(sp.scientific).font(.system(size: 13)).italic().foregroundStyle(Color.baMuted)
            }
            Spacer()
            ProgressRing(progress: Double(pct) / 100, lineWidth: 4) {
                Text("\(pct)%").font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
            }
            .frame(width: 58, height: 58)
        }
        .padding(16).frame(width: 300)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

// MARK: 3. sound ID

private struct SoundDemoPage: View {
    @Binding var ready: Bool
    @State private var listening = false
    @State private var bars = [Double](repeating: 6, count: 31)
    @State private var result = false
    @State private var micIn = false
    private let sp = Catalog.shared["melospiza_melodia"]!

    var body: some View {
        VStack(spacing: 26) {
            Spacer().frame(height: 60)
            ZStack {
                Circle().fill(Color.gold.opacity(listening ? 0.18 : 0)).frame(width: 240, height: 240).scaleEffect(listening ? 1.1 : 0.8)
                    .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: listening)
                Image(systemName: listening ? "waveform" : "mic.fill").font(.system(size: 40, weight: .semibold)).foregroundStyle(Color.goldInk)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 110, height: 110).background(Circle().fill(Color.gold))
                    .scaleEffect(micIn ? 1 : 0.5).opacity(micIn ? 1 : 0)
            }
            .frame(height: 240)
            WaveBars(heights: bars, phase: nil, live: true).frame(height: 70).padding(.horizontal, 40)
                .opacity(listening || result ? 1 : 0.3)
            ZStack {
                if result {
                    HStack(spacing: 14) {
                        BirdImage(path: sp.thumb).frame(width: 60, height: 60).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        VStack(alignment: .leading, spacing: 2) {
                            Eyebrow("Singing now")
                            Text(sp.common).font(.serif(22)).foregroundStyle(Color.baInk)
                        }
                        Spacer()
                    }
                    .padding(14).frame(width: 300)
                    .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }
            }
            .frame(height: 90)
            Caption(eyebrow: "Sound ID", title: "Hear one? Name it.", text: "Record a song or a call and see which bird it is, from 488 species.", beta: true)
                .opacity(result ? 1 : 0)
            Spacer()
        }
        .task {
            await play([(0.3, { withAnimation(.spring(response: 0.5, dampingFraction: 0.6)) { micIn = true }; Haptics.firm() }),
                        (0.6, { listening = true; HapticHum.shared.start() })])
            var follow = 0.0
            for t in 0..<75 {   // a song: two phrases of rising notes
                let phrase = t % 25 < 18 ? abs(sin(Double(t) * 0.9)) * (0.5 + Double(t % 25) / 36) : 0.05
                let h = 6 + 94 * min(1, phrase)
                bars.append(h); bars.removeFirst()
                follow += (0.1 + 0.9 * phrase - follow) * 0.35
                HapticHum.shared.set(follow)
                try? await Task.sleep(for: .milliseconds(45))
            }
            HapticHum.shared.stop()
            await play([(0.2, { listening = false; Haptics.success(); withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { result = true } }),
                        (0.6, { ready = true })])
        }
        .onDisappear { HapticHum.shared.stop() }
    }
}

// MARK: 4. life list

private struct LifeListDemoPage: View {
    @Binding var ready: Bool
    @State private var count = 0
    @State private var confetti = 0
    private let birds = ["cardinalis_cardinalis", "cyanocitta_cristata", "turdus_migratorius", "spinus_tristis", "sialia_sialis",
                         "poecile_atricapillus", "baeolophus_bicolor", "zenaida_macroura", "setophaga_coronata"]

    var body: some View {
        VStack(spacing: 22) {
            Spacer().frame(height: 50)
            HStack(spacing: 14) {
                ProgressRing(progress: Double(count) / 10, lineWidth: 7) {
                    Text("\(count)").font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                }
                .frame(width: 84, height: 84)
                VStack(alignment: .leading, spacing: 2) {
                    Text(count == 0 ? "Your life list" : "\(count) bird\(count == 1 ? "" : "s") on your list").font(.serif(22)).contentTransition(.numericText())
                    Text(count >= 10 ? "Milestone: 10 birds" : "\(10 - count) more to reach 10").font(.system(size: 14, weight: count >= 10 ? .semibold : .regular))
                        .foregroundStyle(count >= 10 ? Color.gold : Color.baMuted)
                }
                Spacer()
            }
            .padding(.horizontal, 28)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(birds.enumerated()), id: \.offset) { i, slug in
                    Color.baSurface.aspectRatio(1, contentMode: .fit)
                        .overlay { if let sp = Catalog.shared[slug] { BirdImage(path: sp.thumb) } }
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(alignment: .topTrailing) { CheckBadge(size: 20).padding(5).opacity(i < count ? 1 : 0) }
                        .scaleEffect(i < count ? 1 : 0.6).opacity(i < count ? 1 : 0)
                        .rotation3DEffect(.degrees(i < count ? 0 : 70), axis: (x: 0, y: 1, z: 0))
                }
            }
            .padding(.horizontal, 52)
            Caption(eyebrow: "Life list", title: "Every bird you find, kept.", text: "Confirm a match and it goes on your life list, with milestones along the way.")
                .opacity(ready ? 1 : 0)
            Spacer()
        }
        .overlay { ConfettiView(trigger: confetti).allowsHitTesting(false).ignoresSafeArea() }
        .task {
            try? await Task.sleep(for: .seconds(0.4))
            for i in 1...birds.count {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { count = i }
                Haptics.tap()
                try? await Task.sleep(for: .seconds(max(0.12, 0.32 - Double(i) * 0.025)))
            }
            try? await Task.sleep(for: .seconds(0.3))
            withAnimation(.spring(response: 0.45, dampingFraction: 0.65)) { count = 10 }
            confetti += 1; Haptics.lifer()
            await play([(0.6, { withAnimation { ready = true } })])
        }
    }
}

// MARK: 5. streak + challenge

private struct StreakDemoPage: View {
    @Binding var ready: Bool
    @State private var days = 0
    @State private var flame = false
    @State private var challenge = false
    private let sp = Catalog.shared["pandion_haliaetus"]!

    var body: some View {
        VStack(spacing: 24) {
            Spacer().frame(height: 50)
            VStack(spacing: 2) {   // the sun comes up over the horizon, then the count
                Image(systemName: "sun.horizon.fill").font(.system(size: 64, weight: .semibold)).foregroundStyle(LinearGradient.gold)
                    .shadow(color: .gold.opacity(0.6), radius: flame ? 26 : 0)
                    .offset(y: flame ? 0 : 18).scaleEffect(flame ? 1 : 0.6).opacity(flame ? 1 : 0)
                Text("\(days) day\(days == 1 ? "" : "s")").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk)
                    .contentTransition(.numericText()).opacity(flame ? 1 : 0)
            }
            .frame(height: 130)
            HStack(spacing: 10) {
                ForEach(0..<7, id: \.self) { i in
                    ZStack {
                        Circle().fill(i < days ? AnyShapeStyle(LinearGradient.gold) : AnyShapeStyle(Color.white.opacity(0.08)))
                        if i < days { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Color.goldInk) }
                    }
                    .frame(width: 34, height: 34)
                    .scaleEffect(i == days - 1 ? 1.15 : 1)
                }
            }
            HStack(spacing: 12) {
                BirdImage(path: sp.thumb).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Eyebrow("Today’s challenge")
                    Text(sp.common).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.baInk)
                }
                Spacer()
            }
            .padding(14).frame(width: 300)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(challenge ? 1 : 0.9).opacity(challenge ? 1 : 0)
            Caption(eyebrow: "Every day", title: "Keep your streak alive.", text: "Log a bird each day, chase the daily challenge bird, and see what’s around you this month.")
                .opacity(ready ? 1 : 0)
            Spacer()
        }
        .task {
            await play([(0.3, { withAnimation(.spring(response: 0.55, dampingFraction: 0.55)) { flame = true }; Haptics.heavy() })])
            for d in 1...7 {
                try? await Task.sleep(for: .seconds(0.22))
                withAnimation(.spring(response: 0.3, dampingFraction: 0.6)) { days = d }
                Haptics.pattern(d == 7 ? [30, 60, 90] : [15])
            }
            await play([(0.4, { withAnimation(.spring(response: 0.5, dampingFraction: 0.75)) { challenge = true }; Haptics.soft() }),
                        (0.5, { withAnimation { ready = true } })])
        }
    }
}

// MARK: 6. birds in your photos

private struct PhotoScanDemoPage: View {
    @Binding var ready: Bool
    @State private var found = 0
    @State private var progress = 0.0
    private let birds = ["haliaeetus_leucocephalus", "archilochus_colubris", "cardinalis_cardinalis", "cyanocitta_cristata", "spinus_tristis", "dryobates_pubescens"]

    var body: some View {
        VStack(spacing: 24) {
            Spacer().frame(height: 50)
            ProgressRing(progress: progress, lineWidth: 8) {
                VStack(spacing: 0) {
                    Text("\(found)").font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit().contentTransition(.numericText())
                    Text("species found").font(.system(size: 12)).foregroundStyle(Color.baMuted)
                }
            }
            .frame(width: 170, height: 170)
            HStack(spacing: -18) {
                ForEach(Array(birds.prefix(found).enumerated()), id: \.offset) { i, slug in
                    if let sp = Catalog.shared[slug] {
                        BirdImage(path: sp.thumb).frame(width: 66, height: 66).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.baBg, lineWidth: 3))
                            .rotationEffect(.degrees(Double(i % 3 - 1) * 6))
                            .transition(.scale(scale: 0.4).combined(with: .opacity))
                    }
                }
            }
            .frame(height: 80)
            .animation(.spring(response: 0.4, dampingFraction: 0.6), value: found)
            Caption(eyebrow: "Your photos", title: "Birds you’ve already seen.", text: "Bird Assist can look through the photos on your \(Device.name) and build your life list from them.")
                .opacity(ready ? 1 : 0)
            Spacer()
        }
        .task {
            try? await Task.sleep(for: .seconds(0.3))
            for i in 1...birds.count {
                withAnimation(.easeInOut(duration: 0.35)) { progress = Double(i) / Double(birds.count) }
                try? await Task.sleep(for: .seconds(0.35))
                withAnimation(.spring(response: 0.4, dampingFraction: 0.6)) { found = i }
                Haptics.select()
            }
            await play([(0.2, { Haptics.success() }), (0.4, { withAnimation { ready = true } })])
        }
    }
}

// MARK: 7. bird walks

private struct WalkDemoPage: View {
    @Binding var ready: Bool
    @State private var stats = false
    private let birds = ["pica_hudsonia", "spinus_tristis", "bombycilla_cedrorum", "buteo_jamaicensis"].compactMap { Catalog.shared[$0] }

    var body: some View {
        VStack(spacing: 22) {
            Spacer().frame(height: 40)
            WalkPreviewArt(birds: birds).frame(height: 230).padding(.horizontal, 24)
            HStack(spacing: 10) {
                stat("bird.fill", 4, "species") { String(Int($0.rounded())) }
                stat("clock.fill", 52, "min") { String(Int($0.rounded())) }
                stat("figure.walk", 1.8, "miles") { String(format: "%.1f", $0) }
            }
            .padding(.horizontal, 24)
            .opacity(stats ? 1 : 0).offset(y: stats ? 0 : 12)
            Caption(eyebrow: "Bird walks", title: "Every bird on one walk.", text: "Start a walk and every bird you identify is saved together, with your route and a trip card at the end.")
                .opacity(ready ? 1 : 0)
            Spacer()
        }
        .task {
            await play([(2.3, { withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { stats = true }; Haptics.soft() }),
                        (1.1, { Haptics.success() }),
                        (0.3, { withAnimation { ready = true } })])
        }
    }

    private func stat(_ symbol: String, _ value: Double, _ label: String, format: @escaping (Double) -> String) -> some View {
        VStack(spacing: 2) {
            Image(systemName: symbol).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
            if stats {
                CountUp(value: value, format: format, delay: 0.1).font(.system(size: 26, weight: .bold, design: .rounded)).foregroundStyle(Color.baInk)
            } else { Text("0").font(.system(size: 26, weight: .bold, design: .rounded)) }
            Text(label.uppercased()).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(Color.baMuted)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 12)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: 8. your bird map

/// Pins land on a map of where you are (or a sample park), the clear search bar types "Blue" and only the blue birds
/// stay, then the map goes off as a file: the Map tab in a few seconds.
private struct MapDemoPage: View {
    @Binding var ready: Bool
    @AppStorage("ba_map_intro") private var mapIntroSeen = false   // seen here: the Map tab skips its own intro
    @State private var shown = 0
    @State private var typed = ""
    @State private var share = false
    private let birds: [(Species, CGPoint)] = [
        ("cardinalis_cardinalis", CGPoint(x: 0.22, y: 0.62)), ("cyanocitta_cristata", CGPoint(x: 0.44, y: 0.42)),
        ("turdus_migratorius", CGPoint(x: 0.68, y: 0.7)), ("sialia_sialis", CGPoint(x: 0.8, y: 0.38)),
        ("haliaeetus_leucocephalus", CGPoint(x: 0.3, y: 0.86)),
    ].compactMap { slug, at in Catalog.shared[slug].map { ($0, at) } }

    var body: some View {
        VStack(spacing: 22) {
            Spacer().frame(height: 40)
            GeometryReader { g in
                ZStack(alignment: .top) {
                    RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.baSurface)
                    AreaMap(center: AreaMap.here(), meters: 2400)
                    Color.black.opacity(0.22)
                    ForEach(Array(birds.enumerated()), id: \.offset) { i, b in
                        let match = typed.isEmpty || b.0.common.localizedStandardContains(typed)
                        VStack(spacing: -1) {
                            ZStack {
                                Circle().fill(LinearGradient.gold)
                                BirdImage(path: b.0.thumb).frame(width: 40, height: 40).clipShape(Circle())
                            }
                            .frame(width: 46, height: 46)
                            PinPoint().fill(Color.goldDeep).frame(width: 12, height: 8)
                        }
                        .shadow(color: .black.opacity(0.5), radius: 6, y: 3)
                        .scaleEffect(shown > i ? (match ? (typed.isEmpty ? 1 : 1.15) : 0.8) : 0.3, anchor: .bottom)
                        .opacity(shown > i ? (match ? 1 : 0.22) : 0)
                        .offset(y: shown > i ? 0 : -40)
                        .position(x: b.1.x * g.size.width, y: b.1.y * g.size.height - 27)
                        .animation(.spring(response: 0.42, dampingFraction: 0.55), value: shown)
                        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: typed)
                    }
                    // the clear glass search bar, typing on its own
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk.opacity(0.75))
                        Text(typed.isEmpty ? "Search birds you’ve seen" : typed)
                            .font(.system(size: 15)).foregroundStyle(typed.isEmpty ? Color.baInk.opacity(0.6) : Color.baInk)
                        if !typed.isEmpty { Capsule().fill(Color.gold).frame(width: 2, height: 18) }
                        Spacer()
                    }
                    .padding(.horizontal, 14).frame(height: 42)
                    .glassEffect(.clear.tint(.black.opacity(0.22)), in: Capsule())
                    .padding(12)
                    // the map leaving as a file
                    if share {
                        HStack(spacing: 10) {
                            Image(systemName: "map.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.goldInk)
                                .frame(width: 32, height: 32).background(LinearGradient.gold, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Bird Assist Map.birdmap").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.baInk)
                                Text("Opens on any device or account").font(.system(size: 11)).foregroundStyle(Color.baMuted)
                            }
                            Spacer()
                            Image(systemName: "square.and.arrow.up").font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold)
                        }
                        .padding(10)
                        .glassEffect(.regular.tint(.black.opacity(0.3)), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .padding(12)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            }
            .frame(height: 300)
            .padding(.horizontal, 24)
            .frame(maxWidth: 520)
            Caption(eyebrow: "Your map", title: "Every bird, right where you saw it.",
                    text: "Your sightings pin themselves to a map of your own. Search the birds you’ve seen, add one anywhere, and take your map to a new device as a file. It stays on your \(Device.name).")
                .opacity(ready ? 1 : 0)
            Spacer()
        }
        .task {
            mapIntroSeen = true
            try? await Task.sleep(for: .seconds(0.4))
            for i in 1...birds.count {
                shown = i; Haptics.tap()
                try? await Task.sleep(for: .milliseconds(300))
            }
            try? await Task.sleep(for: .milliseconds(450))
            for word in ["B", "Bl", "Blu", "Blue"] {
                typed = word; Haptics.select()
                try? await Task.sleep(for: .milliseconds(170))
            }
            Haptics.success()
            await play([(0.8, { withAnimation(.spring(response: 0.5, dampingFraction: 0.8)) { share = true }; Haptics.soft() }),
                        (0.5, { withAnimation { ready = true } })])
        }
    }
}

// MARK: 9. every photo, offline

/// The offer to download all 4,637 More looks photos. Rows of birds drift past while a "no signal" mark shows the
/// point: the app already identifies birds offline, and with the photos every bird's page does too. Download starts
/// here and carries on in the background; "Not now" leaves it for Settings.
private struct OfflinePhotosPage: View {
    let onNext: () -> Void
    @State private var shown = false
    @State private var offline = false
    private var pack: PhotoPack { PhotoPack.shared }
    private let rows: [[Species]] = {
        let birds = Catalog.shared.byCommonness.prefix(60).filter { !$0.slug.hasPrefix("anas_platyrhynchos") }
        return (0..<3).map { r in stride(from: r, to: birds.count, by: 3).map { birds[$0] } }
    }()

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 24)
            ZStack(alignment: .bottom) {
                VStack(spacing: 10) {
                    ForEach(0..<rows.count, id: \.self) { r in
                        Drift(birds: rows[r], speed: r == 1 ? -16 : 12 + Double(r) * 3)
                    }
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                             .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
                .opacity(shown ? 1 : 0).scaleEffect(shown ? 1 : 0.94)

                signal.offset(y: 22)
            }
            .frame(height: 330)
            .padding(.bottom, 44)

            Caption(eyebrow: "Offline", title: "Every bird, even with no signal.",
                    text: "Photo ID and Sound ID already work offline. Download all \(PhotoPack.photoCount.formatted()) photos of \(PhotoPack.birdCount) birds, with males, females and juveniles, and every bird’s page works offline too.")
            Spacer(minLength: 16)
            actions
                .frame(maxWidth: 480)
                .padding(.horizontal, 24).padding(.bottom, 20)
        }
        .animation(.spring(response: 0.45, dampingFraction: 0.85), value: pack.state)
        .task {
            withAnimation(.spring(response: 0.7, dampingFraction: 0.8)) { shown = true }
            Haptics.soft()
            try? await Task.sleep(for: .seconds(1.4))
            withAnimation(.spring(response: 0.5, dampingFraction: 0.7)) { offline = true }
            Haptics.pattern([15, 60, 15])
        }
    }

    /// Wi-Fi bars that drop to "No signal", while the photos keep showing.
    private var signal: some View {
        HStack(spacing: 8) {
            Image(systemName: offline ? "airplane" : "wifi")
                .contentTransition(.symbolEffect(.replace))
                .font(.system(size: 14, weight: .bold)).foregroundStyle(Color.gold)
            Text(offline ? "No signal. Still all here." : "Online")
                .contentTransition(.opacity)
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk)
        }
        .padding(.horizontal, 16).padding(.vertical, 10)
        .glassEffect(.regular, in: Capsule())
        .opacity(shown ? 1 : 0)
    }

    @ViewBuilder private var actions: some View {
        VStack(spacing: 12) {
            switch pack.state {
            case .notDownloaded:
                Button { Haptics.firm(); pack.download() } label: { Label("Download photos · \(pack.sizeText)", systemImage: "arrow.down.circle.fill") }
                    .buttonStyle(.gold).keyboardShortcut(.defaultAction)
                Button("Not now") { Haptics.tap(); onNext() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baMuted)
                    .frame(minHeight: 30)
                Text("Free. Best on Wi-Fi. You can also do this later in Settings.").font(.system(size: 12)).foregroundStyle(Color.baMuted)
            case .downloading(let p):
                VStack(spacing: 8) {
                    HStack {
                        Text("Downloading photos").font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.baInk)
                        Spacer()
                        Text("\(Int(p * 100))%").font(.system(size: 14, weight: .semibold, design: .rounded)).foregroundStyle(Color.gold)
                            .monospacedDigit().contentTransition(.numericText())
                    }
                    PackProgressBar(progress: p)
                }
                .padding(.horizontal, 6).padding(.bottom, 4)
                Button { Haptics.firm(); onNext() } label: { Text("Continue") }.buttonStyle(.gold).keyboardShortcut(.defaultAction)
                Text("It keeps downloading while you use the app.").font(.system(size: 12)).foregroundStyle(Color.baMuted)
            case .downloaded:
                Label("Every photo is on your \(Device.name)", systemImage: "checkmark.circle.fill")
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.gold).padding(.bottom, 4)
                Button { Haptics.firm(); onNext() } label: { Text("Continue") }.buttonStyle(.gold).keyboardShortcut(.defaultAction)
            case .failed(let why):
                Text(why).font(.system(size: 14)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
                Button { Haptics.firm(); pack.download() } label: { Text("Try again") }.buttonStyle(.gold)
                Button("Not now") { Haptics.tap(); onNext() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baMuted)
            }
        }
        .onChange(of: pack.isDownloaded) { _, done in if done { Haptics.success() } }
    }
}

/// One row of bird photos sliding slowly sideways, forever (the row is drawn twice so it loops without a seam).
private struct Drift: View {
    let birds: [Species]
    let speed: Double            // points a second; negative goes right
    private let tile: CGFloat = 100, gap: CGFloat = 10
    @State private var start = Date.now

    var body: some View {
        let width = CGFloat(birds.count) * (tile + gap)
        // drawn in an overlay so the long row never widens the page
        Color.clear.frame(maxWidth: .infinity).frame(height: tile).overlay(alignment: .leading) {
          TimelineView(.animation) { tl in
            let moved = CGFloat(tl.date.timeIntervalSince(start) * abs(speed)).truncatingRemainder(dividingBy: width)
            HStack(spacing: gap) {
                ForEach(0..<birds.count * 2, id: \.self) { i in
                    let sp = birds[i % birds.count]
                    Color.baSurface
                        .overlay { if let img = Catalog.shared.image(sp.img, maxPixels: 300) { Image(uiImage: img).resizable().scaledToFill() } }
                        .frame(width: tile, height: tile)
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .fixedSize()
            .offset(x: speed > 0 ? -moved : moved - width)
          }
        }
        .clipped()
    }
}

// MARK: 10. location, then in

private struct LocationPage: View {
    let onDone: () -> Void
    @State private var shown = false
    @State private var asking = false

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            ZStack {
                ForEach(0..<3, id: \.self) { i in
                    Circle().stroke(Color.gold.opacity(0.35), lineWidth: 1.5).frame(width: 120 + CGFloat(i) * 70, height: 120 + CGFloat(i) * 70)
                        .scaleEffect(shown ? 1 : 0.6).opacity(shown ? 1 - Double(i) * 0.3 : 0)
                        .animation(.easeOut(duration: 0.8).delay(Double(i) * 0.12), value: shown)
                }
                Image(systemName: "location.fill").font(.system(size: 40, weight: .semibold)).foregroundStyle(Color.goldInk)
                    .frame(width: 96, height: 96).background(Circle().fill(Color.gold))
                    .scaleEffect(shown ? 1 : 0.5)
            }
            .frame(height: 280)
            Caption(eyebrow: "Near you", title: "See the birds around you.", text: "Your location sharpens IDs, lists what’s being seen near you this month, and pins each bird on your map. It never leaves your \(Device.name).")
            Spacer()
            VStack(spacing: 12) {
                Button {
                    Haptics.firm(); asking = true
                    Location.shared.turnOn { _ in onDone() }
                } label: { Text("Use my location") }.buttonStyle(.gold).disabled(asking)
                    .keyboardShortcut(.defaultAction).frame(maxWidth: 480)
                Button("Not now") { Haptics.tap(); onDone() }.font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baMuted)
            }
            .padding(.horizontal, 24).padding(.bottom, 20)
        }
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.65)) { shown = true }; Haptics.soft() }
    }
}
