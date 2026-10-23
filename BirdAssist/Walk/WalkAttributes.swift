import ActivityKit
import Foundation

/// The walk's Live Activity. The same type is declared in the widget extension (Widgets/WalkAttributes.swift);
/// keep the two identical.
struct WalkAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var species: Int
        var lifers: Int
        var meters: Double
        var lastBird: String?
        var lastSlug: String?
        var ended: Bool
        var endedAt: Date?
    }
    var start: Date
    var title: String
    var place: String?
}
