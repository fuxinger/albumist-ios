import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap
import AlbumistTestSupport

/// Fuchs' rule „Dieselbe Zahl ist in allen Ansichten gleich“ for a trip (A229): out of one rebuilt library its name and every number of it
/// are taken from every view and laid side by side (`TripFigures`), before and after photos are taken out, a name is given and the
/// trip goes into an album of the user's.
@Suite("One trip, the same name and numbers in every view")
struct TripFiguresTests {
    typealias Places = MapFixture.Places
    typealias Count = TravelCountTests

    /// One library as the app has it: its trips, and what the user did to them.
    struct Library {
        var trips: [(Trip, [AssetFacts])]
        var names: [String: String] = [:]
        var own: [String: String] = [:]
        var takenOut: [AlbumistID: Set<AssetID>] = [:]

        var proposals: [AlbumProposal] {
            trips.map { trip, facts in
                AlbumProposal(id: trip.id, kind: .trip, title: "\(trip.id.rawValue.capitalized), Mai 2024", folderPath: ["Reisen"],
                              assetIDs: Set(facts.map(\.id)), reliability: .certain)
            }
        }
        var userTitles: [AlbumistID: String] { Dictionary(uniqueKeysWithValues: names.map { (AlbumistID($0), $1) }) }

        func match(_ proposal: AlbumProposal) -> MatchResult? {
            guard let title = own[proposal.id.rawValue] else { return nil }
            let metrics = OverlapMetrics(proposalCount: proposal.assetIDs.count, albumCount: 40, intersection: 6)
            let best = MatchCandidate(albumID: CollectionID("own-\(title)"), albumTitle: title, metrics: metrics, relation: .partOfProposal,
                                      nameSimilarity: 0, score: 0.9, isEditable: true)
            return MatchResult(proposalID: proposal.id, status: .extendable, best: best, alternatives: [], sameNameAlbums: [], reasons: [])
        }

        /// What every view says of every trip, each on the way the app takes (`AppModel.tripFigures`).
        func figures() -> [AlbumistID: [TripFigures]] {
            let matches = Dictionary(uniqueKeysWithValues: proposals.compactMap { p in match(p).map { (p.id, $0) } })
            let titles = MapInput.tripTitles(shown: proposals, dismissed: [], userTitles: userTitles, matches: matches)
            var input = MapInput(facts: Count.everyday + trips.flatMap(\.1), trips: trips.map(\.0), tripTitles: titles, detectedHome: Count.home,
                                 calendar: MapFixture.calendar, now: MapFixture.date("2024-12-31"), takenOut: takenOut)
            let count = TravelCount.make(input.countInput)
            input.count = count
            let map = MapSummary.build(input), own = MapSummary.factsByTrip(MapSummary.uniqueFacts(input.facts), takenOut: takenOut)
            var all: [AlbumistID: [TripFigures]] = [:]
            for proposal in proposals {
                let out = takenOut[proposal.id] ?? [], facts = own[proposal.id] ?? []
                let card = ProposalCardText(proposal: proposal, decision: nil, userTitle: userTitles[proposal.id], match: matches[proposal.id],
                                            inventory: CollectionInventory(), removed: out)
                guard let trip = map.trip(proposal.id), let counted = count.trips.first(where: { $0.id == proposal.id }) else { continue }
                let places = FilmJourney.countedPlaces(geometry: trip.geometry, ownFacts: facts, choices: 12)
                let photos = TripPhotos.collect(geometry: trip.geometry, ownFacts: facts, looks: true)
                let film = FilmJourney(geometry: trip.geometry, photos: photos, choices: 12)
                let days = FactsByID(facts).tripDays[proposal.id]
                all[proposal.id] = [
                    TripFigures(.card, name: card.title, days: trip.geometry.days, places: places.count, photos: card.photoCount),
                    TripFigures(map: trip),
                    TripFigures(film: FilmFacts(trip: trip, places: film.direction.placeCount), title: trip.title),
                    TripFigures(passport: counted, name: card.title)
                ] + (days.map { days in
                    [TripFigures(siri: SpokenTrip(id: proposal.id, title: card.title, days: days, photos: card.photoCount,
                                                  countries: Set(counted.countries.keys)))]
                } ?? [])
            }
            return all
        }
    }

