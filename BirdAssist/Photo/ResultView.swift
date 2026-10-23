import SwiftUI
import SwiftData

/// The answer (app.js renderResult): the best match large with its confidence, "That's my bird", then the other four.
struct ResultView: View {
    @Bindable var session: ScanSession
    let onClose: () -> Void
    let onAgain: () -> Void
    let onSpecies: (Species) -> Void
    let onConfirm: (String) -> (title: String, detail: String, milestone: Bool)?
    var onPro: (Pro.Reason) -> Void = { _ in }

    @Environment(AppModel.self) private var app
    @Query private var life: [LifeEntry]
    private var sound: Bool { session.kind == .sound }
    private var player: Player { Player.shared }
    @State private var compare = false
    @State private var shownPct = 0
    @State private var lifer: (title: String, detail: String, milestone: Bool)?
    @State private var locked: String?          // the free list is full: this bird is waiting to be saved
    @State private var nudge = false

    private var ranked: [(guess: Guess, sp: Species)] { session.guesses.compactMap { g in Catalog.shared[g.slug].map { (g, $0) } } }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button { Haptics.tap(); onClose() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: Circle())
                    .accessibilityLabel("Close")
                Spacer()
                HStack(spacing: 6) {
                    Text(sound ? "Sound ID" : "Photo ID").font(.system(size: 17, weight: .semibold))
                    if sound { BetaTag() }
                }
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16).padding(.top, 18)

            if let first = ranked.first {
                if first.guess.prob < BirdModels.noBirdBelow && !session.showAnyway && session.record?.logged == nil {
                    noBird(first.guess)
                } else {
                    answer(first)
                }
            }
        }
    }

    // MARK: below the floor: usually no bird, or the wrong one

    private func noBird(_ g: Guess) -> some View {
        ScrollView {
            VStack(spacing: 14) {
                if let sq = session.square {
                    Image(uiImage: sq).resizable().scaledToFill().frame(width: 260, height: 260).clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                }
                if sound, let url = session.recordingURL { playButton(url, big: true) }
                Eyebrow("Best guess only \(pct(g.prob)) sure").padding(.top, 8)
                Text(sound ? "No bird recognised" : "No bird detected").font(.serif(28))
                Text(sound ? "Try again closer to the bird, while it is singing, with less wind and talking." : "Try again with the bird filling more of the frame, in focus and well lit.")
                    .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(.horizontal, 20)
                Button { onAgain() } label: { Label(sound ? "Listen again" : "Try another photo", systemImage: sound ? "mic.fill" : "camera.fill") }.buttonStyle(.gold).padding(.top, 10)
                Button("Show the top 5 anyway") { Haptics.tap(); session.showAnyway = true }.buttonStyle(.glassCapsule)
            }
            .padding(20).padding(.top, 20)
            .readable(560)
        }
    }

    // MARK: the match

    private func answer(_ first: (guess: Guess, sp: Species)) -> some View {
        let p = first.guess.prob, sure = p >= 0.5
        // big screens: the match card on the left, everything about it on the right; phones: one column
        return GeometryReader { g in
            if g.size.width >= 700 && g.size.width > g.size.height * 0.9 {
                HStack(alignment: .top, spacing: 26) {
                    matchCard(first.sp, p: p, sure: sure)
                        .frame(width: min(g.size.width * 0.5, max(300, (g.size.height - 40) * 0.8)))
                        .padding(.top, 12)
                    ScrollView { details(first, p: p, sure: sure).padding(.top, 12).padding(.bottom, 30) }
                        .scrollIndicators(.hidden)
                }
                .padding(.horizontal, 24)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        matchCard(first.sp, p: p, sure: sure)
                        details(first, p: p, sure: sure)
                    }
                    .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 30)
                    .readable(620)
                }
                .scrollIndicators(.hidden)
            }
        }
        // bought Pro from the locked card: save the bird straight away, with its lifer moment
        .onChange(of: Pro.shared.isPro) { _, pro in if pro, let slug = locked { locked = nil; confirm(slug) } }
        .task { await maybeNudge(p) }
    }

    /// Everything under (or beside) the match card: save it, the lifer line, the other four, scan another.
    private func details(_ first: (guess: Guess, sp: Species), p: Double, sure: Bool) -> some View {
        let logged = session.record?.logged
        return VStack(alignment: .leading, spacing: 16) {
                if !sure {
                    Text(sound ? "Not a confident match. Check the other possibilities below, or record again closer to the bird."
                         : "Not a confident match. Check the other possibilities below, or rescan with the bird filling more of the frame.")
                        .font(.system(size: 14)).foregroundStyle(Color.baMuted)
                }
                VStack(spacing: 10) {
                    if let logged, Catalog.shared[logged] != nil {
                        Label("On your life list", systemImage: "checkmark")
                            .font(.system(size: 17, weight: .bold)).foregroundStyle(Color.gold)
                            .frame(maxWidth: .infinity, minHeight: 56)
                            .overlay(Capsule().strokeBorder(Color.gold.opacity(0.5), lineWidth: 1))
                            .background(Color.gold.opacity(0.1), in: Capsule())
                    } else if locked == first.sp.slug {
                        LockedSaveCard(species: first.sp) { Haptics.tap(); onPro(.lifeList) }
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                    } else {
                        Button { confirm(first.sp.slug) } label: { Label(sure ? "That’s my bird" : "Yes, that’s it", systemImage: "checkmark") }
                            .buttonStyle(.gold)
                    }
                    Button("About this bird") { Haptics.tap(); onSpecies(first.sp) }.buttonStyle(.glassCapsule)
                }
                .animation(.spring(response: 0.4, dampingFraction: 0.8), value: locked)
                if nudge {
                    SoundNudge(onTry: {
                        nudge = false
                        if Pro.shared.canSound { onClose(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.tab = .sound } }   // free ones left: straight to the Sound tab
                        else { onPro(.sound) }
                    }, onClose: { Haptics.tap(); withAnimation { nudge = false } })
                }
                if let lifer {
                    VStack(spacing: 2) {
                        Text(lifer.title).font(.serif(20)).foregroundStyle(Color.gold)
                        Text(lifer.detail).font(.system(size: 14)).foregroundStyle(Color.baMuted)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 6)
                    .transition(.scale(scale: 0.9).combined(with: .opacity))
                }

                if ranked.count > 1 {
                    Text("Could also be").font(.serif(20)).padding(.top, 10)
                    VStack(spacing: 0) {
                        ForEach(Array(ranked.dropFirst().enumerated()), id: \.element.sp.slug) { i, t in
                            candidate(t.sp, p: t.guess.prob)
                            if i < ranked.count - 2 { Divider().overlay(Color.white.opacity(0.06)).padding(.leading, 80) }
                        }
                    }
                    .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                }

                Button { onAgain() } label: { Label(sound ? "Listen again" : "Scan another", systemImage: sound ? "mic.fill" : "camera.fill") }.buttonStyle(.glassCapsule).padding(.top, 8)
                VStack(spacing: 2) {
                    Text("Identified in \(session.ms) ms on this \(Device.name)")
                    if sound && session.tuned == nil && !session.live && session.record?.kind == "sound" && session.month == 0 {
                        Text("Not tuned to a place or month: a file's place and date aren't known")
                    }
                    if let t = tunedText { Text(t) }
                }
                .font(.system(size: 12)).foregroundStyle(Color.baMuted.opacity(0.8)).frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 4)
            }
        .animation(.spring(response: 0.4, dampingFraction: 0.75), value: lifer?.title)
        .animation(.spring(response: 0.45, dampingFraction: 0.8), value: nudge)
    }

    private func matchCard(_ sp: Species, p: Double, sure: Bool) -> some View {
        let isNew = !life.contains { $0.slug == sp.slug } && session.record?.logged == nil && p >= 0.5
        // a fixed 4:5 card: the photos fill it rather than size it
        return Color.baSurface
            .aspectRatio(4 / 5, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay { BirdImage(path: sp.img) }
            .overlay { if let sq = session.square { Image(uiImage: sq).resizable().scaledToFill().opacity(compare ? 1 : 0) } }
            .overlay(alignment: .bottomLeading) { ZStack(alignment: .bottomLeading) {
            LinearGradient(stops: [.init(color: .black.opacity(0.92), location: 0), .init(color: .black.opacity(0.35), location: 0.42), .init(color: .clear, location: 0.62)],
                           startPoint: .bottom, endPoint: .top)
            VStack(alignment: .leading, spacing: 4) {
                Eyebrow(p >= 0.8 ? "It’s a match" : sure ? "Likely match" : "Best guess")
                Text(sp.common).font(.serif(32)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                Text(sp.scientific).font(.system(size: 15)).italic().foregroundStyle(.white.opacity(0.7))
                HStack(spacing: 6) {
                    if isNew {
                        Text("New for your list").font(.system(size: 12, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 10).padding(.vertical, 4).background(LinearGradient.gold, in: Capsule())
                    }
                    if let rar = rarityText(sp) {   // how unusual the bird is where and when it was seen
                        Text(rar).font(.system(size: 12, weight: .bold)).foregroundStyle(Color.gold)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                            .overlay(Capsule().strokeBorder(Color.gold.opacity(0.8), lineWidth: 1)).background(.black.opacity(0.35), in: Capsule())
                    }
                }
                .padding(.top, 6)
            }
            .padding(20).padding(.bottom, 14)
            Text(compare ? "Your photo" : sp.credit)
                .font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .trailing).padding(.horizontal, 14).padding(.bottom, 10)
        } }
        .overlay(alignment: .topTrailing) {
            ProgressRing(progress: p, lineWidth: 4, color: sure ? .gold : .low) {
                HStack(alignment: .firstTextBaseline, spacing: 1) {
                    Text("\(shownPct)").font(.serif(24)).monospacedDigit().contentTransition(.numericText())
                    Text("%").font(.system(size: 12)).opacity(0.7)
                }
            }
            .frame(width: 76, height: 76)
            .background(.ultraThinMaterial, in: Circle())
            .padding(14)
        }
        .overlay(alignment: .topLeading) {
            if sound, let url = session.recordingURL { playButton(url, big: false).padding(14) }
            if let sq = session.square {
                Button { Haptics.tap(); withAnimation(.easeInOut(duration: 0.35)) { compare.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(uiImage: sq).resizable().scaledToFill().frame(width: 30, height: 30).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        Text(compare ? "Reference" : "Compare").font(.system(size: 13, weight: .semibold))
                    }
                    .padding(.leading, 5).padding(.trailing, 12).padding(.vertical, 5)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .padding(14)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .shadow(color: .black.opacity(0.55), radius: 40, y: 30)
        .onTapGesture { Haptics.tap(); onSpecies(sp) }
        .onDisappear { player.stop() }
        .task {
            let target = pctNum(p)
            guard session.fresh else { shownPct = target; return }
            try? await Task.sleep(for: .seconds(0.45))
            for k in 1...30 {   // count up, easing out
                let t = Double(k) / 30
                withAnimation(.linear(duration: 0.03)) { shownPct = Int((Double(target) * (1 - pow(1 - t, 3))).rounded()) }
                try? await Task.sleep(for: .seconds(0.03))
            }
            session.fresh = false
        }
    }

    private func confirm(_ slug: String) {
        if let l = onConfirm(slug) { lifer = l; nudge = false } else { locked = slug }
    }

    /// The moment a free user is happiest (a confident photo ID): mention Sound ID once, quietly. Only after a couple of
    /// photo IDs, at most every 3 days, never on a sound scan or an old one, never with a lifer or a locked save.
    private func maybeNudge(_ p: Double) async {
        let d = UserDefaults.standard, last = d.double(forKey: "lastSoundNudge")
        guard !sound, session.fresh, !Pro.shared.isPro, p >= 0.8, Pro.shared.scansEver >= 2,
              Date.now.timeIntervalSince1970 - last > 3 * 86400 else { return }
        try? await Task.sleep(for: .seconds(1.9))   // after the confidence has counted up
        guard lifer == nil, locked == nil, !Pro.shared.isPro else { return }
        d.set(Date.now.timeIntervalSince1970, forKey: "lastSoundNudge")
        nudge = true
    }

    /// Play / stop the recording this sound scan was made from.
    private func playButton(_ url: URL, big: Bool) -> some View {
        let on = player.playing == url
        return Button { Haptics.tap(); player.toggle(url) } label: {
            HStack(spacing: 7) {
                Image(systemName: on ? "pause.fill" : "play.fill").font(.system(size: big ? 22 : 13, weight: .bold))
                if !big { Text(on ? "Pause" : "Your recording").font(.system(size: 13, weight: .semibold)) }
            }
            .foregroundStyle(big ? Color.goldInk : Color.gold)
            .frame(width: big ? 84 : nil, height: big ? 84 : 36)
            .padding(.horizontal, big ? 0 : 12)
            .background { if big { Circle().fill(Color.gold) } }
            .glassEffect(big ? .identity : .regular.interactive(), in: Capsule())
        }
        .accessibilityLabel(on ? "Stop the recording" : "Play your recording")
    }

    private func rarityText(_ sp: Species) -> String? {
        switch RangeFilter.shared.rarity(lat: session.lat, lon: session.lon, month: session.month, species: Catalog.shared.index(of: sp.slug)) {
        case .uncommon: "Uncommon here"
        case .rare: "Rare here this month"
        case .unusual: "Unusual here this month"
        default: nil
        }
    }

    private var tunedText: String? {
        switch session.tuned {
        case .place: session.month > 0 ? "Tuned to birds seen in this area in \(ScanWhere.months[session.month - 1])" : "Tuned to birds seen in this area"
        case .season: session.month > 0 ? "Tuned to birds seen in \(ScanWhere.months[session.month - 1])" : nil
        case nil: nil
        }
    }

    private func candidate(_ sp: Species, p: Double) -> some View {
        Button { Haptics.tap(); onSpecies(sp) } label: {
            HStack(spacing: 14) {
                BirdImage(path: sp.thumb).frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(sp.common).font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.baInk)
                    Text(sp.scientific).font(.system(size: 13)).italic().foregroundStyle(Color.baMuted)
                    GeometryReader { g in
                        Capsule().fill(.white.opacity(0.08))
                            .overlay(alignment: .leading) { Capsule().fill(LinearGradient.gold).frame(width: max(3, g.size.width * p)) }
                    }
                    .frame(height: 4).padding(.top, 3)
                }
                Text(pct(p)).font(.system(size: 15, weight: .semibold)).monospacedDigit().foregroundStyle(Color.baInk).frame(width: 46, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
    }
}

/// Bird #11 on a full free list: the bird is right there, named, with one honest line about why it isn't saved yet.
struct LockedSaveCard: View {
    let species: Species
    let onSave: () -> Void
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 12) {
                BirdImage(path: species.thumb).frame(width: 56, height: 56).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text(species.common).font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.baInk)
                    Label("Bird #\(Pro.freeLifeList + 1) · not saved yet", systemImage: "lock.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                }
                Spacer(minLength: 0)
            }
            Text("Your free life list holds \(Pro.freeLifeList) birds. Pro saves the \(species.common) and every bird after it.")
                .font(.system(size: 14)).foregroundStyle(Color.baMuted).frame(maxWidth: .infinity, alignment: .leading)
            Button { onSave() } label: { Text(Store.shared.trialEligible ? "Save with a 7-day free trial" : "Save with Pro") }.buttonStyle(.gold)
            Text("It stays in Recent scans either way.").font(.system(size: 12)).foregroundStyle(Color.baMuted)
        }
        .padding(16)
        .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.gold.opacity(0.45), lineWidth: 1))
    }
}

/// One quiet line about Sound ID after a confident photo ID. Dismissable.
struct SoundNudge: View {
    let onTry: () -> Void
    let onClose: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "waveform").font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.gold)
            Text(Pro.shared.soundsLeft > 0 ? "Sound ID can also name birds by their song. \(Pro.shared.soundsLeft) free this month, on the Sound tab." : Store.shared.trialEligible ? "Sound ID can also name birds by their song. Free for 7 days." : "Sound ID can also name birds by their song.")
                .font(.system(size: 14)).foregroundStyle(Color.baInk).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button("Try", action: onTry).font(.system(size: 15, weight: .bold)).foregroundStyle(Color.gold)
            Button(action: onClose) { Image(systemName: "xmark").font(.system(size: 12, weight: .bold)) }.foregroundStyle(Color.baMuted)
                .accessibilityLabel("Dismiss")
        }
        .padding(14)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}
