import SwiftUI

/// "Frame your bird": the bird finder frames it straight away; drag and pinch to adjust.
struct CropView: View {
    @Bindable var session: ScanSession
    let onClose: () -> Void
    let onIdentify: () -> Void

    @State private var dragBase: CGPoint?
    @State private var showWhere = false
    @State private var pinchBase: CGFloat?

    var body: some View {
        GeometryReader { g in
            // big screens, wider than tall: the photo on the left, the controls beside it
            if g.size.width >= 700 && g.size.width > g.size.height * 0.9 {
                VStack(spacing: 0) {
                    topBar
                    HStack(alignment: .center, spacing: 32) {
                        stageBox(min(g.size.width * 0.56, g.size.height - 110))
                        VStack(spacing: 18) {
                            hint
                            WherePill(where_: session.where_) { showWhere = true }
                            freeLeft
                            zoom
                            identifyButton.padding(.top, 12)
                        }
                        .frame(maxWidth: 380)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
                .padding(.top, 18)
            } else {
                VStack(spacing: 18) {
                    topBar
                    // as wide as the screen on a phone; capped on a big screen, and smaller on a short one (the Duo folded)
                    stageBox(min(g.size.width - 32, 760, max(220, g.size.height - 360)))
                    hint
                    WherePill(where_: session.where_) { showWhere = true }
                    freeLeft
                    zoom.frame(maxWidth: 560)
                    Spacer(minLength: 0)
                    identifyButton.padding(.horizontal, 20).padding(.bottom, 8).frame(maxWidth: 640)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 18)
            }
        }
        .task { await autoFrame() }
        .sheet(isPresented: $showWhere) { WhereSheet(where_: session.where_) }
    }

    private var topBar: some View {
        HStack {
            Button { Haptics.tap(); onClose() } label: { Image(systemName: "xmark").font(.system(size: 17, weight: .semibold)).frame(width: 44, height: 44) }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Cancel")
                .keyboardShortcut(.cancelAction)
            Spacer()
            Text("Frame your bird").font(.system(size: 17, weight: .semibold))
            Spacer()
            Color.clear.frame(width: 44, height: 44)
        }
        .padding(.horizontal, 16)
    }

    /// The square, at `side` points; the crop keeps what it showed when the side changes (rotating, resizing).
    private func stageBox(_ side: CGFloat) -> some View {
        stage(side)
            .frame(width: side, height: side)
            .onAppear { session.layout(side) }
            .onChange(of: side) { _, s in session.layout(s) }
    }

    private var hint: some View {
        Button {
            guard session.hint == .moved else { return }
            Haptics.tap()
            session.touched = false
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { session.frameBird() }
            session.hint = .framed
        } label: {
            HStack(spacing: 8) {
                if session.hint == .finding { ProgressView().controlSize(.small).tint(.gold) }
                Text(session.hint.rawValue)
            }
            .font(.system(size: 14, weight: session.hint == .moved ? .semibold : .regular))
            .foregroundStyle(session.hint == .moved ? Color.gold : Color.baMuted)
            .multilineTextAlignment(.center)
        }
        .disabled(session.hint != .moved)
        .padding(.horizontal, 30)
    }

    @ViewBuilder private var freeLeft: some View {
        if !Pro.shared.isPro {
            let left = Pro.shared.scansLeft
            Text(left == 0 ? "Today’s free photo IDs are used" : "\(left) free photo ID\(left == 1 ? "" : "s") left today")
                .font(.system(size: 12)).foregroundStyle(Color.baMuted)
        }
    }

    private var zoom: some View {
        Slider(value: Binding(get: { zoomValue }, set: { v in
            cropTouched()
            session.zoom(by: session.minScale * pow(ScanSession.maxZoom, v) / session.s, at: CGPoint(x: session.stage / 2, y: session.stage / 2))
        }), in: 0...1) {
            Text("Zoom")
        } minimumValueLabel: { Image(systemName: "minus.magnifyingglass").foregroundStyle(Color.baMuted) }
          maximumValueLabel: { Image(systemName: "plus.magnifyingglass").foregroundStyle(Color.baMuted) }
        .tint(.gold)
        .padding(.horizontal, 28)
    }

    private var identifyButton: some View {
        Button { Haptics.firm(); onIdentify() } label: { Text("Identify") }
            .buttonStyle(.gold)
            .keyboardShortcut(.defaultAction)   // Return, on an iPad keyboard or a Mac
    }

    private var zoomValue: Double {
        guard session.s > 0, session.minScale > 0 else { return 0 }
        return Double(log(session.s / session.minScale) / log(ScanSession.maxZoom))
    }

    private func stage(_ S: CGFloat) -> some View {
        // the photo is larger than the frame, so it hangs off a fixed S x S square instead of sizing it
        Color.black
            .frame(width: S, height: S)
            .overlay(alignment: .topLeading) {
                Image(uiImage: session.image)
                    .resizable()
                    .frame(width: session.w * session.s, height: session.h * session.s)
                    .offset(x: session.x, y: session.y)
            }
            .overlay { Thirds().stroke(.white.opacity(0.22), lineWidth: 0.5) }
            .overlay { Brackets().stroke(Color.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round)) }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0).onChanged { g in
            if dragBase == nil { dragBase = CGPoint(x: session.x, y: session.y); cropTouched() }
            session.x = dragBase!.x + g.translation.width
            session.y = dragBase!.y + g.translation.height
            session.clamp()
        }.onEnded { _ in dragBase = nil })
        .simultaneousGesture(MagnifyGesture().onChanged { g in
            if pinchBase == nil { pinchBase = 1; cropTouched() }
            session.zoom(by: g.magnification / pinchBase!, at: g.startLocation)
            pinchBase = g.magnification
        }.onEnded { _ in pinchBase = nil })
    }

    private func cropTouched() {
        session.touched = true
        if session.bird != nil && session.hint == .framed { session.hint = .moved }
    }

    private func autoFrame() async {
        guard session.bird == nil, session.hint == .finding, let cg = session.image.cgImage else { return }
        let found = await BirdModels.shared.findBird(in: cg)
        session.bird = found
        if found != nil && !session.touched {
            Haptics.soft()
            withAnimation(.timingCurve(0.2, 0.8, 0.2, 1, duration: 0.5)) { session.frameBird() }
        }
        session.hint = found == nil ? .none : session.touched ? .moved : .framed
    }
}

private struct Thirds: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        for k in [1.0 / 3, 2.0 / 3] {
            p.move(to: CGPoint(x: r.width * k, y: 0)); p.addLine(to: CGPoint(x: r.width * k, y: r.height))
            p.move(to: CGPoint(x: 0, y: r.height * k)); p.addLine(to: CGPoint(x: r.width, y: r.height * k))
        }
        return p
    }
}

/// Gold corner brackets around the frame.
struct Brackets: Shape {
    var inset: CGFloat = 14, arm: CGFloat = 26
    func path(in r: CGRect) -> Path {
        var p = Path()
        let a = r.insetBy(dx: inset, dy: inset)
        for (c, dx, dy) in [(CGPoint(x: a.minX, y: a.minY), 1.0, 1.0), (CGPoint(x: a.maxX, y: a.minY), -1.0, 1.0),
                            (CGPoint(x: a.minX, y: a.maxY), 1.0, -1.0), (CGPoint(x: a.maxX, y: a.maxY), -1.0, -1.0)] {
            p.move(to: CGPoint(x: c.x, y: c.y + dy * arm)); p.addLine(to: c); p.addLine(to: CGPoint(x: c.x + dx * arm, y: c.y))
        }
        return p
    }
}
