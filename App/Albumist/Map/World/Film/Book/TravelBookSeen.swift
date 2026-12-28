import Foundation
import AlbumistCore

/// Which trips' films have begun with the whole album: the next time the short version plays (Fuchs 23.12.2026: „beim nächsten Ansehen eine
/// kurze Fassung“). "Nochmal" at the film's end plays the whole album again (E30-147, Fuchs 24.12.2026: „Wie spiele ich nochmal das volle
/// Reise Video“). Only on this iPhone, only the trips' own numbers.
@MainActor
enum TravelBookSeen {
    private static let key = "film.albumSeen"
    /// The last so many trips.
    private static let most = 300

    static func contains(_ trip: AlbumistID) -> Bool { seen.contains(trip.rawValue) }

    static func insert(_ trip: AlbumistID) {
        guard !contains(trip) else { return }
        UserDefaults.standard.set(Array((seen + [trip.rawValue]).suffix(most)), forKey: key)
    }

    /// The next film of this trip begins with the whole album again.
    static func forget(_ trip: AlbumistID) {
        guard contains(trip) else { return }
        UserDefaults.standard.set(seen.filter { $0 != trip.rawValue }, forKey: key)
    }

    static func forget() { UserDefaults.standard.removeObject(forKey: key) }

    private static var seen: [String] { UserDefaults.standard.stringArray(forKey: key) ?? [] }
}
