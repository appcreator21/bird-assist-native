import AVFoundation
import CoreImage
import SwiftUI

/// Live Lens: Bird Assist's own camera. While you aim, the bird finder runs on every few frames and gold brackets
/// follow the bird; the photo model names it live under the brackets. The shutter (or a tap on the name) takes a
/// full-resolution photo and hands it to the usual crop -> scan -> result flow.
@Observable final class LensModel: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, AVCapturePhotoCaptureDelegate {
    enum Status: Equatable { case starting, denied, failed, looking, holding, tooSmall, named }
    private(set) var status: Status = .starting
    private(set) var box: CGRect?            // the bird, as a fraction of the (portrait) frame
    private(set) var name: String?
    private(set) var prob = 0.0
    private(set) var zoomStops: [(label: String, factor: CGFloat)] = []
    private(set) var zoom: CGFloat = 1
    var onPhoto: ((UIImage, Data?) -> Void)?

    let session = AVCaptureSession()
    @ObservationIgnored private var device: AVCaptureDevice?
    private let videoOut = AVCaptureVideoDataOutput()
    private let photoOut = AVCapturePhotoOutput()
    private let queue = DispatchQueue(label: "bird.lens", qos: .userInitiated)
    private let ci = CIContext(options: [.useSoftwareRenderer: false])
    // used on the camera queue: not observed by the UI
    @ObservationIgnored private var busy = false
    @ObservationIgnored private var lastFrame = 0.0
    @ObservationIgnored private var lastClassify = 0.0
    @ObservationIgnored private var lastSeen = 0.0
    @ObservationIgnored private var window: [[Double]] = []      // the last few looks at this bird
    @ObservationIgnored private var tops: [Int] = []               // their individual top answers
    @ObservationIgnored private var lastBox: CGRect?
    @ObservationIgnored private var lastSlug: String?
    @ObservationIgnored private var wideFactor: CGFloat = 1

    // MARK: start / stop

