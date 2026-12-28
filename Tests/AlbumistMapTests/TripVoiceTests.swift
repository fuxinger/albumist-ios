import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// "Siri, spiel meinen Film aus Italien" (A217, E30-151): which trip is meant, when she asks back, what she says when nothing opens. The app's
/// part is read by `TripVoiceSourceTests`.
@Suite("Trips and films with Siri")
struct TripVoiceTests {
    static let german = Locale(identifier: "de_DE"), english = Locale(identifier: "en_US")

    static func day(_ text: String) -> Int {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        return LocalDay(year: 2001, month: 1, day: 1).days(to: LocalDay(year: parts[0], month: parts[1], day: parts[2]))
    }

    static func trip(_ id: String, _ title: String, _ first: String, _ last: String, main: String? = nil, also: Set<String> = [],
                     places: [String] = []) -> SpokenTrip {
        SpokenTrip(id: AlbumistID(id), title: title, days: day(first)...day(last), photos: 120, mainCountry: main,
                   countries: also.union(main.map { [$0] } ?? []), places: places)
    }

    static let rome = trip("rome", "Rom 2024", "2024-07-03", "2024-07-10", main: "IT", places: ["Italien", "Rom", "Tivoli"])
    static let tuscany = trip("tuscany", "Toskana 2025", "2025-07-20", "2025-08-02", main: "IT", places: ["Italien", "Siena", "Florenz"])
    static let alps = trip("alps", "Zürich, März 2025", "2025-03-01", "2025-03-05", main: "CH", also: ["IT"], places: ["Schweiz", "Zürich", "Italien"])
    static let kyoto = trip("kyoto", "Kyoto, Oktober 2024", "2024-10-02", "2024-10-16", main: "JP", places: ["Japan", "Kyoto"])
    static func ids(_ names: String...) -> Set<AlbumistID> { Set(names.map { AlbumistID($0) }) }
    static let all = [rome, kyoto, tuscany, alps]

    static func input(_ trips: [SpokenTrip] = all, films: Set<AlbumistID>? = Set(all.map(\.id)), change: (inout TripVoice.Input) -> Void = { _ in })
        -> TripVoice.Input {
        var input = TripVoice.Input(isSetUp: true, access: .full, analysedOnce: true, knowsTrips: true, mapIsOn: true, films: films, trips: trips)
        change(&input)
        return input
    }

    // MARK: Which trip

    @Test func oneTripThereOpensAtOnce() {
        #expect(TripVoice.step(for: .country("JP"), film: true, Self.input()) == .go(Self.kyoto))
        #expect(TripVoice.step(for: .country("jp"), film: false, Self.input()) == .go(Self.kyoto))
    }

    /// Two summers in Italy: she asks, the newest first, and not for the trip to Zurich that only came through.
    @Test func twoTripsThereAreAsked() {
        #expect(TripVoice.step(for: .country("IT"), film: true, Self.input()) == .ask([Self.tuscany, Self.rome]))
        #expect(TripVoice.step(for: .country("IT"), film: false, Self.input([Self.alps, Self.kyoto])) == .go(Self.alps))
    }

    /// Only one of the two plays as a film: nothing to ask. The trip itself is still asked for.
    @Test func aFilmIsOnlyAskedAmongTripsWithOne() {
        let input = Self.input(films: Self.ids("rome", "kyoto"))
        #expect(TripVoice.step(for: .country("IT"), film: true, input) == .go(Self.rome))
        #expect(TripVoice.step(for: .country("IT"), film: false, input) == .ask([Self.tuscany, Self.rome]))
        #expect(TripVoice.step(for: .any, film: true, input) == .ask([Self.kyoto, Self.rome]))
    }

    /// The last film is that of the newest trip with one; the last trip is the last trip.
    @Test func theLatest() {
        let input = Self.input(films: Self.ids("rome", "kyoto"))
        #expect(TripVoice.step(for: .latest, film: false, input) == .go(Self.tuscany))
        #expect(TripVoice.step(for: .latest, film: true, input) == .go(Self.kyoto))
        #expect(TripVoice.step(for: .latest, film: true, Self.input(films: nil)) == .go(Self.tuscany))
    }

