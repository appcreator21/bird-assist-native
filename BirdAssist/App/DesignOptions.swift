#if DEBUG
import SwiftUI

/// Debug-only board for choosing the slider knob and streak flame (launch with BA_DESIGN=1). Not in release builds.
struct DesignOptionsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text("Slider knob").font(.serif(26)).padding(.top, 70)
                ForEach(KnobStyle.allCases, id: \.self) { style in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(style.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                        MockSlider(style: style, label: "Slide to scan a bird", icon: .camera, height: 68)
                        MockSlider(style: style, label: "Slide to listen", icon: .mic, height: 56)
                    }
                }
                Text("Streak").font(.serif(26)).padding(.top, 10)
                ForEach(FlameStyle.allCases, id: \.self) { style in
                    HStack {
                        Text(style.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
                        Spacer()
                        FlameChip(style: style, days: 4)
                    }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 60)
        }
        .background {
            ZStack {
                if let h = Catalog.shared.hero.first, let img = Catalog.shared.heroImage(h) { Image(uiImage: img).resizable().scaledToFill() }
                LinearGradient(colors: [.black.opacity(0.35), .baBg.opacity(0.85)], startPoint: .top, endPoint: .bottom)
            }
            .ignoresSafeArea()
        }
    }
}

// MARK: knobs

enum KnobStyle: CaseIterable {
    case webOriginal, liquidGlass, darkGold, solidGold
    var title: String {
        switch self {
        case .webOriginal: "A · Web original: gold gradient, the web app's line icons, pulsing rings"
        case .liquidGlass: "B · Liquid Glass: iOS 26 gold-tinted glass, white SF Symbol"
        case .darkGold: "C · Dark and gold: black glass knob, gold icon, gold rim"
        case .solidGold: "D · Solid gold: flat brand gold, filled SF Symbol, crisp shadow"
        }
    }
}

enum KnobIcon { case camera, mic }

struct MockSlider: View {
    let style: KnobStyle
    let label: String
    let icon: KnobIcon
    let height: CGFloat
    var knob: CGFloat { height - 12 }

    var body: some View {
        ZStack(alignment: .leading) {
            Text(label).font(.system(size: height > 60 ? 17 : 16, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).padding(.leading, knob + 8).padding(.trailing, 16)
            KnobView(style: style, icon: icon, size: knob).offset(x: 6)
        }
        .frame(height: height)
        .glassEffect(.regular, in: Capsule())
    }
}

struct KnobView: View {
    let style: KnobStyle
    let icon: KnobIcon
    let size: CGFloat
    @State private var ping = false

