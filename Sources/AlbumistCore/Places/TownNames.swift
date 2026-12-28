import Foundation

/// Towns as Apple's lookup names them, made fit for an album name (U-03, usability review
/// 28.11.2026): in Denmark the lookup answers with the postal district, "København V" for
/// Copenhagen's west. An album "København V, Mai 2023" stays in Photos for good, and two
/// districts of one city were two towns, so a trip through the city could split. The district
/// letters go; the town keeps Apple's (Danish) name in every language, so its key, and with it
/// the ids of its suggestions and the user's decisions on them, stays when the language of
/// album names changes (second check, Fable: a translated "Kopenhagen" made the key depend on
/// the language). "Kopenhagen"/"Copenhagen" would need a key of its own, as regions have
/// (`administrativeAreaKey`): list "Später / 1.1".
public enum TownNames {
    /// The letters of postal districts after a Danish town: "København K", "Aarhus C",
    /// "Odense SØ". Not "J" (Jylland) or "F" (Falster): those tell apart towns of one name
    /// ("Viby J", "Nykøbing F"). "M" only in Odense: elsewhere it is Mors ("Nykøbing M").
    static let danishDistricts: Set<String> = ["K", "V", "Ø", "N", "S", "C", "NV", "NØ", "SV", "SØ"]
    static let odenseOnly: Set<String> = ["M"]
    /// Raised when the rule changes: stored places are named again once (`AnalysisPipeline`).
    public static let version = 1

    /// `place` with its town named as an album should name it; everything else as it is.
    public static func named(_ place: PlaceComponents) -> PlaceComponents {
        guard place.isoCountryCode?.uppercased() == "DK", let town = place.locality,
              let space = town.lastIndex(of: " ") else { return place }
        let district = String(town[town.index(after: space)...])
        let base = String(town[..<space]).trimmingCharacters(in: .whitespaces)
        guard !base.isEmpty, danishDistricts.contains(district) || (base == "Odense" && odenseOnly.contains(district)) else {
            return place
        }
        var result = place
        result.locality = base
        result.localityKey = nil
        return result
    }
}
