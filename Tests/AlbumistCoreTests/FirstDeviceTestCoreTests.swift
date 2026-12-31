import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Suggestions seen on the first real iPhone (Fuchs, 15.11.): two "Deutschland", 44
/// "Häufiger Ort N" without a name, and the same cover picture on many suggestions.
@Suite("First device test: suggestions")
struct FirstDeviceTestCoreTests {
    func engine(_ configure: (inout OrganizationSettings) -> Void = { _ in }) -> ProposalEngine {
        var s = OrganizationSettings()
        s.titleLanguage = .german
        configure(&s)
        return ProposalEngine(settings: s, calendar: Fixture.calendar)
    }

    func facts(_ count: Int, from start: Int, _ place: PlaceComponents) -> [AssetFacts] {
        (0..<count).map { i in
            let asset = AssetSnapshot(id: AssetID(String(format: "a-%05d", start + i)), kind: .image,
                                      creationDate: Fixture.date("2026-03-01").addingTimeInterval(Double(start + i) * 3600),
                                      location: Fixture.Places.munichHome)
            return AssetFacts(asset: asset, place: place, placeSource: .gpsReverseGeocoded)
        }
    }

    /// Everyday photos in Austria: Germany is a country visited, not where the user lives
    /// (that country gets no album of its own).
    var livingInAustria: [AssetFacts] {
        facts(250, from: 1_000, PlaceComponents(isoCountryCode: "AT", country: "Österreich", administrativeArea: "Wien", locality: "Wien"))
    }

    @Test func aCountryWithAndWithoutItsCodeIsOneSuggestion() {
        let withCode = facts(40, from: 0, PlaceComponents(isoCountryCode: "DE", country: "Deutschland"))
        let withoutCode = facts(12, from: 100, PlaceComponents(country: "Deutschland"))
        let proposals = engine { $0.enabledAreas = [.places]; $0.places.includesCountries = true }
            .proposals(for: AnalysisSnapshot(facts: withCode + withoutCode + livingInAustria))
        let germany = proposals.filter { $0.title == "Deutschland" }
        #expect(germany.count == 1)
        #expect(germany.first?.assetIDs.count == 52)
        // The larger group keeps its id, so a decision made before stays with it.
        #expect(germany.first?.id == .stable("place", "country:de"))
        #expect(germany.first?.placeKeys.first == PlaceKey(level: .country, path: "de"))
    }

    /// Two towns of one name stay two suggestions, told apart by their region (I-11, 2.12.2026:
    /// never one name twice in one area).
    @Test func townsOfTheSameNameStaySeparate() {
        let a = facts(20, from: 0, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Bayern", locality: "Neustadt"))
        let b = facts(20, from: 100, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", administrativeArea: "Hessen", locality: "Neustadt"))
        let proposals = engine { $0.enabledAreas = [.places]; $0.places.levels = [.country, .locality] }
            .proposals(for: AnalysisSnapshot(facts: a + b + livingInAustria))
        let towns = proposals.filter { $0.title.hasPrefix("Neustadt") }
        #expect(Set(towns.map(\.title)) == ["Neustadt (Bayern)", "Neustadt (Hessen)"])
        #expect(towns.allSatisfy { $0.assetIDs.count == 20 })
    }

    @Test func onlyTheMostVisitedUnnamedPlacesAreOfferedAndNamedByTown() {
        var places: [FrequentPlace] = []
        var all: [AssetFacts] = []
        for i in 0..<12 {
            let town = i < 3 ? "München" : "Augsburg"
            let members = facts(6, from: i * 10, PlaceComponents(isoCountryCode: "DE", country: "Deutschland", locality: town))
            all += members
            places.append(FrequentPlace(id: .stable("fp", "\(i)"), centroid: Fixture.Places.munichHome, radiusMeters: 50,
                                        assetIDs: members.map(\.id), distinctDays: 20 - i,
                                        firstDate: Fixture.date("2026-01-01"), lastDate: Fixture.date("2026-03-01"), userName: nil))
        }
        // A place the user named is always kept, even far down the list.
        places[11].userName = "Garten"
        let proposals = engine { $0.enabledAreas = [.frequentPlaces] }
            .proposals(for: AnalysisSnapshot(facts: all, frequentPlaces: places))
        #expect(proposals.count == ProposalEngine.maxUnnamedFrequentPlaces + 1)
        #expect(proposals.contains { $0.title == "Garten" && !$0.requiresUserName })
        let titles = Set(proposals.map(\.title))
        #expect(titles.isSuperset(of: ["Häufiger Ort in München", "Häufiger Ort in München 2", "Häufiger Ort in München 3",
                                       "Häufiger Ort in Augsburg", "Häufiger Ort in Augsburg 2"]))
        #expect(proposals.filter { $0.title != "Garten" }.allSatisfy { $0.requiresUserName && $0.isSensitive })
    }

    @Test func overlappingSuggestionsGetTheirOwnCover() {
        let ids = Set((0..<200).map { AssetID(String(format: "a-%05d", $0)) })
        let covers = (0..<20).compactMap { i in
            AlbumProposal(id: .stable("p", "\(i)"), kind: .frequentPlace, title: "\(i)", assetIDs: ids).coverAssetID
        }
        #expect(covers.count == 20)
        #expect(Set(covers).count >= 15)
        // The same in every run.
        let again = AlbumProposal(id: .stable("p", "3"), kind: .frequentPlace, title: "3", assetIDs: ids).coverAssetID
        #expect(again == covers[3])
        #expect(covers.allSatisfy { ids.contains($0) })
    }
}

