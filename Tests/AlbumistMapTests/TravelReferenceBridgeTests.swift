import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// A159 point 4: the one count (`TravelCount`) against the Test strand's reference (`TravelReference`, made from Fuchs'
/// rules alone, without the app's code; E30-51, no gate): each case of REGEL.md section 4 and P4-R5-NEU.md section 5 put
/// into the app's inputs (the photos with their place and their spot on the map, the trips, the home), counted, and
/// compared key by key (`TravelReference.flachKern`) with the reference for the recommended answers
/// (`Antworten.empfehlung`), and once more with T1-F11 b (`Rules.flightOnBothSides`). Left out: keys that hang on an open
/// question („ungemessen“), the film's end text and the folder (unchanged, F4 a), the days of a trip (point 17,
/// `TravelReference.flachTage`). „Am Flughafen“ is the reference's word for each photo: the app judges it by the airports
/// it is given (`Rules.airports`), here the spots of those photos, and the cases are checked to need no other.
@Suite("One count against the reference (A159 point 4)")
struct TravelReferenceBridgeTests {
    /// Where the towns of the cases without a spot of their own are (rounded, from public maps), and Doha's airport for
    /// photos taken there.
    static let spots: [String: GeoCoordinate] = [
        "DE/München": at(48.137, 11.575), "DE/Berlin": at(52.520, 13.405), "DE/Hamburg": at(53.551, 9.993),
        "DE/Herrsching": at(47.999, 11.171), "DE/Rosenheim": at(47.856, 12.128), "PT/Lissabon": at(38.722, -9.139),
        "PT/Porto": at(41.158, -8.629), "ES/Sevilla": at(37.389, -5.984), "ES/Madrid": at(40.417, -3.704),
        "FR/Paris": at(48.857, 2.352), "IT/Riva del Garda": at(45.886, 10.842), "IT/Rom": at(41.903, 12.496),
        "IT/Venedig": at(45.441, 12.316), "IT/Tivoli": at(41.963, 12.798), "AT/Innsbruck": at(47.269, 11.404),
        "AT/Wien": at(48.208, 16.373), "TH/Bangkok": at(13.756, 100.502), "IR/Isfahan": at(32.652, 51.668),
        "JP/Tokio": at(35.676, 139.650), "Kosovo/Pristina": at(42.663, 21.165), "HR/Split": at(43.508, 16.440),
        "HR/Zagreb": at(45.815, 15.982), "QA/Doha": at(25.286, 51.533), "BE/Brüssel": at(50.850, 4.352),
        "CH/Bern": at(46.948, 7.447), "GR/Athen": at(37.984, 23.728), "HK/Hongkong": at(22.320, 114.170),
        "NL/Amsterdam": at(52.370, 4.900), "PR/San Juan": at(18.466, -66.106), "US/New York": at(40.713, -74.006),
        "AT/Salzburg": at(47.809, 13.055), "PT/Ponta Delgada": at(37.741, -25.675), "US/Honolulu": at(21.307, -157.858),
    ]
    /// The airports where the cases' photos at an airport are taken: Hamad International (DOH) and Haneda (HND).
    static let airports: [String: GeoCoordinate] = ["QA/Doha": at(25.273, 51.608), "JP/Tokio": at(35.549, 139.780)]

    static func at(_ latitude: Double, _ longitude: Double) -> GeoCoordinate { GeoCoordinate(latitude: latitude, longitude: longitude) }

    /// The airport of the reference's table nearest to a spot that is only near one („nur Umkreis“).
    static func airport(near spot: TravelReference.Punkt) -> TravelReference.Punkt? {
        TravelReference.orte.values.filter { $0.flughafen && !$0.nurUmkreis }.map(\.punkt)
            .min { TravelReference.entfernung($0, spot) < TravelReference.entfernung($1, spot) }
    }

    static let now = TravelReference.zeit("2026-12-17T12:00Z")

