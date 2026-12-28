#if ALBUMIST_OWNER
import Foundation

/// The ground under the sample film (A244, Fuchs 28.12.2026, E30-186).
enum OwnWorldLook: String, CaseIterable, Codable, Sendable {
    /// Apple's map, as in every film.
    case apple
    /// Our own landscape, seen through the same lens.
    case own
    /// The same landscape with the wide view its page makes of the film's camera (`welt.fahrt`, `blick: 'weit'`).
    case wide

    /// The page's word for the view.
    var view: String { self == .wide ? "weit" : "heute" }
}
#endif