    /// The trip that ended last, also when a longer one began before; the same days: always in the same order.
    @Test func theNewestIsTheOneThatEndedLast() {
        let long = Self.trip("long", "Asien", "2025-01-01", "2025-09-01"), short = Self.trip("short", "Prag", "2025-08-01", "2025-08-04")
        let twin = Self.trip("a", "Prag", "2025-08-01", "2025-08-04")
        for trips in [[long, short, twin], [twin, short, long], [short, long, twin]] {
            #expect(TripVoice.step(for: .any, film: false, Self.input(trips)) == .ask([long, twin, short]))
        }
    }

    @Test func manyTripsAreAskedByName() {
        let many = (1...13).map { Self.trip("t\($0)", "Reise \($0)", "20\($0 + 10)-05-01", "20\($0 + 10)-05-09", main: "DK") }
        #expect(TripVoice.step(for: .any, film: false, Self.input(many)) == .askForName)
        guard case .ask(let twelve) = TripVoice.step(for: .any, film: false, Self.input(Array(many.dropLast()))) else {
            Issue.record("twelve are listed")
            return
        }
        #expect(twelve.count == 12)
        // With the country said the list is what was asked for, however long.
        guard case .ask(let there) = TripVoice.step(for: .country("DK"), film: false, Self.input(many)) else {
            Issue.record("all trips to the country are listed")
            return
        }
        #expect(there.count == 13)
    }

    @Test func thePickedTrip() {
        #expect(TripVoice.step(for: .trip(AlbumistID("rome")), film: true, Self.input()) == .go(Self.rome))
        // Deleted, or put together with another one, since the shortcut was made.
        #expect(TripVoice.step(for: .trip(AlbumistID("gone")), film: true, Self.input()) == .refuse(.tripIsGone))
        #expect(TripVoice.step(for: .trip(nil), film: false, Self.input()) == .refuse(.tripIsGone))
        #expect(TripVoice.step(for: .trip(AlbumistID("rome")), film: true, Self.input(films: Self.ids("kyoto"))) == .refuse(.noFilm(of: "Rom 2024")))
        // Which trips play was not known in time: the trip's page finds out.
        #expect(TripVoice.step(for: .trip(AlbumistID("rome")), film: true, Self.input(films: nil)) == .go(Self.rome))
    }

    /// "Nicht jetzt" on a trip: no list and no question proposes it, but asked for by name, country or shortcut it is there.
    @Test func aTripSetAsideOnlyOnRequest() {
        var aside = Self.tuscany
        aside.isSetAside = true
        let trips = [Self.rome, aside, Self.kyoto]
        #expect(TripVoice.step(for: .latest, film: false, Self.input(trips)) == .go(Self.kyoto))
        #expect(TripVoice.step(for: .any, film: true, Self.input(trips)) == .ask([Self.kyoto, Self.rome]))
        #expect(TripVoice.step(for: .country("IT"), film: true, Self.input(trips)) == .go(Self.rome))
        #expect(TripVoice.step(for: .country("IT"), film: true, Self.input([aside, Self.kyoto])) == .go(aside))
        #expect(TripVoice.step(for: .trip(aside.id), film: true, Self.input(trips)) == .go(aside))
        #expect(TripVoice.trips(named: "Toskana", among: trips, locale: Self.german) == [aside])
        #expect(SpokenTrip.proposed([aside]) == [aside])
    }

    // MARK: What stands in the way

    struct Obstacle: Sendable, CustomTestStringConvertible {
        var testDescription: String
        var film: TripVoice.Refusal?, trip: TripVoice.Refusal?
        var change: @Sendable (inout TripVoice.Input) -> Void
    }

    static let obstacles = [
        Obstacle(testDescription: "not set up", film: .notSetUp, trip: .notSetUp) { $0.isSetUp = false; $0.access = .notDetermined; $0.trips = [] },
        Obstacle(testDescription: "no access", film: .noAccess, trip: .noAccess) { $0.access = .denied },
        Obstacle(testDescription: "restricted", film: .noAccess, trip: .noAccess) { $0.access = .restricted },
        Obstacle(testDescription: "limited access", film: .filmNeedsFullAccess, trip: nil) { $0.access = .limited },
        Obstacle(testDescription: "no online places", film: .filmNeedsTheMap, trip: nil) { $0.mapIsOn = false; $0.films = nil },
        Obstacle(testDescription: "first analysis runs", film: .notAnalysed, trip: .notAnalysed) {
            $0.analysedOnce = false; $0.knowsTrips = false; $0.trips = []
        },
        Obstacle(testDescription: "first analysis paused, trips there", film: .notAnalysed, trip: nil) { $0.analysedOnce = false },
        Obstacle(testDescription: "first analysis paused, no trips", film: .notAnalysed, trip: .notAnalysed) { $0.analysedOnce = false; $0.trips = [] },
        Obstacle(testDescription: "made anew", film: .tripsAreBeingMade, trip: .tripsAreBeingMade) { $0.knowsTrips = false },
        Obstacle(testDescription: "no trips", film: .noTrips, trip: .noTrips) { $0.trips = [] },
        Obstacle(testDescription: "no film at all", film: .noFilms, trip: nil) { $0.films = [] },
    ]

