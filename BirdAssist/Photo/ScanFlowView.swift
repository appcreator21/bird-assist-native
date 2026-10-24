import SwiftUI
import SwiftData

/// Crop -> scanning -> result, as a large sheet over the tabs: pull it down, or swipe in from the left edge, to go back.
struct ScanFlowView: View {
    @Bindable var session: ScanSession
    @Environment(AppModel.self) private var app
    @Environment(\.modelContext) private var ctx
    @Environment(\.dismiss) private var dismiss
    @State private var species: Species?
    @State private var confetti = 0
    @State private var pro: Pro.Reason?

    static let steps = ["Locating the bird", "Measuring bill shape", "Reading plumage colors", "Checking wing and tail pattern", "Comparing against 829 species"]
    static let soundSteps = ["Cleaning up the recording", "Reading pitch and rhythm", "Picking out each phrase", "Checking who sings here this month", "Comparing against 488 voices"]
    static let stepTime = 0.68

    var body: some View {
        Group {
            switch session.phase {
            case .quick:
                QuickView(image: session.image).task { await quickIdentify() }
            case .crop:
                CropView(session: session, onClose: { dismiss() }, onIdentify: identify)
                    .transition(.opacity)
            case .scanning:
                ScanningView(photo: session.square, wave: session.kind == .sound ? session.wave : nil,
                             steps: session.kind == .sound ? Self.soundSteps : Self.steps, stepTime: Self.stepTime)
                    .transition(.opacity)
                    .task { if session.kind == .sound && session.guesses.isEmpty && session.error == nil { identifySound() } }
            case .failed:
                failed
            case .result:
                ResultView(session: session, onClose: { dismiss() }, onAgain: scanAnother, onSpecies: { species = $0 }, onConfirm: confirm, onPro: { pro = $0 })
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.baBg)
        .overlay { ConfettiView(trigger: confetti).allowsHitTesting(false).ignoresSafeArea() }
        .overlay(alignment: .leading) {   // swipe in from the left edge = back, as in any iOS app
            Color.clear.frame(width: 22).contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 12).onEnded { g in
                    if g.translation.width > 70 && abs(g.translation.height) < 120 && session.phase != .scanning { Haptics.tap(); dismiss() }
                })
        }
        .animation(.easeInOut(duration: 0.3), value: session.phase)
        .interactiveDismissDisabled(session.phase == .scanning)
        .presentationDetents([.large])
        .presentationSizing(.page)   // iPad and Mac: a big sheet, room for the photo and its answer side by side
        .presentationDragIndicator(.visible)
        .presentationBackground(Color.baBg)
        .sheet(item: $species) { SpeciesSheet(species: $0) }
        .sheet(item: $pro) { reason in
            ProView(reason: reason) { if reason == .scans { identify() } }   // unlocked: carry on with the scan
        }
    }

    private func identify() {
        guard Pro.shared.canScan else { Haptics.tap(); pro = .scans; return }   // today's free photo IDs are used
        let square = session.croppedSquare()
        session.square = square
        session.phase = .scanning
        Task {
            let started = Date.now
            do {
                let r = try await BirdModels.shared.identify(square.cgImage!)
                // the location + season filter (range.js), from the photo's or phone's place and month, or the person's choice
                let ctx = session.where_.context
                let tunedProbs = RangeFilter.shared.apply(r.probs, month: ctx.month, lat: ctx.lat, lon: ctx.lon)
                session.tuned = tunedProbs.tuned
                session.month = ctx.month
                session.lat = ctx.lat.map { ($0 * 10).rounded() / 10 }   // ~10 km, kept on this phone only
                session.lon = ctx.lon.map { ($0 * 10).rounded() / 10 }
                let top = tunedProbs.probs.enumerated().sorted { $0.element > $1.element }.prefix(5)
                session.guesses = top.map { Guess(slug: Catalog.shared.species[$0.offset].slug, prob: $0.element) }
                session.ms = r.ms
            } catch {
                session.error = "Couldn't run the bird model on this \(Device.name). (\(error.localizedDescription))"
            }
            // let the scan play out; an instant answer feels like a guess
            let wait = Double(Self.steps.count) * Self.stepTime + 0.45 - Date.now.timeIntervalSince(started)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if session.error != nil { HapticHum.shared.stop(); session.phase = .failed; return }
            if (session.guesses.first?.prob ?? 0) >= BirdModels.noBirdBelow { Pro.shared.countScan() }   // only scans that find a bird count
            let record = ScanRecord(kind: "photo", photo: square.jpegData(compressionQuality: 0.85), guesses: session.guesses, ms: session.ms,
                                    month: session.month, lat: session.lat, lon: session.lon, tuned: session.tuned?.rawValue)
            LifeList.save(record, in: ctx)
            session.record = record
            HapticHum.shared.stop()
            Haptics.success()
            session.phase = .result
        }
    }

    /// Live Lens: the full-resolution photo, the full bird finder (with close-ups), the crop screen's framing and the
    /// location filter, so the answer is exactly what crop + Identify would give, without the screens in between.
    private func quickIdentify() async {
        guard Pro.shared.canScan else { session.phase = .crop; pro = .scans; return }
        guard let cg = session.image.cgImage else { session.phase = .crop; return }
        guard let bird = await BirdModels.shared.findBird(in: cg) else { session.phase = .crop; session.hint = .none; return }   // no bird found: frame it by hand
        session.bird = bird
        let side = min(min(session.w, session.h), max(max(bird.w, bird.h) * ScanSession.birdMargin, min(session.w, session.h) / ScanSession.maxZoom))
        let x = min(max(0, bird.cx - side / 2), session.w - side), y = min(max(0, bird.cy - side / 2), session.h - side)
        guard let part = cg.cropping(to: CGRect(x: x, y: y, width: side, height: side).integral) else { session.phase = .crop; return }
        let square = UIImage(cgImage: BirdModels.resized(part, to: 448))
        session.square = square
        do {
            let r = try await BirdModels.shared.identify(square.cgImage!)
            let ctx = session.where_.context
            let tuned = RangeFilter.shared.apply(r.probs, month: ctx.month, lat: ctx.lat, lon: ctx.lon)
            session.tuned = tuned.tuned; session.month = ctx.month
            session.lat = ctx.lat.map { ($0 * 10).rounded() / 10 }; session.lon = ctx.lon.map { ($0 * 10).rounded() / 10 }
            session.guesses = tuned.probs.enumerated().sorted { $0.element > $1.element }.prefix(5).map { Guess(slug: Catalog.shared.species[$0.offset].slug, prob: $0.element) }
            session.ms = r.ms
        } catch { session.error = "Couldn't run the bird model on this \(Device.name)."; session.phase = .failed; return }
        if (session.guesses.first?.prob ?? 0) >= BirdModels.noBirdBelow { Pro.shared.countScan() }
        let record = ScanRecord(kind: "photo", photo: square.jpegData(compressionQuality: 0.85), guesses: session.guesses, ms: session.ms,
                                month: session.month, lat: session.lat, lon: session.lon, tuned: session.tuned?.rawValue)
        LifeList.save(record, in: ctx)
        session.record = record
        Haptics.success()
        session.phase = .result
    }

    private func identifySound() {
        Task {
            let started = Date.now
            // a live recording is made here and now; a file's place and month are unknown, so month 0 keeps the filter
            // out unless the person chose them (app.js finishSound)
            let w = session.where_
            let month = w.month == 0 ? 0 : w.month ?? (session.live ? Calendar.current.component(.month, from: .now) : 0)
            let here: Location.Coords? = switch w.mode {
            case .pick: w.picked.map { Location.Coords(lat: $0.lat, lon: $0.lon) }
            case .none: nil
            case .auto: session.live ? Location.shared.here : nil
            }
            do {
                let r = try await SoundID.shared.identify(session.pcm, month: month, lat: here?.lat, lon: here?.lon)
                session.guesses = r.guesses; session.ms = r.ms; session.tuned = r.tuned
                session.month = month
                session.lat = here.map { ($0.lat * 10).rounded() / 10 }; session.lon = here.map { ($0.lon * 10).rounded() / 10 }
            } catch {
                session.error = "Couldn't identify that recording on this \(Device.name). (\(error.localizedDescription))"
            }
            let wait = Double(Self.soundSteps.count) * Self.stepTime + 0.45 - Date.now.timeIntervalSince(started)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            if session.error != nil { HapticHum.shared.stop(); session.phase = .failed; return }
            if (session.guesses.first?.prob ?? 0) >= BirdModels.noBirdBelow { Pro.shared.countSound() }   // only recordings that find a bird count
            let record = ScanRecord(kind: "sound", photo: nil, guesses: session.guesses, ms: session.ms,
                                    month: session.month, lat: session.lat, lon: session.lon, tuned: session.tuned?.rawValue)
            AudioIO.save(session.pcm, id: record.id)   // so it can be played from Recent scans another day
            LifeList.save(record, in: ctx)
            AudioIO.prune(keeping: ((try? ctx.fetch(FetchDescriptor<ScanRecord>())) ?? []).filter { $0.kind == "sound" }.map(\.id))
            session.record = record
            session.recordingURL = AudioIO.url(for: record.id)
            HapticHum.shared.stop()
            Haptics.success()
            session.phase = .result
        }
    }

    /// "That's my bird": onto the life list. Returns what the lifer line should say.
    private func confirm(_ slug: String) -> (title: String, detail: String, milestone: Bool)? {
        guard let isNew = LifeList.log(slug, in: ctx) else { Haptics.tap(); return nil }   // free list full: the result shows the locked card
        session.record?.logged = slug
        try? ctx.save()
        let n = LifeList.count((try? ctx.fetch(FetchDescriptor<LifeEntry>())) ?? [])
        let milestone = isNew && LifeList.milestones.contains(n) && n > 1
        if isNew {
            confetti += 1
            Haptics.lifer()
            if milestone { DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { confetti += 1 } }  // a second burst for a round number
        } else { Haptics.firm() }
        let times = (try? ctx.fetch(FetchDescriptor<LifeEntry>(predicate: #Predicate { $0.slug == slug })).first?.count) ?? 1
        // on a walk: the bird joins it too, with the photo the model saw and where the phone is now
        let walk = WalkTracker.shared.add(slug: slug, kind: session.kind == .sound ? "sound" : "photo",
                                          prob: session.guesses.first { $0.slug == slug }?.prob ?? 0, lifer: isNew,
                                          photo: session.kind == .sound ? nil : session.square?.jpegData(compressionQuality: 0.8))
        // and onto the map: the walk pins its own birds; otherwise where the photo was taken, or where the phone is now
        if walk != nil { SightingsMap.syncWalks(ctx) } else {
            let sound = session.kind == .sound
            SightingsMap.pinScan(slug: slug, kind: sound ? "sound" : "photo",
                                 photo: sound ? nil : session.square?.jpegData(compressionQuality: 0.8), photoData: session.data,
                                 photoCoords: sound ? nil : session.where_.photoCoords,
                                 live: session.fresh && (sound ? session.live : session.data == nil),   // just recorded, or just taken with the camera
                                 scanID: session.record?.id, in: ctx)
        }
        let nth = walk.flatMap { n in let f = NumberFormatter(); f.numberStyle = .ordinal; return f.string(from: n as NSNumber) }
        let onWalk = nth.map { " · \($0) species on your walk" } ?? ""
        if milestone { return ("Milestone: \(n) birds", "Next goal: \(LifeList.next(after: n)) birds" + onWalk + ".", true) }
        if isNew { return ("New lifer: bird #\(n)", (Catalog.shared.dailyBird()?.slug == slug ? "Today’s bird, found. Added to your life list" : "Added to your life list") + onWalk, false) }
        if let nth { return ("Added to your walk", "\(nth) species on this walk · seen \(times) times in all", false) }
        return ("Sighting logged", "You’ve now seen it \(times) times", false)
    }

    private func scanAnother() {
        dismiss()
        if app.returnToWalk { return }   // from a walk: back to the walk, its buttons are right there
        if session.kind == .sound { app.tab = .sound; return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { app.askForPhoto() }
    }

    private var failed: some View {
        VStack(spacing: 18) {
            if let sq = session.square { Image(uiImage: sq).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous)).padding(.horizontal, 40) }
            Text(session.error ?? "").font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center).padding(.horizontal, 30)
            Button("Try again") { session.error = nil; if session.kind == .sound { session.phase = .scanning } else { identify() } }.buttonStyle(.gold)
            Button("Back home") { dismiss() }.buttonStyle(.glassCapsule)
        }
        .padding(20)
    }
}

