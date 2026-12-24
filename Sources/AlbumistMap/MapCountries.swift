import Foundation
import AlbumistCore

/// The keys and the order of the visited countries of "Deine Welt" (concept §5). Which countries and towns count says the
/// one count (`TravelCount`).
public enum MapCountries {
    /// `countries` by first visit, then code: the order of the passport's stamps, of "Neu: …" and
    /// of the ordinals of "Neues Land". A total order, whatever order they come in.
    static func inFirstVisitOrder(_ countries: [MapCountry]) -> [MapCountry] {
        countries.sorted { ($0.firstVisit, $0.code) < ($1.firstVisit, $1.code) }
    }

    /// The prefix of a disputed area's key, as the atlas writes it (`TravelAtlas.disputedPrefix`).
    static let disputedPrefix = "disputed-"

    /// A place's country code, or "disputed-<id>" in a disputed area (no code there), as the
    /// atlas keys it (`TravelAtlas.countryKey`).
    static func countryKey(of place: PlaceComponents) -> String? {
        if let code = isoCode(place.isoCountryCode) { return code }
        guard let area = place.disputedArea, !area.isEmpty else { return nil }
        return disputedPrefix + area
    }

    /// An ISO code in upper case (a place made through `PlaceComponents.init` already has it so,
    /// a decoded one may not), or `nil` for no code, an empty one or a disputed area's key.
    static func isoCode(_ code: String?) -> String? {
        guard let code, !code.isEmpty, !code.hasPrefix(disputedPrefix) else { return nil }
        return code.utf8.contains(where: { (UInt8(ascii: "a")...UInt8(ascii: "z")).contains($0) }) ? code.uppercased() : code
    }
}
