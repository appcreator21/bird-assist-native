import SwiftUI

// The optional photo download (PhotoPack) in the UI: a More looks photo that loads from the download or the network,
// the card on a bird's page, the Settings rows, and the download button with its progress.

/// A More looks photo: from the download when it's there, else from iNaturalist (cached), with a soft shimmer while
/// it loads and a quiet "offline" mark if it can't.
struct LookPhoto: View {
    let look: Look
    let hi: Bool
    @State private var image: UIImage?
    @State private var missing = false

    init(look: Look, hi: Bool) {
        self.look = look; self.hi = hi
        _image = State(initialValue: LookLoader.shared.cached(look, hi: hi))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().transition(.opacity)
            } else if missing {
                VStack(spacing: 8) {
                    Image(systemName: "wifi.slash").font(.system(size: hi ? 26 : 16, weight: .semibold))
                    if hi {
                        Text("You’re offline. Download the photos\nto see every look without a connection.")
                            .font(.system(size: 13)).multilineTextAlignment(.center)
                    }
                }
                .foregroundStyle(Color.baMuted).padding(12)
            } else {
                Shimmer()
            }
        }
        .task(id: "\(look.url)|\(hi)|\(PhotoPack.shared.isDownloaded)") {
            if image != nil { return }
            missing = false
            let img = await LookLoader.shared.image(look, hi: hi)
            withAnimation(.easeOut(duration: 0.25)) { image = img; missing = img == nil }
        }
    }
}

/// A slow light sweep over the surface colour while a photo loads.
struct Shimmer: View {
    @State private var on = false
    var body: some View {
        GeometryReader { g in
            Color.baSurface
                .overlay {
                    LinearGradient(colors: [.clear, .white.opacity(0.06), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 0.8)
                        .offset(x: on ? g.size.width : -g.size.width)
                }
                .clipped()
        }
        .onAppear { withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: false)) { on = true } }
    }
}

/// The thin gold bar the download fills, with its percentage.
struct PackProgressBar: View {
    let progress: Double
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule().fill(LinearGradient.gold).frame(width: max(8, g.size.width * progress))
                    .animation(.easeOut(duration: 0.4), value: progress)
            }
        }
        .frame(height: 6)
    }
}

/// Under More looks on a bird's page, until the photos are downloaded: where they come from, and the download.
struct PhotoPackCard: View {
    private var pack: PhotoPack { PhotoPack.shared }

    var body: some View {
        if !pack.isDownloaded {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: pack.isDownloading ? "arrow.down.circle.fill" : "icloud.and.arrow.down")
                        .font(.system(size: 20, weight: .semibold)).foregroundStyle(Color.gold)
                        .symbolEffect(.pulse, isActive: pack.isDownloading)
                        .frame(width: 26)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.baInk)
                        Text(detail).font(.system(size: 13)).foregroundStyle(Color.baMuted).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if !pack.isDownloading {
                        Button { Haptics.firm(); pack.download() } label: {
                            Text(failed ? "Try again" : "Download").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.goldInk)
                                .padding(.horizontal, 14).padding(.vertical, 8).background(LinearGradient.gold, in: Capsule())
                        }
                        .buttonStyle(.pressable)
                    }
                }
                if pack.isDownloading { PackProgressBar(progress: pack.progress) }
            }
            .padding(16)
            .background(Color.baSurface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: pack.state)
        }
    }

    private var failed: Bool { if case .failed = pack.state { true } else { false } }
    private var title: String {
        switch pack.state {
        case .downloading(let p): "Downloading photos · \(Int(p * 100))%"
        case .failed: "Download paused"
        default: "Have every look offline"
        }
    }
    private var detail: String {
        switch pack.state {
        case .downloading: "Keep using the app. It finishes in the background."
        case .failed(let why): why
        default: "These load over the internet. Download all \(PhotoPack.photoCount.formatted()) photos (\(pack.sizeText)) to see them anywhere."
        }
    }
}

/// Settings: the download, its progress, and removing it.
struct PhotoPackSettings: View {
    @State private var confirmRemove = false
    private var pack: PhotoPack { PhotoPack.shared }

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: "photo.stack.fill").font(.system(size: 16, weight: .semibold)).foregroundStyle(Color.goldInk)
                    .frame(width: 34, height: 34).background(LinearGradient.gold, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 3) {
                    Text("All bird photos").foregroundStyle(Color.baInk)
                    Text(subtitle).font(.system(size: 13)).foregroundStyle(Color.baMuted).monospacedDigit()
                    if pack.isDownloading { PackProgressBar(progress: pack.progress).padding(.top, 4) }
                }
                Spacer(minLength: 8)
                switch pack.state {
                case .downloaded:
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 22)).foregroundStyle(Color.gold)
                case .downloading:
                    EmptyView()
                default:
                    Button { Haptics.firm(); pack.download() } label: {
                        Text(failed ? "Retry" : "Download").font(.system(size: 14, weight: .bold)).foregroundStyle(Color.goldInk)
                            .padding(.horizontal, 14).padding(.vertical, 7).background(LinearGradient.gold, in: Capsule())
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.vertical, 4)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: pack.state)
            if pack.isDownloaded {
                Button("Remove downloaded photos", role: .destructive) { confirmRemove = true }
            }
        } header: { Text("Bird photos") } footer: {
            Text(pack.isDownloaded
                 ? "Every bird’s page works offline. Removing the photos frees \(pack.sizeText); they’ll load over the internet instead."
                 : "\(PhotoPack.photoCount.formatted()) photos of \(PhotoPack.birdCount) birds, including males, females and juveniles. Without the download they load over the internet. Photo ID and Sound ID work offline either way.")
        }
        .confirmationDialog("Remove the downloaded photos?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove photos", role: .destructive) { Haptics.firm(); pack.remove() }
        } message: { Text("They’ll load over the internet when you open a bird. You can download them again any time.") }
    }

    private var failed: Bool { if case .failed = pack.state { true } else { false } }
    private var subtitle: String {
        switch pack.state {
        case .notDownloaded: "\(PhotoPack.photoCount.formatted()) photos · \(pack.sizeText)"
        case .downloading(let p): "Downloading… \(Int(p * 100))%"
        case .downloaded: "On this \(Device.name) · works offline"
        case .failed(let why): why
        }
    }
}
