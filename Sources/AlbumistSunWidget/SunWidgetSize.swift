#if canImport(WidgetKit)
import WidgetKit
#endif

/// The sizes of the sun widget (A254, E30-203). The small one shows a landscape of the app, never a photo: iOS also puts small widgets on
/// CarPlay, StandBy and Apple's screens for the home, and a photo stays on the iPhone.
public enum SunWidgetSize: String, Codable, Hashable, Sendable, CaseIterable {
    case small, medium, large

    /// Points on the large iPhone; every other iPhone's widget has nearly the same shape.
    public var points: (width: Double, height: Double) {
        switch self {
        case .small: (164.333, 164.333)
        case .medium: (349.667, 164.333)
        case .large: (349.667, 365)
        }
    }

    /// The sun's radius.
    public var radius: Double {
        switch self {
        case .small: 45
        case .medium: 43
        case .large: 56
        }
    }

    public var showsPhotos: Bool { self != .small }

    #if canImport(WidgetKit)
    public init(_ family: WidgetFamily) {
        self = switch family {
        case .systemSmall: .small
        case .systemMedium: .medium
        default: .large
        }
    }
    #endif
}
