import SwiftUI
import AlbumistCore
import AlbumistMap

/// The words of the passport that stand in more than one place: on its pages, in the lists behind its numbers, for VoiceOver.
@MainActor
enum PassportWords {
    static func stamp(_ country: Passport.Country) -> Text {
        let month = country.firstMonth.formatted(.dateTime.month(.wide).year())
        return Text("\(PassportStyle.countryName(country.code)), erster Besuch \(month)")
    }

    /// „2 Reisen · 16 Tage · 5 Orte“.
    static func facts(_ country: Passport.Country) -> String {
        if country.isStopover { return String(localized: "Du hast es mitgezählt, obwohl du nur umgestiegen bist.") }
        let towns = country.towns.count, trips = country.tripIDs.count
        // Counted by the user's yes though no trip led there: its days alone.
        return [trips == 0 ? nil : String(localized: "\(trips) Reisen"), String(localized: "\(country.days) Tage"),
                towns == 0 ? nil : String(localized: "\(towns) \(towns.formatted()) Orte")].compactMap { $0 }.joined(separator: " · ")
    }

    /// Why the passport asks about a country instead of counting it.
    static func why(_ country: TravelCount.OpenCountry) -> Text {
        switch country.reason {
        case .planes: Text("Hier bist du nur umgestiegen. Das zählt nicht als bereistes Land, außer du möchtest es.")
        case .few: Text("Von hier gibt es Fotos, aber das Land zählt noch nicht mit. Warst du hier?")
        case .water: Text("Diese Fotos sind auf dem Wasser entstanden, deshalb zählt das Land noch nicht mit. Warst du hier?")
        }
    }

    /// Under the big number, which stands there on its own: one word, as in the draft, so what follows keeps its place (with "im Pass" the
    /// line broke, and "Zuhause" lay on "Kontinente"; Mac run 51079186577). Four texts: Xcode takes no plural that leaves its number out.
    static func unit(_ number: Int, trips: Bool) -> String {
        if trips { return number == 1 ? String(localized: "Reise") : String(localized: "Reisen") }
        return number == 1 ? String(localized: "Land") : String(localized: "Länder")
    }

    /// Six towns and how many more; seven stand there whole.
    static func towns(_ country: Passport.Country) -> String {
        let towns = country.towns
        guard towns.count > 7 else { return towns.joined(separator: " · ") }
        return (towns.prefix(6) + [String(localized: "und \(towns.count - 6) weitere")]).joined(separator: " · ")
    }

    /// „8.“, in English „8th“.
    static func ordinal(_ number: Int) -> String {
        let format = NumberFormatter()
        format.numberStyle = .ordinal
        format.locale = Locale(identifier: Bundle.main.preferredLocalizations.first ?? "de")
        return format.string(from: number as NSNumber) ?? "\(number)."
    }

    static var lightHint: Text {
        UIAccessibility.isReduceMotionEnabled ? Text("Tippe aufs Bild: dein Foto in Farbe") : Text("Finger aufs Bild halten: dein Foto in Farbe")
    }

    /// A page's name in the bar, for the way back and for VoiceOver.
    static func title(_ page: Passport.Page) -> String {
        switch page {
        case .overview: String(localized: "Übersicht")
        case .map: String(localized: "Weltkarte")
        case .stamps: String(localized: "Stempel")
        case .country(let code): PassportStyle.countryName(code)
        case .next: String(localized: "Noch frei")
        }
    }
}