@Suite("First device test: flight bookings")
struct FlightDetectionTests {
    let classifier = ScreenshotClassifier()

    @Test func realBookingsAndBoardingPassesAreFlights() {
        let pass = classifier.classify(text: "Lufthansa Boarding Pass\nFlight LH 1234\nGate B12 Seat 14A\nDeparture 10:35\nTerminal 2")
        #expect(pass.categories[.flight] == .likely)
        let booking = classifier.classify(text: "Ihre Flugbuchung\nBuchungscode X7K2LM\nMUC → BCN\nAbflug 06:15 Ankunft 08:20")
        #expect(booking.categories[.flight] != nil)
        let ryanair = classifier.classify(text: "Ryanair\nFR 8471 Memmingen – London Stansted\nSitzplatz 17C")
        #expect(ryanair.categories[.flight] != nil)
    }

    /// A boarding pass with nothing but „Bordkarte“ and its route, or its number, is a flight (Z836).
    @Test(arguments: ["Bordkarte\nMUC → BCN\n14A", "Boarding pass\nLH 1234", "Buchungscode X7K2LM\nAbflug 06:15 Ankunft 08:20",
                      "E-Ticket\nEW 584\nSitzplatz 12C"])
    func aBoardingPassWithFewWordsIsAFlight(text: String) {
        #expect(classifier.classify(text: text).categories[.flight] != nil)
    }

    /// Bookings of airlines the app has no name for, or whose name is an ordinary word: a booking reference and an airport (Z836).
    @Test(arguments: [
        "KLM\nBooking reference X7K9PQ\nDeparture 10:45 Gate D12\nBoarding 10:15 Terminal 2 Seat 14A\nAmsterdam Schiphol",
        "SWISS\nBuchungscode ABC123\nGate A52 Boarding 09:10\nSitzplatz 12F\nFlughafen Zürich",
        "Austrian e-ticket 257 1234567890\nDeparture Vienna Airport 07:15\nArrival Barcelona Airport 09:35 Terminal 3",
        "Discover Airlines\nBuchungscode QWERTZ\nFrankfurt Flughafen Terminal 1\nAnkunft 14:20 Gepäck 23 kg",
        "Check-in schließt 10:20\nGate B12 Boarding 10:50 Terminal 2",
        "Vueling\nBooking reference ZX12CV\nTerminal 1 Gate C40 Seat 21C\nBaggage 1 x 23 kg",
        "British Airways\nBooking reference ABC123\nLondon Heathrow Airport Terminal 5\nDeparture 18:05",
        "Air France\nBooking reference ABC123\nParis Airport Terminal 2F\nDeparture 18:05 Seat 3A",
        "Your trip\nBooking reference ABC123\nKLM Amsterdam Airport\nBaggage included",
        "Turkish Airlines\nBuchungscode ABC123\nIstanbul Airport Gate F9 Boarding 21:40",
        "Norwegian\nBooking reference ABC123\nOslo Airport Boarding 12:10 Gate 31",
    ])
    func aBookingWithAnAirportIsAFlight(text: String) {
        #expect(classifier.classify(text: text).categories[.flight] != nil)
    }

    /// Hotels, trains and concerts have a booking reference, an arrival and a seat too (Z836: they went into the flights' album).
    @Test(arguments: ["Hotel Musterhof\nBooking reference 48213\nArrival 12 May\nDeparture 15 May", "Ihre Buchung\nBuchungscode QX81\nAnkunft ab 15 Uhr",
                      "Hotel am Flughafen\nBuchungscode QX81\nAnkunft 12. Mai", "Fahrkarte\nBuchungscode QX81\nSitzplatz 45 Ankunft 12:10",
                      "E-Ticket Konzert\nSitzplatz 12 Reihe 4", "Check-in schließt um 22 Uhr\nAnkunft 12. Mai",
                      "Fähre\nBordkarte\nBuchungscode ABC123\nKabine 7012 Deck 7"])
    func aHotelATrainAndAConcertAreNoFlights(text: String) {
        #expect(classifier.classify(text: text).categories[.flight] == nil)
    }

    @Test func everydayScreenshotsAreNotFlights() {
        let samples = [
            "Einstellungen\nFlugmodus\nWLAN\nBluetooth\nMobilfunk",          // Settings
            "Flugmodus  WLAN  Bluetooth  Taschenlampe  Timer",               // Control Center
            "Unser Ausflug an den Mustersee war super! Ankunft gegen 18 Uhr", // chat
            "Navigate to the main gate, then turn left",                      // directions
            "Snowboarding Kurs ab 89 € – jetzt buchen",                       // offer
            "Onboarding abgeschlossen. Willkommen!",                          // app
            "Terminal\n$ git status\nOn branch main",                         // Mac terminal
            "Abfahrt 10:35 Gleis 7 ICE 523 Ankunft 12:10",                    // train
        ]
        for text in samples {
            #expect(classifier.classify(text: text).categories[.flight] == nil, "\(text)")
        }
    }
}
