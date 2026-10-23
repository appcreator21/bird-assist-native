#if DEBUG
import SwiftUI

/// Debug-only: go through the hero candidates (Media.bundle/hero_candidates) one at a time, shown exactly as the Home
/// hero shows them, and Keep or Discard each. Choices are saved to Documents/hero_picks.json as you go.
/// Launch with BA_HEROREVIEW=1.
struct HeroReviewView: View {
    struct Candidate: Codable, Identifiable {
        let id: String          // file name in hero_candidates/
        let common: String
        let credit: String
    }

    @State private var items: [Candidate] = []
    @State private var picks: [String: Bool] = [:]
    @State private var index = 0

    private static let folder = Bundle.main.url(forResource: "Media", withExtension: "bundle")!.appending(path: "hero_candidates")
    private static let saved = URL.documentsDirectory.appending(path: "hero_picks.json")

    var body: some View {
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let heroH = min(max(geo.size.height * 0.8, 540), 720) + top
            ZStack(alignment: .top) {
                Color.baBg
                if index < items.count {
                    let c = items[index]
                    heroMock(c, width: geo.size.width, height: heroH, top: top)
                    VStack(spacing: 10) {
                        Spacer()
                        Text("\(index + 1) of \(items.count) · \(c.common)").font(.system(size: 15, weight: .semibold))
                        Text(c.credit).font(.system(size: 11)).foregroundStyle(Color.baMuted).lineLimit(1)
                        HStack(spacing: 12) {
                            Button { decide(false) } label: { Label("Discard", systemImage: "xmark") }.buttonStyle(.glassCapsule)
                            Button { decide(true) } label: { Label("Keep", systemImage: "checkmark") }.buttonStyle(.gold)
                        }
                        Button("Back") { Haptics.tap(); if index > 0 { index -= 1 } }
                            .font(.system(size: 14, weight: .semibold)).foregroundStyle(Color.gold).opacity(index > 0 ? 1 : 0)
                    }
                    .padding(.horizontal, 20).padding(.bottom, 24)
                } else if !items.isEmpty {
                    VStack(spacing: 14) {
                        Spacer()
                        Text("Done").font(.serif(34))
                        Text("\(picks.values.filter { $0 }.count) kept of \(items.count)").foregroundStyle(Color.baMuted)
                        Text("Tell Claude you're finished.").font(.system(size: 14)).foregroundStyle(Color.baMuted)
                        Button("Start again") { index = 0 }.buttonStyle(.glassCapsule).padding(.horizontal, 60)
                        Spacer()
                    }
                }
            }
            .ignoresSafeArea()
        }
        .onAppear(perform: load)
    }

    /// The Home hero, as HomeView draws it: photo filling the hero, crop centred and 22% from the top, a slight
    /// drift zoom, the scrim, and the text and sliders on top.
    private func heroMock(_ c: Candidate, width: CGFloat, height: CGFloat, top: CGFloat) -> some View {
        ZStack(alignment: .bottom) {
            if let img = UIImage(contentsOfFile: Self.folder.appending(path: c.id).path) {
                Image(uiImage: img).resizable().scaledToFill()
                    .frame(width: width, height: height, alignment: .init(horizontal: .center, vertical: .init(0.22)))
                    .scaleEffect(1.06)
                    .frame(width: width, height: height).clipped()
            }
            LinearGradient(stops: [
                .init(color: Color(hex: 0x050806, opacity: 0.5), location: 0),
                .init(color: .clear, location: 0.16), .init(color: .clear, location: 0.46),
                .init(color: Color(hex: 0x0A0D0B, opacity: 0.8), location: 0.7),
                .init(color: .baBg, location: 0.96),
            ], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    BirdLogo().frame(width: 30, height: 30)
                    Text("Bird Assist").font(.system(size: 17, weight: .bold))
                    Spacer()
                }
                .shadow(color: .black.opacity(0.5), radius: 6)
                .padding(.top, top + 14)
                Spacer()
                Eyebrow(Date.now.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                Text("UNITED STATES").font(.system(size: 40, weight: .bold)).tracking(-0.6).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.vertical, 6)
                Text("12 birds on your list · 4-day streak.").font(.system(size: 16)).foregroundStyle(.white.opacity(0.84)).padding(.bottom, 18)
                HStack(spacing: 10) {
                    mockSlider("Slide to scan a bird", "camera.fill", 68)
                    Image(systemName: "photo.on.rectangle.angled").font(.system(size: 22, weight: .medium)).frame(width: 68, height: 68)
                        .glassEffect(.regular, in: Circle())
                }
                mockSlider("Slide to listen", "mic.fill", 56).padding(.top, 10)
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .frame(width: width, height: height)
        .clipped()
    }

    private func mockSlider(_ label: String, _ symbol: String, _ h: CGFloat) -> some View {
        ZStack(alignment: .leading) {
            Text(label).font(.system(size: h > 60 ? 17 : 16, weight: .bold)).frame(maxWidth: .infinity).padding(.leading, h)
            GoldKnob(symbol: symbol, size: h - 12).offset(x: 6)
        }
        .frame(height: h).glassEffect(.regular, in: Capsule())
    }

    private func load() {
        items = (try? JSONDecoder().decode([Candidate].self, from: Data(contentsOf: Self.folder.appending(path: "candidates.json")))) ?? []
        picks = (try? JSONDecoder().decode([String: Bool].self, from: Data(contentsOf: Self.saved))) ?? [:]
        index = items.firstIndex { picks[$0.id] == nil } ?? items.count   // carry on where you left off
    }

    private func decide(_ keep: Bool) {
        if keep { Haptics.firm() } else { Haptics.tap() }
        picks[items[index].id] = keep
        try? JSONEncoder().encode(picks).write(to: Self.saved)
        withAnimation(.easeInOut(duration: 0.25)) { index += 1 }
    }
}
#endif
