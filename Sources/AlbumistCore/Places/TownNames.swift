import Foundation

/// Towns as Apple's lookup names them, made fit for an album name (U-03, usability review
/// 28.11.2026): in Denmark the lookup answers with the postal district, "København V" for
/// Copenhagen's west, and in Danish whatever the language. An album "København V, Mai 2023"
/// stays in Photos for good, and two districts of one city made two towns, so a trip through
/// the city could split. Elsewhere the lookup names towns in the language asked for
/// ("Lissabon", "Rom" in the UI runs), and a town keeps its name.
public enum TownNames {
    /// The letters of Danish postal districts after the town: "København K", "Aarhus C",
    /// "Odense SØ". Only in Denmark: elsewhere a capital at the end can be part of the name.
    static let danishDistricts: Set<String> = ["K", "V", "Ø", "N", "S", "C", "M", "J", "NV", "NØ", "SV", "SØ"]

    /// Danish towns whose name in German or English is another (the lookup gives the Danish one).
    static let danishExonyms: [String: (german: String, english: String)] = [
        "København": ("Kopenhagen", "Copenhagen")
    ]

    /// `place` with its town named as an album should name it; everything else as it is.
    public static func named(_ place: PlaceComponents, language: TitleLanguage) -> PlaceComponents {
        guard place.isoCountryCode?.uppercased() == "DK", let town = place.locality else { return place }
        var name = town
        if let space = town.lastIndex(of: " ") {
            let district = String(town[town.index(after: space)...])
            let base = String(town[..<space]).trimmingCharacters(in: .whitespaces)
            if danishDistricts.contains(district), !base.isEmpty { name = base }
        }
        if let exonym = danishExonyms[name] { name = language == .german ? exonym.german : exonym.english }
        var result = place
        result.locality = name
        return result
    }
}
