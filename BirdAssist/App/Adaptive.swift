import SwiftUI

/// Bigger screens (iPad, Mac, the iPhone Duo's inner screen): every layout goes by the width it is given, never by the
/// device, so split view, Stage Manager, a resized Mac window and the Duo opening and closing all just work.
enum Wide {
    /// Two columns from here (the Duo's inner screen, iPad portrait, a Mac window).
    static let two: CGFloat = 640
    /// Room for the split hero and three across (iPad landscape, a big Mac window).
    static let roomy: CGFloat = 900
    /// Content never runs wider than this, so lines stay readable on a 13" iPad or a full-screen Mac.
    static let page: CGFloat = 1240

    /// How wide a screen is, in three steps.
    enum Size: Comparable { case compact, medium, roomy }
    static func size(_ width: CGFloat) -> Size { width >= roomy ? .roomy : width >= two ? .medium : .compact }
}

/// What the app is running on, for words like "on this iPhone".
enum Device {
    static let isMac = ProcessInfo.processInfo.isiOSAppOnMac || ProcessInfo.processInfo.isMacCatalystApp
    static var name: String {
        if isMac { return "Mac" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }
}

extension View {
    /// Keeps the width of whatever this is attached to in `width`.
    func readWidth(_ width: Binding<CGFloat>) -> some View {
        onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width.wrappedValue = $0 }
    }

    /// Centred, no wider than `max`: a phone-shaped column on a big screen.
    func readable(_ max: CGFloat = 640) -> some View {
        frame(maxWidth: max).frame(maxWidth: .infinity)
    }
}

/// Two views side by side once there is room for both, one above the other before that.
/// `split` is the first column's share of the width.
struct Columns<A: View, B: View>: View {
    var from: CGFloat = Wide.two
    var spacing: CGFloat = 20
    var split: CGFloat = 0.5
    var alignment: VerticalAlignment = .top
    @ViewBuilder var first: A
    @ViewBuilder var second: B
    @State private var width: CGFloat = 0

    var body: some View {
        Group {
            if width >= from {
                HStack(alignment: alignment, spacing: spacing) {
                    first.frame(width: max(0, (width - spacing) * split))
                    second.frame(maxWidth: .infinity)
                }
            } else {
                VStack(spacing: spacing) { first; second }
            }
        }
        .frame(maxWidth: .infinity)
        .readWidth($width)
    }
}
