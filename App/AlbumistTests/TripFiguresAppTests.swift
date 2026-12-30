import Foundation
import Testing
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// „Dieselbe Zahl ist in allen Ansichten gleich“ in the app itself (A229): the start page's card, the map, the film, the passport and Siri
/// say the same name, days, places, photos and countries of each of the rebuilt trips, also right after a trip got another name. The same
/// on Linux over the packages, with photos taken out: `TripFiguresTests`.
@MainActor
@Suite("One trip, the same in every view of the app", .serialized)
struct TripFiguresAppTests {
    @Test func everyViewSaysTheSame() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trip-figures-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try PassportFixture.modelOfTrips(in: folder)
        await model.travel.load(model, for: model.startTravelKey)
        #expect(model.proposals.count == Set(PassportFixture.stays.map(\.trip)).count)
        compare(model, "as found")

        // A new name is the name everywhere, at once: the film kept the old one until the next refresh.
        let kyoto = try #require(model.proposals.first { $0.id.rawValue.contains("kyoto") })
        model.userTitles[kyoto.id] = "Kirschblüten mit Oma"
        let named = compare(model, "named")
        #expect(Set((named[kyoto.id] ?? []).compactMap(\.name)) == ["Kirschblüten mit Oma"])
    }

    /// A yes to „Warst du hier?“ counts a country of a trip that was already found: the film went on with the number of before until the next
    /// analysis or launch (BEFUNDE Z789).
    @Test func afterAYesTheFilmCountsTheCountryToo() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("trip-figures-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let model = try PassportFixture.modelOfTrips(in: folder)
        await model.travel.load(model, for: model.startTravelKey)
        func countries(_ all: [AlbumistID: [TripFigures]]) -> [AlbumistID: Int] { all.compactMapValues { $0.lazy.compactMap(\.countries).first } }
        let before = countries(compare(model, "as found"))

        // As the refresh after the tap hands it over: Doha, where the trip to Bangkok only changed planes.
        model.setTravelCountForTesting(PassportFixture.count(countedTransfers: ["QA"]), answered: ["QA"])
        // The tap on the film alone, before any page made the map anew.
        let trip = try #require(model.travelCount.trips.first { $0.countries.contains("QA") }).id
        _ = await model.travel.film(trip, in: model)
        let after = countries(compare(model, "after the yes"))
        #expect(try #require(after[trip]) == #require(before[trip]) + 1)
        #expect(after.filter { $0.key != trip } == before.filter { $0.key != trip })
    }

    @discardableResult
    private func compare(_ model: AppModel, _ when: String) -> [AlbumistID: [TripFigures]] {
        let all = model.tripFigures()
        #expect(all.count == model.proposals.count)
        for (trip, views) in all {
            #expect(Set(views.map(\.view)).isSuperset(of: [.card, .map, .passport, .siri]), "\(when), \(trip): \(views.map(\.view))")
            let differences = TripFigures.differences(views)
            #expect(differences.isEmpty, "\(when), \(trip): \(differences) \(views)")
        }
        #expect(all.values.contains { $0.contains { $0.view == .film } }, "\(when): no film was compared")
        return all
    }
}
