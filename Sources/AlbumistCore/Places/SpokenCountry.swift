import Foundation

/// The ways a country is said in a sentence to Siri: "aus Italien", but "aus der Schweiz" and "from the US" (A217, E30-151). The name on
/// screen alone ("Vereinigte Staaten") is one nobody says there, and Siri compares what she heard with these.
public enum SpokenCountry {
    /// - Parameters:
    ///   - code: its ISO code; `name`: as the screens show it, always the first.
    ///   - language: "de" or "en"; for every other language only the name.
    public static func forms(of code: String, name: String, language: String) -> [String] {
        let more: [String] = switch language {
        case "de": german[code.uppercased()] ?? []
        case "en": english[code.uppercased()] ?? []
        default: []
        }
        return ([name] + more).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// After "aus" and "in", as far as it differs from the name.
    static let german: [String: [String]] = [
        "AE": ["den Vereinigten Arabischen Emiraten", "die Vereinigten Arabischen Emirate", "den Emiraten", "die Emirate"],
        "BS": ["den Bahamas", "die Bahamas"], "CD": ["dem Kongo", "den Kongo"], "CH": ["der Schweiz", "die Schweiz"],
        "CI": ["der Elfenbeinküste", "die Elfenbeinküste"], "CZ": ["Tschechien", "der Tschechischen Republik", "die Tschechische Republik"],
        "DO": ["der Dominikanischen Republik", "die Dominikanische Republik"],
        "GB": ["Großbritannien", "England", "Schottland", "Wales"], "HK": ["Hongkong"], "IQ": ["dem Irak", "den Irak"],
        "IR": ["dem Iran", "den Iran"], "LB": ["dem Libanon", "den Libanon"], "MD": ["Moldawien", "der Republik Moldau", "die Republik Moldau"],
        "MN": ["der Mongolei", "die Mongolei"], "MO": ["Macau"], "MV": ["den Malediven", "die Malediven"],
        "NL": ["den Niederlanden", "die Niederlande", "Holland"], "OM": ["dem Oman", "den Oman"], "PH": ["den Philippinen", "die Philippinen"],
        "SC": ["den Seychellen", "die Seychellen"], "SK": ["der Slowakei", "die Slowakei"], "SN": ["dem Senegal", "den Senegal"],
        "TR": ["der Türkei", "die Türkei"], "UA": ["der Ukraine", "die Ukraine"],
        "US": ["den USA", "die USA", "den Vereinigten Staaten", "die Vereinigten Staaten", "Amerika"],
        "VA": ["dem Vatikan", "den Vatikan"], "YE": ["dem Jemen", "den Jemen"]
    ]

    static let english: [String: [String]] = [
        "AE": ["the United Arab Emirates", "the UAE", "the Emirates"], "BS": ["the Bahamas"], "CZ": ["the Czech Republic", "Czechia"],
        "DO": ["the Dominican Republic"], "GB": ["the United Kingdom", "the UK", "Great Britain", "England", "Scotland", "Wales"],
        "HK": ["Hong Kong"], "MO": ["Macau"], "MV": ["the Maldives"], "NL": ["the Netherlands", "Holland"], "PH": ["the Philippines"],
        "SC": ["the Seychelles"], "TR": ["Turkey"], "US": ["the United States", "the US", "the USA", "America"], "VA": ["the Vatican"]
    ]
}