    @Test(arguments: obstacles)
    func whatStandsInTheWay(_ obstacle: Obstacle) {
        let input = Self.input(change: obstacle.change)
        for (film, refusal) in [(true, obstacle.film), (false, obstacle.trip)] {
            let step = TripVoice.step(for: .any, film: film, input)
            if let refusal { #expect(step == .refuse(refusal), "film \(film)") } else {
                #expect(step == .ask([Self.tuscany, Self.alps, Self.kyoto, Self.rome]), "film \(film)")
            }
        }
    }

    @Test func noTripAndNoFilmThere() {
        #expect(TripVoice.step(for: .country("FR"), film: true, Self.input()) == .refuse(.noTripTo(country: "FR")))
        #expect(TripVoice.step(for: .country("IT"), film: true, Self.input(films: Self.ids("kyoto"))) == .refuse(.noFilms))
        #expect(TripVoice.step(for: .country("JP"), film: true, Self.input(films: Self.ids("rome"))) == .refuse(.noFilm(of: "Kyoto, Oktober 2024")))
        #expect(TripVoice.step(for: .latest, film: true, Self.input(films: [])) == .refuse(.noFilms))
    }

    // MARK: The free films

    /// Never a free film without a yes, never round the lock: for every decision of the one gate.
    @Test func aFreeFilmIsNeverTakenSilently() {
        for known in [true, false] {
            #expect(TripVoice.step(beforeFilm: .play(claims: false), knowsPurchase: known, left: 0) == .play)
            for decision in [FilmDecision.unlock, .waitForPurchase, nil] {
                #expect(TripVoice.step(beforeFilm: decision, knowsPurchase: known, left: 0) == .leaveToTheApp)
            }
        }
        #expect(TripVoice.step(beforeFilm: .play(claims: true), knowsPurchase: true, left: 3) == .ask(left: 3))
    }

    /// Z597: someone who bought the unlock is not asked for a free film because the App Store has not answered yet. A trip with photos and
    /// no slot, as the gate decides it for each state of the purchase.
    @Test(arguments: [PurchaseState.unknown, .locked, .unlocked]) func aBuyerIsNeverAskedForAFreeFilm(_ purchase: PurchaseState) {
        let trip = FilmTrip(id: AlbumistID("rome"), assets: ["a", "b"]), trips = FilmTrips([trip])
        let decision = FilmGate.decide(trip, in: trips, ledger: FreeFilmLedger(), device: "phone", purchase: purchase)
        let step = TripVoice.step(beforeFilm: decision, knowsPurchase: purchase != .unknown, left: 3)
        #expect(step == (purchase == .locked ? .ask(left: 3) : purchase == .unlocked ? .play : .leaveToTheApp))
    }

    // MARK: The answer

    struct Answer: Sendable {
        var said: String, found: [String]
        var isEnglish = false
    }