    func start() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: queue.async { self.configure() }
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { ok in
                if ok { self.queue.async { self.configure() } } else { DispatchQueue.main.async { self.status = .denied } }
            }
        default: status = .denied
        }
    }

    func stop() { queue.async { if self.session.isRunning { self.session.stopRunning() } } }

    private func configure() {
        guard !session.isRunning else { return }
        session.beginConfiguration()
        session.sessionPreset = .photo
        let d = AVCaptureDevice.default(.builtInTripleCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualWideCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInDualCamera, for: .video, position: .back)
            ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back)
        guard let d, let input = try? AVCaptureDeviceInput(device: d), session.canAddInput(input) else {
            session.commitConfiguration(); DispatchQueue.main.async { self.status = .failed }; return
        }
        session.addInput(input)
        videoOut.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        // full-size frames, not preview-sized: more pixels on a distant bird (the order matters: AVFoundation refuses
        // the second setting unless the first is off)
        videoOut.automaticallyConfiguresOutputBufferDimensions = false
        videoOut.deliversPreviewSizedOutputBuffers = false
        videoOut.alwaysDiscardsLateVideoFrames = true
        videoOut.setSampleBufferDelegate(self, queue: queue)
        if session.canAddOutput(videoOut) { session.addOutput(videoOut) }
        if session.canAddOutput(photoOut) { session.addOutput(photoOut) }
        photoOut.maxPhotoQualityPrioritization = .quality
        if let c = videoOut.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }   // upright frames
        session.commitConfiguration()
        device = d

        // zoom stops in the camera app's terms: 0.5x (ultra wide), 1x (main), the telephoto, and a long digital reach
        let switches = d.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
        let hasUltraWide = d.constituentDevices.contains { $0.deviceType == .builtInUltraWideCamera }
        wideFactor = hasUltraWide ? (switches.first ?? 2) : 1
        var stops: [(String, CGFloat)] = []
        if hasUltraWide { stops.append(("0.5", 1)) }
        stops.append(("1×", wideFactor))
        if let tele = switches.dropFirst(hasUltraWide ? 1 : 0).first { stops.append(("\(Int((tele / wideFactor).rounded()))×", tele)) }
        let far = min(d.maxAvailableVideoZoomFactor, wideFactor * 10)
        if far > (stops.last?.1 ?? 1) * 1.5 { stops.append(("\(Int((far / wideFactor).rounded()))×", far)) }
        set(zoom: wideFactor, device: d)
        session.startRunning()
        DispatchQueue.main.async { self.zoomStops = stops; self.status = .looking }
    }

    func set(zoom f: CGFloat) { queue.async { if let d = self.device { self.set(zoom: f, device: d) } } }

    private func set(zoom f: CGFloat, device d: AVCaptureDevice) {
        let v = min(max(f, d.minAvailableVideoZoomFactor), d.maxAvailableVideoZoomFactor)
        guard (try? d.lockForConfiguration()) != nil else { return }
        d.ramp(toVideoZoomFactor: v, withRate: 12)
        d.unlockForConfiguration()
        DispatchQueue.main.async { self.zoom = v }
    }

    /// The zoom as the camera app shows it (1x = main camera).
    var zoomLabel: String { String(format: zoom / wideFactor < 1 ? "%.1f×" : "%.0f×", zoom / wideFactor) }
    var minZoom: CGFloat { device?.minAvailableVideoZoomFactor ?? 1 }
    var maxZoom: CGFloat { min(device?.maxAvailableVideoZoomFactor ?? 1, wideFactor * 15) }

    // MARK: frames

    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        let now = CACurrentMediaTime()
        guard !busy, now - lastFrame > 0.11, let px = CMSampleBufferGetImageBuffer(buffer) else { return }
        lastFrame = now
        busy = true
        defer { busy = false }
        let ciImage = CIImage(cvPixelBuffer: px)
        guard let cg = ci.createCGImage(ciImage, from: ciImage.extent) else { return }
        let W = Double(cg.width), H = Double(cg.height)

        if let b = BirdModels.shared.quickFind(cg), b.score >= 0.3 {
            lastSeen = now
            let r = CGRect(x: (b.cx - b.w / 2) / W, y: (b.cy - b.h / 2) / H, width: b.w / W, height: b.h / H)
            // a different bird (or a big jump): start the average again
            if let last = lastBox, abs(last.midX - r.midX) > 0.25 || abs(last.midY - r.midY) > 0.25 { window = []; tops = [] }
            lastBox = r
            let small = max(b.w, b.h) * 1.35 < 200          // too few pixels on the bird to trust a name
            var named: (String, Double)?
            var steady = false
            if !small, now - lastClassify > 0.3, let sq = BirdModels.square(around: b, in: cg),
               let a = BirdModels.shared.classify(sq), let flipped = Self.mirrored(sq), let m = BirdModels.shared.classify(flipped) {
                lastClassify = now
                let here = Location.shared.here
                let month = Calendar.current.component(.month, from: .now)
                let probs = RangeFilter.shared.apply(zip(a, m).map { ($0 + $1) / 2 }, month: month, lat: here?.lat, lon: here?.lon).probs
                window.append(probs); if window.count > 5 { window.removeFirst() }
                tops.append(probs.indices.max { probs[$0] < probs[$1] }!); if tops.count > 3 { tops.removeFirst() }
                // name it only when the last three looks agree and the average is sure
                let mean = (0..<probs.count).map { i in window.reduce(0) { $0 + $1[i] } / Double(window.count) }
                let best = mean.indices.max { mean[$0] < mean[$1] }!
                steady = tops.count == 3 && Set(tops).count == 1 && tops[0] == best
                if steady && mean[best] >= 0.6 { named = (Catalog.shared.species[best].slug, mean[best]) }
            }
            DispatchQueue.main.async {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) { self.box = r }
                if small { self.status = .tooSmall; self.name = nil; return }
                if let (slug, p) = named {
                    if slug != self.lastSlug { Haptics.soft(); self.lastSlug = slug }
                    self.name = Catalog.shared[slug]?.common; self.prob = p; self.status = .named
                } else if steady || self.status != .named {
                    // keep a name that is still holding; otherwise ask to hold steady
                    if !(self.status == .named && !steady) { self.status = .holding; self.name = nil }
                }
            }
        } else if now - lastSeen > 0.8 {
            window = []; tops = []; lastBox = nil
            DispatchQueue.main.async {
                withAnimation(.easeOut(duration: 0.2)) { self.box = nil }
                self.name = nil; self.lastSlug = nil
                if self.status != .starting { self.status = .looking }
            }
        }
    }

    /// The square mirrored left to right (the bird facing the other way): averaging both steadies the answer.
    static func mirrored(_ img: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.translateBy(x: CGFloat(img.width), y: 0); ctx.scaleBy(x: -1, y: 1)
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.makeImage()
    }

    // MARK: photo

    func capture() {
        queue.async {
            guard self.session.isRunning else { return }
            let settings = AVCapturePhotoSettings(format: [AVVideoCodecKey: AVVideoCodecType.hevc])
            settings.photoQualityPrioritization = .balanced
            if let c = self.photoOut.connection(with: .video), c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            self.photoOut.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        guard let data = photo.fileDataRepresentation(), let img = UIImage(data: data) else { return }
        DispatchQueue.main.async { self.onPhoto?(img, data) }
    }
}

