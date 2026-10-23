import ActivityKit
import SwiftUI
import WidgetKit

/// The walk on the Lock Screen and in the Dynamic Island: the time ticking, the species count, the last bird found
/// and a camera button that opens straight to Photo ID for the walk.
struct WalkLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: WalkAttributes.self) { ctx in
            WalkLockScreen(attrs: ctx.attributes, state: ctx.state)
                .activityBackgroundTint(Color(red: 0x0A / 255, green: 0x0D / 255, blue: 0x0B / 255).opacity(0.92))
                .activitySystemActionForegroundColor(walkGold)
                .widgetURL(URL(string: "birdassist://walk"))
        } dynamicIsland: { ctx in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(ctx.state.ended ? "Walk ended" : "Bird walk", systemImage: "figure.walk").font(.system(size: 12, weight: .semibold)).foregroundStyle(walkGold)
                        WalkClock(start: ctx.attributes.start, state: ctx.state).font(.system(size: 26, weight: .bold, design: .rounded))
                    }
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 2) {
                        Text("Species").font(.system(size: 12, weight: .semibold)).foregroundStyle(.secondary)
                        Text("\(ctx.state.species)").font(.system(size: 26, weight: .bold, design: .rounded)).contentTransition(.numericText())
                    }
                    .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 10) {
                        LastBird(state: ctx.state, size: 30)
                        Spacer(minLength: 0)
                        if !ctx.state.ended { CameraLink(size: 38) }
                    }
                    .padding(.horizontal, 4).padding(.top, 4)
                }
            } compactLeading: {
                Image(systemName: "figure.walk").foregroundStyle(walkGold).padding(.leading, 2)
            } compactTrailing: {
                HStack(spacing: 3) {
                    Image(systemName: "bird.fill").font(.system(size: 11)).foregroundStyle(walkGold)
                    Text("\(ctx.state.species)").font(.system(size: 14, weight: .bold, design: .rounded)).contentTransition(.numericText())
                }
            } minimal: {
                Text("\(ctx.state.species)").font(.system(size: 14, weight: .bold, design: .rounded)).foregroundStyle(walkGold)
            }
            .widgetURL(URL(string: "birdassist://walk"))
            .keylineTint(walkGold)
        }
    }
}

private let walkGold = Color(red: 0xEA / 255, green: 0xB5 / 255, blue: 0x4D / 255)
private let walkGoldDeep = Color(red: 0xC9 / 255, green: 0x8F / 255, blue: 0x24 / 255)
private let walkInk = Color(red: 0xF4 / 255, green: 0xEF / 255, blue: 0xE4 / 255)
private let walkMuted = Color(red: 0x9A / 255, green: 0xA6 / 255, blue: 0x9F / 255)

private struct WalkLockScreen: View {
    let attrs: WalkAttributes
    let state: WalkAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Circle().fill(state.ended ? walkMuted : walkGold).frame(width: 8, height: 8)
                Text((state.ended ? "Walk ended" : attrs.title).uppercased()).font(.system(size: 11, weight: .bold)).tracking(1.2).foregroundStyle(walkGold)
                if let p = attrs.place { Text(p.components(separatedBy: ",").first!).font(.system(size: 12)).foregroundStyle(walkMuted).lineLimit(1) }
                Spacer(minLength: 0)
            }
            HStack(alignment: .bottom, spacing: 0) {
                stat { WalkClock(start: attrs.start, state: state) } label: { "Time" }
                stat { Text("\(state.species)").contentTransition(.numericText()) } label: { "Species" }
                stat { Text(String(format: state.meters / 1609.344 < 10 ? "%.1f" : "%.0f", state.meters / 1609.344)) } label: { "Miles" }
                if !state.ended { CameraLink(size: 46) }
            }
            if state.lastBird != nil { LastBird(state: state, size: 26) }
        }
        .padding(16)
        .foregroundStyle(walkInk)
    }

    private func stat<V: View>(@ViewBuilder _ value: () -> V, label: () -> String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            value().font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(label().uppercased()).font(.system(size: 10, weight: .bold)).tracking(1).foregroundStyle(walkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Counts up while walking; fixed at the walk's length once it ends.
private struct WalkClock: View {
    let start: Date
    let state: WalkAttributes.ContentState
    var body: some View {
        if state.ended, let end = state.endedAt {
            let m = Int(end.timeIntervalSince(start) / 60)
            Text(m < 60 ? "\(m)m" : "\(m / 60)h \(m % 60)m")
        } else {
            Text(timerInterval: start...Date.distantFuture, countsDown: false).monospacedDigit()
        }
    }
}

private struct LastBird: View {
    let state: WalkAttributes.ContentState
    let size: CGFloat
    var body: some View {
        HStack(spacing: 8) {
            if let slug = state.lastSlug, let b = Shared.bySlug[slug], let img = Shared.image(b.thumb, maxPixels: 90) {
                Image(uiImage: img).resizable().scaledToFill().frame(width: size, height: size).clipShape(Circle())
                    .overlay(Circle().strokeBorder(walkGold, lineWidth: 1.5))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(state.lifers > 0 ? "Latest · \(state.lifers) new for your list" : "Latest").font(.system(size: 10, weight: .semibold)).foregroundStyle(walkMuted)
                Text(state.lastBird ?? "No birds yet").font(.system(size: 14, weight: .semibold)).foregroundStyle(walkInk).lineLimit(1)
            }
        }
    }
}

private struct CameraLink: View {
    let size: CGFloat
    var body: some View {
        Link(destination: URL(string: "birdassist://walk/photo")!) {
            Image(systemName: "camera.fill").font(.system(size: size * 0.4, weight: .semibold)).foregroundStyle(Color(red: 0x1D / 255, green: 0x14 / 255, blue: 0))
                .frame(width: size, height: size)
                .background(LinearGradient(colors: [walkGold, walkGoldDeep], startPoint: .topLeading, endPoint: .bottomTrailing), in: Circle())
        }
        .accessibilityLabel("Identify a bird")
    }
}