/// Live Lens's moment between the shutter and the answer (a fraction of a second on the Neural Engine).
struct QuickView: View {
    let image: UIImage
    var body: some View {
        ZStack {
            Color.black
            Image(uiImage: image).resizable().scaledToFit().opacity(0.55)
            ProgressView().controlSize(.large).tint(.gold)
        }
        .ignoresSafeArea()
    }
}

/// The scan screen: the photo under a gold sweep that the phone hums along with, and the checklist ticking off.
struct ScanningView: View {
    let photo: UIImage?
    var wave: [Double]? = nil
    let steps: [String]
    let stepTime: Double
    @State private var step = 0
    @State private var started = Date.now

    var body: some View {
        GeometryReader { outer in
            // big screens, wider than tall: the photo on the left, the checklist beside it
            if outer.size.width >= 700 && outer.size.width > outer.size.height * 0.9 {
                VStack(spacing: 0) {
                    title
                    HStack(alignment: .center, spacing: 40) {
                        photoSweep.frame(width: min(outer.size.width * 0.5, outer.size.height - 140))
                        VStack(alignment: .leading, spacing: 0) {
                            progress.padding(.trailing, 40)
                            checklist
                        }
                        .frame(maxWidth: 380, alignment: .leading)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 30).padding(.bottom, 30)
                }
            } else {
                VStack(spacing: 0) {
                    title
                    photoSweep
                        .padding(.horizontal, 44).padding(.top, 20)
                        .frame(maxWidth: min(560, max(200, outer.size.height - 330)))   // short screens (the Duo folded) keep room for the list
                    progress.padding(.horizontal, 70).padding(.top, 26).frame(maxWidth: 560)
                    checklist
                    Spacer()
                }
                .frame(maxWidth: .infinity)
            }
        }
        .task {   // the checklist
            started = .now
            while step < steps.count - 1 {
                try? await Task.sleep(for: .seconds(stepTime))
                step += 1
            }
        }
        .task {   // the hum, every 35 ms from the same clock as the sweep
            HapticHum.shared.start()
            while !Task.isCancelled {
                HapticHum.shared.follow(sweep: Sweep.position(Date.now.timeIntervalSince(started)))
                try? await Task.sleep(for: .milliseconds(35))
            }
        }
        .onDisappear { HapticHum.shared.stop() }
    }

