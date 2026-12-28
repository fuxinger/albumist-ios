import Foundation

/// Which photo a cover really shows. A big cover takes the first of its candidates (`SuggestionCovers`) that is sharp on
/// this iPhone, and with "iPhone-Speicher optimieren" that can be the second or third; the small places (a pin or a row of
/// the map, a row of a list) have room for one photo only and took the first, so the trip had two pictures again (second
/// review of 22.12.2026, M2). They ask here for the one its big cover showed last. Nothing is stored beyond this launch.
public struct CoverChoices: Sendable {
    private struct Choice: Sendable {
        var shown: AssetID
        var width: Double
    }

    /// By the first candidate; only covers that show another one.
    private var others: [AssetID: Choice] = [:]

    public init() {}

    /// A cover with `candidates` shows `shown`, sharp at `width` pixels. The widest cover decides: a photo that is sharp on
    /// a small card says nothing about the big one.
    public mutating func note(_ shown: AssetID, of candidates: [AssetID], width: Double) {
        guard let first = candidates.first, candidates.contains(shown) else { return }
        if let known = others[first], known.width > width { return }
        others[first] = shown == first ? nil : Choice(shown: shown, width: width)
    }

    /// The photo to show where there is room for one, out of the candidates as they are now: the big cover's, else the first one.
    /// What the big cover showed may be no candidate any more (Z519): read as a bank statement since, or taken out by the user.
    public func shown(of candidates: [AssetID]) -> AssetID? {
        guard let first = candidates.first else { return nil }
        return others[first].flatMap { candidates.contains($0.shown) ? $0.shown : nil } ?? first
    }
}