    @Test(arguments: [
        Answer(said: "Rom", found: ["rome"]), Answer(said: "rom", found: ["rome"]), Answer(said: "der Film aus Rom", found: ["rome"]),
        Answer(said: "Italien", found: ["tuscany", "alps", "rome"]), Answer(said: "Italien 2024", found: ["rome"]),
        Answer(said: "die letzte", found: ["tuscany"]), Answer(said: "meine letzte Reise nach Japan", found: ["kyoto"]),
        Answer(said: "Oktober", found: ["kyoto"]), Answer(said: "die im August", found: ["tuscany"]), Answer(said: "Juli 2025", found: ["tuscany"]),
        Answer(said: "Zurich", found: ["alps"]), Answer(said: "Flor", found: ["tuscany"]), Answer(said: "Toskana, bitte nicht", found: []),
        Answer(said: "Paris", found: []), Answer(said: "", found: []), Answer(said: " ? ", found: []),
        Answer(said: "Reise", found: ["tuscany", "alps", "kyoto", "rome"]),
        Answer(said: "the one in July", found: [], isEnglish: true), Answer(said: "my last trip", found: ["tuscany"], isEnglish: true),
        Answer(said: "October 2024", found: ["kyoto"], isEnglish: true), Answer(said: "the movie from Siena", found: ["tuscany"], isEnglish: true),
        // "Ro" is short, but a word may be: only the whole word counts below three letters.
        Answer(said: "Ro", found: []),
    ])
    func theAnswerFindsTheTrip(_ answer: Answer) {
        let found = TripVoice.trips(named: answer.said, among: Self.all, locale: answer.isEnglish ? Self.english : Self.german)
        #expect(found.map(\.id.rawValue) == answer.found, "\(answer.said)")
    }

    /// A trip over New Year has both years and both months; one of several years every month.
    @Test func monthsOverTheYearsEnd() {
        let winter = Self.trip("winter", "Thailand", "2023-12-20", "2024-01-14"), world = Self.trip("world", "Weltreise", "2020-02-01", "2022-06-30")
        for said in ["Dezember", "Januar", "2023", "2024"] {
            #expect(TripVoice.trips(named: said, among: [winter], locale: Self.german) == [winter], "\(said)")
        }
        #expect(TripVoice.trips(named: "Februar", among: [winter, world], locale: Self.german) == [world])
        for said in ["Januar 2021", "Dezember", "2022"] { #expect(TripVoice.trips(named: said, among: [world], locale: Self.german) == [world]) }
    }

    /// The name the user gave it counts, not only Albumist's.
    @Test func aRenamedTripIsFoundByItsNewName() {
        var renamed = Self.rome
        renamed.title = "Flitterwochen"
        #expect(TripVoice.trips(named: "Flitterwochen", among: [renamed, Self.kyoto], locale: Self.german) == [renamed])
        #expect(TripVoice.trips(named: "Rom", among: [renamed, Self.kyoto], locale: Self.german) == [renamed], "its town is still Rome")
    }

    // MARK: What is said of it

    @Test func whenItWas() {
        #expect(Self.rome.when(locale: Self.german) == "Juli")
        #expect(Self.kyoto.when(locale: Self.german).isEmpty)
        #expect(Self.trip("x", "Flitterwochen", "2024-07-03", "2024-07-10").when(locale: Self.english) == "July 2024")
    }

    // MARK: The id

    /// A shortcut made once finds its trip by the day it began, also under the id of a new analysis.
    @Test func theIDInAShortcut() throws {
        let target = TripReminderTarget(trip: AlbumistID("trip@home"), firstDay: -40)
        #expect(target.text == "trip@home@-40")
        #expect(TripReminderTarget(text: target.text) == target)
        for wrong in ["", "@", "trip", "@5", "trip@", "trip@five"] { #expect(TripReminderTarget(text: wrong) == nil, "\(wrong)") }
        let kept = try #require(TripReminderTarget(text: "old@\(Self.rome.days.lowerBound)"))
        #expect(kept.found(among: [AlbumistID("new"): Self.rome.days, AlbumistID("kyoto"): Self.kyoto.days]) == AlbumistID("new"))
    }

    // MARK: The diagnosis

    /// Only numbers: no name and no country, also not in the reasons.
    @Test func theDiagnosisHasOnlyNumbers() throws {
        var use = TripVoiceUse()
        #expect(use.report == "trips opened by Siri, Shortcuts or search 0, films 0, refused 0")
        use.opened(film: true)
        use.opened(film: true)
        use.opened(film: false)
        use.refused(.noFilm(of: "Rom (2024)"))
        use.refused(.noFilm(of: "Kyoto"))
        use.refused(.noTripTo(country: "FR"))
        #expect(use.report == "trips opened by Siri, Shortcuts or search 1, films 2, refused 3 (noFilm 2, noTripTo 1)")
        let stored = try JSONEncoder().encode(use)
        #expect(try JSONDecoder().decode(TripVoiceUse.self, from: stored) == use)
        #expect(String(bytes: stored, encoding: .utf8)?.contains("Rom") == false)
    }
}
