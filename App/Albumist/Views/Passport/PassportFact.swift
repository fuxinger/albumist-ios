import SwiftUI
import AlbumistCore
import AlbumistMap

/// A number of the overview with its name; a tap shows what stands behind it. On the page, and as rows at the accessibility sizes.
@MainActor
struct PassportFact: Identifiable {
    var id: Int
    var name: Text
    var value: String
    var action: PassportAction?
    var hint = Text(verbatim: "")

    /// All years, or one: „Mein Reisejahr“. On a shared picture no trip is named, a trip's name can be a place. `names`: the trips' names as
    /// their cards show them (`PassportTrip.names`), never the town with the most photos, which named no trip anywhere else (A229).
    static func make(_ passport: Passport, year: Int?, isShared: Bool = false, names: [AlbumistID: String] = [:]) -> [PassportFact] {
        let shown = passport.overview(year: year)
        let trips = PassportFact(id: 0, name: Text("Reisen"), value: shown.tripCount.formatted(), action: .trips, hint: Text("Zeigt die Reisen"))
        let places = PassportFact(id: 1, name: Text("Orte"), value: shown.townCount.formatted(), action: .places, hint: Text("Zeigt die Orte"))
        if passport.countries.isEmpty { return shown.townCount > 0 ? [trips, places] : [trips] }
        if year != nil {
            let new = shown.newCountryCodes
            let words = new.isEmpty ? String(localized: "kein neues Land") : new.count == 1 ? PassportStyle.countryName(new[0])
                : String(localized: "\(new.count) neue Länder")
            return [trips, PassportFact(id: 2, name: Text("Reisetage"), value: shown.days.formatted(), action: .trips, hint: Text("Zeigt die Reisen")),
                    PassportFact(id: 3, name: Text("Fotos"), value: shown.photoCount.formatted(), action: .trips, hint: Text("Zeigt die Reisen")),
                    PassportFact(id: 4, name: Text("Neu im Pass"), value: words, action: new.isEmpty ? nil : new.count == 1 ? .country(new[0]) : .countries,
                          hint: Text("Zeigt die Länder"))]
        }
        let states = String(localized: "\(shown.stateCount.formatted()) von \(WorldStates.codes.count.formatted())")
        let continents = String(localized: "\(shown.continents.count.formatted()) von \(7.formatted())")
        var fields = [PassportFact(id: 5, name: Text("Länder der Welt"), value: states, action: .map, hint: Text("Zeigt die Weltkarte")),
                      PassportFact(id: 6, name: Text("Kontinente"), value: continents, action: .continents, hint: Text("Zeigt die Kontinente"))]
        // Without a word from Apple about the places there are none to count; the days are always known.
        fields.append(shown.townCount > 0 ? places
            : PassportFact(id: 2, name: Text("Reisetage"), value: shown.days.formatted(), action: .trips, hint: Text("Zeigt die Reisen")))
        fields.append(trips)
        if isShared {
            for (index, name) in [(0, Text("Erstes Land")), (passport.countries.count - 1, Text("Neuestes Land"))] {
                let country = passport.countries[index]
                let when = "\(PassportStyle.shortCountryName(country.code)) · \(country.firstDay.year)"
                fields.append(PassportFact(id: 7 + fields.count, name: name, value: when))
            }
        } else {
            func named(_ trip: Passport.NamedTrip) -> String { names[trip.id] ?? trip.place }
            if let trip = shown.longestTrip {
                fields.append(PassportFact(id: 7, name: Text("Längste Reise"), value: "\(named(trip)) · " + String(localized: "\(trip.days) Tage"),
                                    action: .trip(trip.id), hint: Text("Öffnet die Reise")))
            }
            if let trip = shown.mostPhotographedTrip {
                fields.append(PassportFact(id: 8, name: Text("Fotoreichste Reise"),
                                    value: "\(named(trip)) · " + String(localized: "\(trip.photos) \(trip.photos.formatted()) Fotos"),
                                    action: .trip(trip.id), hint: Text("Öffnet die Reise")))
            }
        }
        return fields
    }
}