    /// The case's input as the app has it: each photo with its place (a disputed area by its name) and a spot on the map
    /// (none without a place), photos from a plane high up, the photos of a trip with its id; the trips in „Deine
    /// Reisen“ that were not answered „Nein“ nor marked „Keine Reise“ are the ones Albumist suggests (T1-F1); the
    /// homes the user set with their dates.
    static func input(_ eingabe: TravelReference.Eingabe, flightOnBothSides: Bool = true) throws -> TravelCountInput {
        var tripOf: [String: AlbumistID] = [:]
        for reise in eingabe.reisen { for id in reise.fotoIds { tripOf[id] = AlbumistID(reise.id) } }
        var facts: [AssetFacts] = []
        var altitudes: [AssetID: Double] = [:]
        var airportSpots: [GeoCoordinate] = []
        for foto in eingabe.fotos {
            let key = "\(foto.land ?? foto.gebiet ?? "?")/\(foto.ort ?? "?")"
            let spot = foto.punkt.map { at($0.breite, $0.laenge) } ?? (foto.flughafen ? airports[key] : spots[key])
            if foto.hatOrt { try #require(spot != nil, "no spot for \(key)") }
            // A town next to its airport in the cases: Salzburg, George Town, Cozumel.
            let airport = foto.nurUmkreis ? foto.punkt.flatMap(Self.airport(near:)) : nil
            if foto.flughafen, let spot = airport.map({ at($0.breite, $0.laenge) }) ?? spot { airportSpots.append(spot) }
            let place = foto.hatOrt
                ? PlaceComponents(isoCountryCode: foto.land, country: foto.land ?? foto.gebiet, locality: foto.ort,
                                  timeZoneIdentifier: foto.zone, disputedArea: foto.land == nil ? foto.gebiet : nil)
                : nil
            let asset = AssetSnapshot(id: AssetID(foto.id), kind: .image, creationDate: foto.zeitUTC, location: foto.hatOrt ? spot : nil,
                                      pixelWidth: 4032, pixelHeight: 3024)
            var fact = AssetFacts(asset: asset, place: place, placeSource: place == nil ? nil : .gpsReverseGeocoded, tripID: tripOf[foto.id],
                                  atHome: foto.zuHause, contentKnown: true)
            if place == nil { fact.timeZone = foto.zone.flatMap(TimeZone.init(identifier:)) }
            if foto.imFlugzeug { altitudes[fact.id] = 10_000 }
            facts.append(fact)
        }
        let trips = eingabe.reisen.map { reise in
            MapFixture.trip(AlbumistID(reise.id), facts.filter { tripOf[$0.id.rawValue] == AlbumistID(reise.id) })
        }
        let suggested = Set(eingabe.reisen.filter { $0.inDeineReisen && $0.warstDuDabei != .nein && !$0.keineReise }.map { AlbumistID($0.id) })
        let takenOut = Dictionary(uniqueKeysWithValues: eingabe.reisen.map { (AlbumistID($0.id), Set($0.herausgenommen.map { AssetID($0) })) })
        var rules = TravelCount.Rules()
        rules.airports = airportSpots
        rules.flightOnBothSides = flightOnBothSides
        for (foto, fact) in zip(eingabe.fotos, facts) where !foto.imFlugzeug {
            guard let spot = fact.asset.location else { continue }
            try #require(rules.isAtAirport(spot, alone: false) == foto.flughafen, "\(foto.id): „am Flughafen“ \(foto.flughafen) needs other spots")
            try #require(rules.isAtAirport(spot, alone: true) == (foto.flughafen && !foto.nurUmkreis), "\(foto.id): „nur Umkreis“ \(foto.nurUmkreis)")
        }
        return TravelCountInput(facts: facts, trips: trips, countedTrips: suggested, homeSettings: try homeSettings(eingabe.zuhause),
                                countedTransfers: eingabe.angetippteUmstiege, takenOut: takenOut, altitudes: altitudes,
                                deviceTimeZone: TimeZone(identifier: eingabe.iPhoneZone) ?? .current, now: now, rules: rules)
    }

    /// The homes as the user set them under „Dein Zuhause“, where the reference has them: the one without an end today's,
    /// from its first day, the others former homes. None: the user said nothing and Albumist found no home (A2).
    static func homeSettings(_ homes: [TravelReference.Zuhause]) throws -> HomeSettings {
        guard !homes.isEmpty else { return HomeSettings() }
        func place(_ home: TravelReference.Zuhause) throws -> HomePlace {
            HomePlace(id: AlbumistID("home-\(home.ort)-\(home.breite)"), center: at(home.breite, home.laenge),
                             components: PlaceComponents(isoCountryCode: home.land, country: home.land, locality: home.ort,
                                                         timeZoneIdentifier: home.zone))
        }
        func day(_ date: TravelReference.Ortsdatum, _ zone: String, end: Bool = false) -> Date {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: zone) ?? .gmt
            let start = calendar.date(from: DateComponents(year: date.jahr, month: date.monat, day: date.tag)) ?? .distantPast
            return end ? calendar.date(byAdding: .day, value: 1, to: start)?.addingTimeInterval(-1) ?? start : start
        }
        let today = try #require(homes.last { $0.bis == nil }, "no home today")
        let former = try homes.filter { $0.bis != nil }.map { home in
            FormerHome(place: try place(home), from: day(home.von, home.zone), until: day(home.bis ?? home.von, home.zone, end: true))
        }
        return HomeSettings(mode: .confirmed, confirmed: try place(today), confirmedFrom: day(today.von, today.zone), former: former)
    }