struct LiveLensView: View {
    let onPhoto: (UIImage, Data?) -> Void
    let onLibrary: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var lens = LensModel()
    @State private var flash = false
    @State private var pinchBase: CGFloat?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color.black
                CameraPreview(session: lens.session).ignoresSafeArea()
                    .gesture(MagnifyGesture().onChanged { g in
                        if pinchBase == nil { pinchBase = lens.zoom }
                        lens.set(zoom: min(lens.maxZoom, max(lens.minZoom, pinchBase! * g.magnification)))
                    }.onEnded { _ in pinchBase = nil })
                if let b = lens.box { tracker(b, in: geo.size) }
                Color.white.opacity(flash ? 0.7 : 0).ignoresSafeArea().allowsHitTesting(false)
                controls
                if lens.status == .denied || lens.status == .failed { blocked }
            }
        }
        .ignoresSafeArea()
        .statusBarHidden()
        .onAppear {
            lens.onPhoto = { img, data in onPhoto(img, data); dismiss() }
            lens.start()
        }
        .onDisappear { lens.stop() }
    }

    /// Frame fraction -> screen point, for a preview that fills the screen (aspect fill), 3:4 portrait frames.
    private func screenRect(_ r: CGRect, in size: CGSize) -> CGRect {
        let fw: CGFloat = 3, fh: CGFloat = 4
        let s = max(size.width / fw, size.height / fh)
        let w = fw * s, h = fh * s, ox = (size.width - w) / 2, oy = (size.height - h) / 2
        return CGRect(x: ox + r.minX * w, y: oy + r.minY * h, width: r.width * w, height: r.height * h)
    }

    private func tracker(_ r: CGRect, in size: CGSize) -> some View {
        let rect = screenRect(r, in: size).insetBy(dx: -14, dy: -14)
        return ZStack(alignment: .topLeading) {
            Brackets(inset: 0, arm: min(28, rect.width / 4)).stroke(Color.gold, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .frame(width: rect.width, height: rect.height)
                .shadow(color: .black.opacity(0.4), radius: 4)
                .offset(x: rect.minX, y: rect.minY)
            label
                .fixedSize()
                .frame(width: max(rect.width, 240))
                .offset(x: min(max(8, rect.midX - max(rect.width, 240) / 2), size.width - max(rect.width, 240) - 8),
                        y: min(rect.maxY + 12, size.height - 260))
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    @ViewBuilder private var label: some View {
        if lens.status == .named, let name = lens.name {
            Button { shoot() } label: {
                HStack(spacing: 10) {
                    Text(name).font(.serif(19)).foregroundStyle(.white)
                    Text(pct(lens.prob)).font(.system(size: 14, weight: .bold)).monospacedDigit().foregroundStyle(Color.goldInk)
                        .padding(.horizontal, 8).padding(.vertical, 3).background(Color.gold, in: Capsule())
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glassEffect(.regular, in: Capsule())
            }
            .transition(.scale(scale: 0.9).combined(with: .opacity))
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: name)
        } else {
            Text(lens.status == .tooSmall ? "Move closer or zoom in" : "Hold steady…").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                .padding(.horizontal, 12).padding(.vertical, 7).glassEffect(.regular, in: Capsule())
        }
    }

    private var controls: some View {
        VStack {
            HStack {
                Button { Haptics.tap(); dismiss() } label: { Image(systemName: "xmark").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44) }
                    .glassEffect(.regular.interactive(), in: Circle()).foregroundStyle(.white)
                Spacer()
                Text(lens.box == nil ? "Point at a bird" : "Live Lens")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(height: 36).glassEffect(.regular, in: Capsule())
                Spacer()
                Color.clear.frame(width: 44, height: 44)
            }
            .padding(.horizontal, 16).padding(.top, 60)
            Spacer()
            if lens.zoomStops.count > 1 {
                HStack(spacing: 6) {
                    ForEach(Array(lens.zoomStops.enumerated()), id: \.offset) { _, stop in
                        let on = abs(lens.zoom - stop.factor) < 0.05 * stop.factor
                        Button { Haptics.select(); lens.set(zoom: stop.factor) } label: {
                            Text(on ? lens.zoomLabel : stop.label).font(.system(size: 13, weight: .bold)).monospacedDigit()
                                .foregroundStyle(on ? Color.gold : .white)
                                .frame(width: on ? 44 : 36, height: on ? 44 : 36)
                                .background(.black.opacity(0.35), in: Circle())
                        }
                    }
                }
                .padding(6).glassEffect(.regular, in: Capsule())
                .padding(.bottom, 18)
            }
            HStack {
                Button { Haptics.tap(); dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onLibrary() } } label: {
                    Image(systemName: "photo.on.rectangle").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).frame(width: 56, height: 56)
                }
                .glassEffect(.regular.interactive(), in: Circle())
                .accessibilityLabel("Choose a photo")
                Spacer()
                Button { shoot() } label: {
                    ZStack {
                        Circle().strokeBorder(.white, lineWidth: 4).frame(width: 82, height: 82)
                        Circle().fill(lens.status == .named ? Color.gold : .white).frame(width: 66, height: 66)
                    }
                }
                .accessibilityLabel("Take photo")
                Spacer()
                Color.clear.frame(width: 56, height: 56)
            }
            .padding(.horizontal, 30)
            Text(lens.status == .named ? "Tap the name or the shutter to identify" : "Bird Assist names the bird as you aim")
                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.75)).padding(.top, 10).padding(.bottom, 34)
        }
    }

    private var blocked: some View {
        VStack(spacing: 14) {
            Image(systemName: "camera.fill").font(.system(size: 40)).foregroundStyle(Color.gold)
            Text(lens.status == .denied ? "Camera is off for Bird Assist" : "The camera isn’t available").font(.serif(24)).foregroundStyle(.white)
            Text(lens.status == .denied ? "Turn it on in Settings to identify birds with the camera." : "Try again, or choose a photo instead.")
                .font(.system(size: 15)).foregroundStyle(Color.baMuted).multilineTextAlignment(.center)
            if lens.status == .denied {
                Button("Open Settings") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }.buttonStyle(.gold)
            }
            Button("Choose a photo") { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { onLibrary() } }.buttonStyle(.glassCapsule)
        }
        .padding(28).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.baBg)
    }

    private func shoot() {
        Haptics.firm()
        withAnimation(.easeOut(duration: 0.08)) { flash = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { withAnimation(.easeIn(duration: 0.2)) { flash = false } }
        lens.capture()
    }
}

/// The live camera picture.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView {
        let v = PreviewView()
        v.layer.videoGravity = .resizeAspectFill
        v.layer.session = session
        return v
    }
    func updateUIView(_ v: PreviewView, context: Context) {
        if let c = v.layer.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
    }
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        override var layer: AVCaptureVideoPreviewLayer { super.layer as! AVCaptureVideoPreviewLayer }
        override func layoutSubviews() {
            super.layoutSubviews()
            if let c = layer.connection, c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
        }
    }
}