    static let alps: (Trip, [AssetFacts]) = {
        let photos = MapFixture.burst("alps-1", count: 12, at: Places.munich, day: "2024-05-08", country: "DE", town: "München")
            + MapFixture.burst("alps-2", count: 12, at: Places.rome, day: "2024-05-10", country: "IT", town: "Rom")
            + MapFixture.burst("alps-3", count: 12, at: Places.porto, day: "2024-05-13", country: "PT", town: "Porto")
        let members = MapFixture.members(photos, of: AlbumistID("alps"))
        return (MapFixture.trip(AlbumistID("alps"), members), members)
    }()

    static let libraries: [(String, Library)] = {
        let all = [Count.lisbon, Count.porto, Count.rome, alps]
        func out(_ trip: String, _ prefix: String) -> [AlbumistID: Set<AssetID>] {
            [AlbumistID(trip): Set(all.flatMap(\.1).map(\.id).filter { $0.rawValue.hasPrefix(prefix) })]
        }
        return [
            ("untouched", Library(trips: all)),
            ("named by the user", Library(trips: all, names: ["alps": "Mit Oma über die Alpen", "rome": " Rom "])),
            ("in an album of the user's", Library(trips: all, own: ["rome": "Italien 2024", "lisbon": "Portugal"])),
            ("both", Library(trips: all, names: ["rome": "Dolce Vita"], own: ["rome": "Italien 2024"])),
            ("a day in the middle taken out", Library(trips: all, takenOut: out("alps", "alps-2"))),
            ("the last day taken out", Library(trips: all, takenOut: out("alps", "alps-3"))),
            ("the first day taken out", Library(trips: all, takenOut: out("rome", "rome-2024-09-20")))
        ]
    }()

    @Test(arguments: libraries) func everyViewSaysTheSame(_ what: String, _ library: Library) throws {
        let figures = library.figures()
        #expect(figures.count == 4, "a trip is missing in a view")
        for (trip, all) in figures {
            #expect(all.count == 5 && Set(all.map(\.view)).count == 5, "\(what), \(trip): a view says nothing")
            let differences = TripFigures.differences(all)
            // Z599, found by this test: photos taken out leave the trip's country in the passport and with Siri, no longer on the map and in
            // the film. E30-168 decides it (a country without a photo left goes everywhere); this fails once that is in: then it goes too.
            if library.takenOut[trip] != nil, differences.map(\.what) == [.countries] {
                withKnownIssue("Z599") { #expect(differences.isEmpty, "\(what), \(trip): \(differences)") }
            } else {
                #expect(differences.isEmpty, "\(what), \(trip): \(differences) \(all)")
            }
        }
    }

    /// The sentences the comparison is there for: a wrong number in one view is found, and who says it.
    @Test func aDifferenceIsFoundAndNamesTheViews() {
        let card = TripFigures(.card, name: "Kyoto, Oktober 2024", days: 5, places: 3, photos: 20)
        let map = TripFigures(.map, name: "Kyoto", days: 5, photos: 20, countries: 1), siri = TripFigures(.siri, name: "Kyoto", days: 4, photos: 19)
        #expect(TripFigures.differences([card, card]).isEmpty && TripFigures.differences([]).isEmpty)
        let found = TripFigures.differences([card, map, siri])
        #expect(found.map(\.what) == [.name, .days, .photos])
        #expect(found.map(\.description) == ["name: map, siri | card", "days: card, map 5 | siri 4", "photos: card, map 20 | siri 19"])
        #expect(!found.map(\.description).joined().contains("Kyoto"), "a trip's name says where one was: it stays out of reports")
    }
}
