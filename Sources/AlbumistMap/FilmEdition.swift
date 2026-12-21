import Foundation

/// Which trip film the app plays. Since Fuchs 18.12.2026 (E30-94: „Neuer Film wird Standard“) every trip plays the new
/// film on the satellite map; today's film stays only as the calm version with Reduce Motion. Before (E30-42, 4.12.2026)
/// the new film was behind a hidden switch.
public enum FilmEdition: String, Codable, Hashable, Sendable, CaseIterable {
    /// Today's film (Build 58's flights, landing at 3.8 km, the line the map draws with its pen): since E30-94 only the
    /// calm version with Reduce Motion.
    case today
    /// The new film of the film review (4.12.2026, „Gesamtfilm“), directed from the trip's own data (`FilmDirection`):
    /// since E30-94 the film of every trip.
    case journey
}

/// The map under the new film: Apple's drawn map, muted and light, or its satellite map. Fuchs chose the satellite map
/// (18.12.2026, with E30-94); the drawn one stays for the Mac proofs (`FilmMap.drawnForProof`).
public enum FilmMapLook: String, Codable, Hashable, Sendable, CaseIterable {
    case drawn
    case satellite
}