    /// The app's count in the reference's keys (`TravelReference.flachKern`).
    static func keys(_ count: TravelCount) -> [String: String] {
        func plain(_ key: String) -> String {
            key.hasPrefix(MapCountries.disputedPrefix) ? String(key.dropFirst(MapCountries.disputedPrefix.count)) : key
        }
        let codes = count.countryCodes.sorted()
        var keys: [String: String] = [
            "laender": codes.joined(separator: ","),
            "laenderZahl": "\(codes.count)",
            "umstieg": count.transferCountries.sorted().joined(separator: ","),
            "datenseite": count.homeCountry ?? TravelReference.keinWert,
            "reisen": "\(count.trips.count)",
            "reisenJeLand": count.countries.sorted { $0.code < $1.code }.map { "\($0.code):\($0.tripIDs.count)" }.joined(separator: ","),
            "staedte": count.towns.map { "\(plain($0.country))/\($0.name)" }.sorted().joined(separator: ","),
            "seit": count.sinceYear.map { "\($0)" } ?? TravelReference.keinWert,
            "anteil": "\(count.stateCount)/195",
            "kontinente": "\(count.continents.count)",
            "laengsteReise": count.longestTrip.map { "\($0.days)" } ?? TravelReference.keinWert,
        ]
        for trip in count.trips { keys["\(trip.id.rawValue).filmLaender"] = trip.countries.keys.sorted().joined(separator: ",") }
        return keys
    }

    /// The reference's keys that the app's count answers: those above, each trip's film countries for the trips the
    /// app counts; not what hangs on an open question.
    static func compared(_ reference: [String: String], app: [String: String]) -> [String: String] {
        reference.filter { key, value in
            guard value != TravelReference.ungemessen, key != "anteilProzent" else { return false }
            return key.hasSuffix(".filmLaender") ? app[key] != nil : !key.contains(".")
        }
    }

    @Test(arguments: TravelReference.faelle.map(\.name), [TravelReference.FrageF11.a, .b])
    func theCountIsTheReferences(_ name: String, f11: TravelReference.FrageF11) throws {
        let fall = try #require(TravelReference.faelle.first { $0.name == name })
        let checks = [TravelReference.Pruefung(name: "Fall", soll: [:])] + fall.pruefungen.filter { $0.eingabe != nil }
        var antworten = TravelReference.Antworten.empfehlung
        antworten.f11 = f11
        for check in checks {
            let eingabe = check.eingabe ?? fall.eingabe
            let reference = TravelReference.flachKern(TravelReference.rechne(eingabe, antworten).kern)
            let app = Self.keys(TravelCount.make(try Self.input(eingabe, flightOnBothSides: f11 == .a)))
            let compared = Self.compared(reference, app: app)
            #expect(compared.count >= 8, "\(name), \(check.name): only \(compared.keys.sorted()) compared")
            for (key, value) in compared.sorted(by: { $0.key < $1.key }) {
                #expect(app[key] == value, "\(name), F11 \(f11), \(check.name), \(key): app \(app[key] ?? "–"), reference \(value)")
            }
        }
    }
}