    var body: some View {
        switch style {
        case .webOriginal:
            ZStack {
                ForEach(0..<2) { i in
                    Circle().stroke(Color.gold, lineWidth: 2).scaleEffect(ping ? 1.55 : 1).opacity(ping ? 0 : 0.7)
                        .animation(.easeOut(duration: 2.4).repeatForever(autoreverses: false).delay(Double(i) * 1.2), value: ping)
                }
                Circle().fill(LinearGradient(colors: [Color(hex: 0xF6CF74), .gold, .goldDeep], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .overlay(Circle().strokeBorder(.white.opacity(0.5), lineWidth: 0.5).blendMode(.overlay))
                    .shadow(color: .black.opacity(0.45), radius: 10, y: 6)
                WebIcon(icon: icon).frame(width: size * 0.46, height: size * 0.46).foregroundStyle(Color.goldInk)
            }
            .frame(width: size, height: size)
            .onAppear { ping = true }
        case .liquidGlass:
            Image(systemName: icon == .camera ? "camera.fill" : "mic.fill")
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: size, height: size)
                .glassEffect(.regular.tint(Color.gold.opacity(0.85)).interactive(), in: Circle())
        case .darkGold:
            ZStack {
                Circle().fill(Color(hex: 0x111512))
                Circle().strokeBorder(LinearGradient(colors: [Color(hex: 0xFFE296), Color(hex: 0xC98F24)], startPoint: .top, endPoint: .bottom), lineWidth: 1.5)
                Image(systemName: icon == .camera ? "camera.fill" : "mic.fill")
                    .font(.system(size: size * 0.38, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [Color(hex: 0xFFE296), Color(hex: 0xD68E1E)], startPoint: .top, endPoint: .bottom))
            }
            .frame(width: size, height: size)
            .shadow(color: .black.opacity(0.5), radius: 8, y: 4)
        case .solidGold:
            Image(systemName: icon == .camera ? "camera.fill" : "mic.fill")
                .font(.system(size: size * 0.36, weight: .medium))
                .foregroundStyle(Color.goldInk)
                .frame(width: size, height: size)
                .background(Circle().fill(Color.gold))
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1.5)
        }
    }
}

/// The web app's own line icons (index.html i-camera / i-mic), 24-unit grid, 1.8 stroke.
struct WebIcon: View {
    let icon: KnobIcon
    var body: some View {
        Canvas { ctx, size in
            let k = size.width / 24
            ctx.scaleBy(x: k, y: k)
            let style = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
            var p = Path()
            if icon == .camera {
                p.move(to: CGPoint(x: 4, y: 8.5))
                p.addArc(center: CGPoint(x: 6.5, y: 8.5), radius: 2.5, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
                p.addLine(to: CGPoint(x: 7.8, y: 6)); p.addLine(to: CGPoint(x: 9.1, y: 4)); p.addLine(to: CGPoint(x: 14.9, y: 4)); p.addLine(to: CGPoint(x: 16.2, y: 6))
                p.addLine(to: CGPoint(x: 17.5, y: 6))
                p.addArc(center: CGPoint(x: 17.5, y: 8.5), radius: 2.5, startAngle: .degrees(270), endAngle: .degrees(0), clockwise: false)
                p.addLine(to: CGPoint(x: 20, y: 16.5))
                p.addArc(center: CGPoint(x: 17.5, y: 16.5), radius: 2.5, startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false)
                p.addLine(to: CGPoint(x: 6.5, y: 19))
                p.addArc(center: CGPoint(x: 6.5, y: 16.5), radius: 2.5, startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false)
                p.closeSubpath()
                p.addEllipse(in: CGRect(x: 12 - 3.4, y: 12.5 - 3.4, width: 6.8, height: 6.8))
            } else {
                p.addRoundedRect(in: CGRect(x: 9, y: 3, width: 6, height: 11.5), cornerSize: CGSize(width: 3, height: 3))
                p.move(to: CGPoint(x: 5.5, y: 11.5))
                p.addArc(center: CGPoint(x: 12, y: 11.5), radius: 6.5, startAngle: .degrees(180), endAngle: .degrees(0), clockwise: true)
                p.move(to: CGPoint(x: 12, y: 18)); p.addLine(to: CGPoint(x: 12, y: 21))
            }
            ctx.stroke(p, with: .foreground, style: style)
        }
    }
}

// MARK: flames

enum FlameStyle: CaseIterable {
    case webOriginal, systemColor, goldCore, numberFirst
    var title: String {
        switch self {
        case .webOriginal: "A · Web original flame"
        case .systemColor: "B · iOS colour flame"
        case .goldCore: "C · Gold flame, white-hot core"
        case .numberFirst: "D · Number first, line flame"
        }
    }
}

struct FlameChip: View {
    let style: FlameStyle
    let days: Int

    var body: some View {
        switch style {
        case .webOriginal:
            HStack(spacing: 5) {
                WebFlame().fill(Color.gold).frame(width: 16, height: 16)
                Text("\(days) days").font(.system(size: 13, weight: .bold))
            }
            .padding(.leading, 9).padding(.trailing, 12).frame(height: 32)
            .glassEffect(.regular, in: Capsule())
        case .systemColor:
            HStack(spacing: 5) {
                Image(systemName: "flame.fill").symbolRenderingMode(.multicolor).font(.system(size: 15, weight: .semibold))
                Text("\(days) days").font(.system(size: 14, weight: .semibold))
            }
            .padding(.horizontal, 12).frame(height: 34)
            .glassEffect(.regular, in: Capsule())
        case .goldCore:
            HStack(spacing: 6) {
                ZStack {
                    WebFlame().fill(LinearGradient(colors: [Color(hex: 0xFFE296), Color(hex: 0xD68E1E)], startPoint: .top, endPoint: .bottom))
                    WebFlame().fill(Color(hex: 0xFFF6DC)).scaleEffect(0.45, anchor: .bottom).offset(y: -1.5)
                }
                .frame(width: 17, height: 17)
                Text("\(days) days").font(.system(size: 14, weight: .semibold))
            }
            .padding(.leading, 10).padding(.trailing, 13).frame(height: 34)
            .glassEffect(.regular, in: Capsule())
        case .numberFirst:
            HStack(spacing: 6) {
                Text("\(days)").font(.system(size: 18, weight: .bold, design: .rounded)).foregroundStyle(Color.gold)
                VStack(alignment: .leading, spacing: -1) {
                    Text("day").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                    Text("streak").font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.8))
                }
                Image(systemName: "flame").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.gold)
            }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Color.black.opacity(0.55), in: Capsule())
            .overlay(Capsule().strokeBorder(Color.gold.opacity(0.55), lineWidth: 0.75))
        }
    }
}

#endif
