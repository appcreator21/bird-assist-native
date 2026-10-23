import AVFoundation
import Foundation

/// Audio in and out for sound ID: any file -> mono 32 kHz samples, the microphone -> the same, recordings kept on
/// the phone for replay from Recent scans.
enum AudioIO {
    static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: SoundID.sr, channels: 1, interleaved: false)!

    /// A recording file (m4a, mp3, wav, caf...) -> mono 32 kHz, first `maxSeconds`.
    static func decode(_ url: URL, maxSeconds: Double) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        guard let conv = AVAudioConverter(from: file.processingFormat, to: format) else { throw CocoaError(.fileReadCorruptFile) }
        let limit = Int(maxSeconds * SoundID.sr)
        var out: [Float] = []
        out.reserveCapacity(limit)
        let inBuf = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 8192)!
        var finished = false
        while out.count < limit && !finished {
            let outBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8192)!
            var err: NSError?
            let status = conv.convert(to: outBuf, error: &err) { _, st in
                do { try file.read(into: inBuf) } catch { st.pointee = .endOfStream; return nil }
                if inBuf.frameLength == 0 { st.pointee = .endOfStream; return nil }
                st.pointee = .haveData; return inBuf
            }
            if let err { throw err }
            if let d = outBuf.floatChannelData { out.append(contentsOf: UnsafeBufferPointer(start: d[0], count: Int(outBuf.frameLength))) }
            if status == .endOfStream || status == .error || outBuf.frameLength == 0 { finished = true }
        }
        return Array(out.prefix(limit))
    }

    // MARK: kept recordings

    static var folder: URL {
        let f = URL.documentsDirectory.appending(path: "recordings")
        try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        return f
    }
    static func url(for id: Date) -> URL { folder.appending(path: "\(Int(id.timeIntervalSince1970 * 1000)).caf") }

    /// Keep the samples (as AAC in a CAF file) so the recording can be played from Recent scans another day.
    static func save(_ pcm: [Float], id: Date) {
        let settings: [String: Any] = [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: SoundID.sr, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000]
        guard let file = try? AVAudioFile(forWriting: url(for: id), settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false),
              let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(pcm.count)) else { return }
        buf.frameLength = AVAudioFrameCount(pcm.count)
        pcm.withUnsafeBufferPointer { buf.floatChannelData![0].update(from: $0.baseAddress!, count: pcm.count) }
        try? file.write(from: buf)
    }

    /// Recordings whose scans have dropped off Recent scans go too.
    static func prune(keeping ids: [Date]) {
        let keep = Set(ids.map { url(for: $0).lastPathComponent })
        for f in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !keep.contains(f) {
            try? FileManager.default.removeItem(at: folder.appending(path: f))
        }
    }
}

/// The microphone: records mono 32 kHz with the phone's voice processing off (it treats birdsong as noise), and
/// reports a loudness level ~30 times a second for the live waveform and the haptic hum.
@Observable final class Recorder {
    private(set) var recording = false
    private(set) var seconds = 0.0
    private(set) var level = 0.0            // 0...1, latest peak
    private(set) var history = [Double](repeating: 6, count: 37)   // bar heights 6...100, newest last

    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private var samples: [Float] = []
    private let lock = NSLock()

    /// Ask for the microphone (first time). Completion on the main thread: allowed or not.
    static func permission(_ done: @escaping (Bool) -> Void) {
        AVAudioApplication.requestRecordPermission { ok in DispatchQueue.main.async { done(ok) } }
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setActive(true)
        let input = engine.inputNode
        let inFormat = input.outputFormat(forBus: 0)
        converter = AVAudioConverter(from: inFormat, to: AudioIO.format)
        samples = []; seconds = 0; history = [Double](repeating: 6, count: 37)
        input.installTap(onBus: 0, bufferSize: 2048, format: inFormat) { [weak self] buf, _ in self?.take(buf) }
        engine.prepare()
        try engine.start()
        recording = true
    }

    private func take(_ buf: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = SoundID.sr / buf.format.sampleRate
        guard let out = AVAudioPCMBuffer(pcmFormat: AudioIO.format, frameCapacity: AVAudioFrameCount(Double(buf.frameLength) * ratio) + 64) else { return }
        var fed = false, err: NSError?
        converter.convert(to: out, error: &err) { _, st in
            if fed { st.pointee = .noDataNow; return nil }
            fed = true; st.pointee = .haveData; return buf
        }
        guard let d = out.floatChannelData else { return }
        let chunk = Array(UnsafeBufferPointer(start: d[0], count: Int(out.frameLength)))
        let peak = chunk.reduce(0) { max($0, abs($1)) }
        lock.lock(); samples.append(contentsOf: chunk); let n = samples.count; lock.unlock()
        DispatchQueue.main.async {
            self.seconds = Double(n) / SoundID.sr
            self.level = Double(peak)
            // the web app's bar: 6 + (peak)^0.6 * 130, capped at 100
            self.history.append(min(100, 6 + pow(Double(min(1, peak)), 0.6) * 130)); self.history.removeFirst()
        }
    }

    /// Stop and hand back what was recorded (mono 32 kHz), at most `maxSeconds`.
    func stop(maxSeconds: Double = SoundID.listenMax) -> [Float] {
        if recording {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        recording = false
        lock.lock(); let s = samples; lock.unlock()
        return Array(s.prefix(Int(maxSeconds * SoundID.sr)))
    }
}

/// Plays a kept recording.
@Observable final class Player: NSObject, AVAudioPlayerDelegate {
    static let shared = Player()
    private var player: AVAudioPlayer?
    private(set) var playing: URL?

    func toggle(_ url: URL) {
        if playing == url { stop(); return }
        stop()
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.delegate = self
        p.play(); player = p; playing = url
    }
    func stop() { player?.stop(); player = nil; playing = nil }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) { playing = nil }
}
