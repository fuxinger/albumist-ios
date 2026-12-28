import Foundation

/// What the diagnostic report says about photos in their own light (A194): how many came as HDR pictures, how long they
/// took and how large they are, for each kind of place. Counts only, no photo and no time of day.
public struct PhotoLightTally: Sendable, Equatable {
    /// One kind of place's pictures from Photos.
    struct Loads: Sendable, Equatable {
        var asked = 0
        var bright = 0
        /// Of these, the ones whose light Photos left out: read from the photo's file.
        var fromFile = 0
        var milliseconds = 0
        var slowest = 0
        var bytes = 0
        /// Thrown away: drawn while the user left the app, when iOS lets the graphics chip draw nothing (BEFUNDE Z661).
        var refused = 0
    }

    public enum Kind: String, CaseIterable, Sendable {
        case photoView = "photo view"
        case cover = "covers"
        case thumbnail = "thumbnails"
        case journey = "time journey"

        /// The ones as large as the screen are only held while they show, never kept for later.
        public var isKept: Bool { self == .cover || self == .thumbnail }
    }

    private var loads: [Kind: Loads] = [:]
    private var levels: [PhotoLight: Int] = [:]

    public init() {}

    /// A picture was asked for: whether an HDR one came, and from the file, after how long, its decoded size.
    public mutating func loaded(_ kind: Kind, bright: Bool, fromFile: Bool = false, milliseconds: Int, bytes: Int) {
        var sum = loads[kind] ?? Loads()
        sum.asked += 1
        if bright { sum.bright += 1 }
        if bright, fromFile { sum.fromFile += 1 }
        sum.milliseconds += max(milliseconds, 0)
        sum.slowest = max(sum.slowest, milliseconds)
        if bright { sum.bytes += max(bytes, 0) }
        loads[kind] = sum
    }

    /// A picture was drawn while the user left the app, and is not shown.
    public mutating func refused(_ kind: Kind) {
        loads[kind, default: Loads()].refused += 1
    }

    /// The light the app allows changed (the low power mode, heat): how often each level came.
    public mutating func turned(to level: PhotoLight) {
        levels[level, default: 0] += 1
    }

    /// The report's lines; `headroom` is what the screen can show, `now` what the app allows at this moment.
    public func lines(headroom: Double, now: PhotoLight) -> [String] {
        let screen = headroom > 1 ? "screen up to \(Self.short(headroom)) x white" : "screen without HDR"
        let turns = levels[.standard, default: 0]
        var lines = ["photo light: \(screen), now \(now.rawValue), turned down \(turns) times"]
        for kind in Kind.allCases {
            guard let sum = loads[kind], sum.asked > 0 else { continue }
            lines.append("photo light \(kind.rawValue): \(sum.asked) loaded, \(sum.bright) HDR (\(sum.fromFile) from the file), "
                         + "\(sum.milliseconds / sum.asked) ms each, slowest \(sum.slowest) ms, \(sum.bytes / max(sum.bright, 1) / 1024) kB each HDR"
                         + (sum.refused > 0 ? ", \(sum.refused) thrown away in the background" : ""))
        }
        return lines
    }

    private static func short(_ value: Double) -> String {
        "\((value * 10).rounded() / 10)"
    }
}