    private var title: some View {
        Text(wave != nil ? "Listening" : "Identifying").font(.system(size: 17, weight: .semibold)).frame(height: 44).padding(.top, 14)
    }

    private var photoSweep: some View {
        GeometryReader { g in
            let side = g.size.width
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSince(started)
                let p = Sweep.position(t)
                let lock = (sin(t / 1.2 * .pi - .pi / 2) + 1) / 2   // the brackets close in and open (app.css "lock")
                Color.black
                    .overlay { if let photo { Image(uiImage: photo).resizable().scaledToFill() } }
                    .overlay {   // a recording: its own loudness, from start to end, where the photo would be
                        if let wave {
                            RadialGradient(colors: [.gold.opacity(0.16), .clear], center: .center, startRadius: 0, endRadius: side * 0.6)
                            WaveBars(heights: wave, phase: t).frame(width: side * 0.82, height: side * 0.5)
                        }
                    }
                    .overlay(alignment: .top) {
                        // the band: 45% of the photo tall, its bright lower edge travelling from the top to the bottom
                        LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .gold.opacity(0.22), location: 0.8),
                                               .init(color: Color(hex: 0xFFE296, opacity: 0.95), location: 1)], startPoint: .top, endPoint: .bottom)
                            .frame(height: side * 0.45)
                            .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: 0xFFF3CF)).frame(height: 2).shadow(color: .gold.opacity(0.9), radius: 12, y: 4) }
                            .offset(y: -side * 0.45 + p * side * 1.45)
                            .blendMode(.screen)
                    }
                    .overlay {
                        Brackets(inset: 14 + 20 * lock, arm: 28).stroke(Color.gold.opacity(0.6 + 0.4 * lock), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    .frame(width: side, height: side)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .gold.opacity(0.12 + 0.12 * sin(t * 2)), radius: 45)
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private var progress: some View {
        Capsule().fill(.white.opacity(0.08)).frame(height: 4)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(LinearGradient.gold).frame(width: g.size.width * min(1, Double(step + 1) / Double(steps.count)) * 0.92) }
            }
            .animation(.easeInOut(duration: stepTime), value: step)
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(steps.enumerated()), id: \.offset) { k, t in
                HStack(spacing: 12) {
                    ZStack {
                        Circle().stroke(.white.opacity(k <= step ? 0 : 0.18), lineWidth: 1.5)
                        if k < step { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.gold) }
                        else if k == step { ProgressView().controlSize(.small).tint(.gold) }
                    }
                    .frame(width: 22, height: 22)
                    Text(t).font(.system(size: 16, weight: k == step ? .semibold : .regular))
                        .foregroundStyle(k == step ? Color.baInk : k < step ? Color.baMuted : Color.white.opacity(0.28))
                }
            }
        }
        .padding(.top, 24)
        .animation(.easeInOut(duration: 0.3), value: step)
    }
}
