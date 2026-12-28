import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistEngine
import AlbumistMap
import AlbumistStore
import AlbumistTestSupport

/// What the second check of 28.12.2026 found, in two rounds.
extension TakenOutOfTripsTests {
    enum Before: CaseIterable { case nothing, firstPhotoDeleted, merged, split }

    /// S1: a trip deleted as a whole and put back from "Recently Deleted" had another ID when
    /// its own was not the one of its first photo, and what was said of the old one was forgotten.
    @Test(arguments: Before.allCases)
    func theWholeTripGoneAndBack(_ before: Before) async throws {
        var user = try await Self.user(Self.twoTrips), trips = try await user.trips()
        switch before {
        case .nothing: break
        case .firstPhotoDeleted:
            let first = Self.first(1, of: trips[1], user), all = await user.analysis.reader.assets
            await user.analysis.reader.set(assets: all.filter { !first.contains($0.id) })
            try await user.analyse()
        case .merged:
            // The second trip is the larger one: the merged trip has its ID, not the one of its first photo.
            let gone = Self.last(12, of: trips[0], user), all = await user.analysis.reader.assets
            await user.analysis.reader.set(assets: all.filter { !gone.contains($0.id) })
            try await user.analyse()
            trips = try await user.trips()
            try await user.merge(trips[0], trips[1])
        case .split: try await user.split(trips[0], before: 1)
        }
        trips = try await user.trips()
        let trip = before == .split ? trips[0] : trips[trips.count - 1]
        try await user.takeOut(Self.last(2, of: trip, user), of: trip)
        let counts = try await user.counts()
        try await user.withoutPhotos(of: trip) {
            try await user.analyse()
            #expect(try await !user.trips().contains { $0.id == trip.id })
        }
        try await user.analyse()
        try await Self.expect(user, counts, "the photos are back, all but the two")
        #expect(try await user.trips().contains { $0.id == trip.id }, "another trip")
        try await user.putBack(user.out, into: trip)
        #expect(try await user.differences() == [])
    }

    /// S2: "Rest anlegen" for a trip merged since put the photos taken out of the merged one into its album.
    @Test func aPlanMadeBeforeTheMerge() async throws {
        var user = try await Self.user(Self.twoTrips)
        let trips = try await user.trips(), plan = Self.plan(for: trips[1])
        try await user.merge(trips[0], trips[1])
        let one = try await user.trips()[0], out = Self.last(3, of: trips[1], user)
        try await user.takeOut(out, of: one)
        let rest = plan.respecting(try await user.analysis.pipeline.overrides(for: plan))
        #expect(TakenOutCheck.added(by: rest) == trips[1].assetIDs.subtracting(out))
        try await user.putBack(out, into: one)
        #expect(TakenOutCheck.added(by: plan.respecting(try await user.analysis.pipeline.overrides(for: plan))) == trips[1].assetIDs)
        // While it waits, the trip is not split or merged in the first place.
        #expect(PlanGate.holds(trips[1].id, interrupted: plan) && !PlanGate.holds(trips[0].id, interrupted: plan))
        #expect(!PlanGate.holds(trips[1].id, interrupted: nil))
    }

    /// Everything taken in Rome is taken out, and what is left are the photos from the plane: no trip to count (E30-106), so that the count
    /// has none is no fault (the 494 real timelines, 28.12.2026). One photo from the ground left, and it must be counted.
    @Test(arguments: [0, 1]) func onlyTheWindowSeatIsLeft(onTheGround left: Int) async throws {
        var library = LibraryBuilder()
        library.daily(from: "2024-01-01", to: "2024-12-31", at: Fixture.Places.munichHome, perDay: 2, hour: 19, skipping: [("2024-05-03", "2024-05-04")])
        // 27 km every two minutes, on the way to Rome.
        for step in 0..<6 {
            _ = library.photo(at: Fixture.date("2024-05-03 09:00") + Double(step) * 120, GeoCoordinate(latitude: 46.9 - Double(step) * 0.24, longitude: 11.6))
        }
        library.daily(from: "2024-05-03", to: "2024-05-04", at: Self.rome, perDay: 4, hour: 14)
        var user = try await Self.user(library.assets)
        let trip = try #require(try await user.trips().first), all = Set(library.assets.filter { trip.assetIDs.contains($0.id) }.map(\.id))
        let inRome = library.assets.filter { all.contains($0.id) && GeoMath.distance($0.location!, Self.rome) < 50_000 }.map(\.id)
        #expect(all.count == 14 && inRome.count == 8)
        try await user.takeOut(Set(inRome.dropFirst(left)), of: trip)
        var derived = try await user.derived()
        #expect(derived.travelCount.trips.map(\.photoCount) == (left == 0 ? [] : [7]))
        #expect(try await user.differences() == [])
        // The count forgets a trip with a photo from the ground: a fault still.
        derived.travelCount.trips = []
        let forgotten = TakenOutCheck.differences(out: user.out, in: derived, try await user.snapshot(), with: .init(
            albums: CollectionInventory(), home: Fixture.Places.munichHome, calendar: Fixture.calendar))
        #expect(forgotten.map(\.description) == (left == 0 ? [] : ["count of \(trip.id.rawValue): 0 back, 7 missing"]))
    }

    /// The user deleted the trip's album in Photos, so Albumist makes none for it until they ask for it again. That is no photo of the trip
    /// missing (4 of the 494 real timelines, 28.12.2026: „0 back“, all photos of one trip „missing“); a photo taken out stays out of it.
    @Test(arguments: [UserOverride.Decision.rejectProposal, .doNotRecreateAlbum]) func theAlbumIsNotWanted(_ word: UserOverride.Decision) async throws {
        var user = try await Self.user(Self.twoTrips)
        let trip = try await user.trips()[1], out = Self.last(3, of: trip, user)
        try await user.takeOut(out, of: trip)
        try await user.analysis.store.addOverride(UserOverride(scope: .source(trip.id), decision: word))
        _ = try await user.analysis.pipeline.rematch()
        #expect(try await user.differences() == [])
        // Forgotten that they were taken out: told still.
        var derived = try await user.derived()
        derived.removed = [:]
        let found = TakenOutCheck.differences(out: out, in: derived, try await user.snapshot(), with: .init(
            albums: CollectionInventory(), home: Fixture.Places.munichHome, calendar: Fixture.calendar))
        #expect(found.filter { $0.place == .album }.map(\.description) == ["album of \(trip.id.rawValue): 3 back, 0 missing"])
    }

    static func plan(for trip: AlbumProposal) -> ChangePlan {
        let new = ConfirmedProposal(proposal: trip, decision: .createNew(title: nil, folderPath: nil))
        return OrganizationPlanner().makePlan(from: [new], inventory: CollectionInventory(), overrides: OverrideSet())
    }

    /// Of the photos taken out of each trip the library has now, those `plan` still puts into the album.
    static func added(by plan: ChangePlan, takenOutOfEachTripOf user: inout TripUser) async throws -> [Int] {
        var added: [Int] = []
        for trip in try await user.trips() where TakenOutCheck.added(by: plan).isSuperset(of: trip.assetIDs) {
            let out = last(2, of: trip, user)
            try await user.takeOut(out, of: trip)
            let rest = TakenOutCheck.added(by: plan.respecting(try await user.analysis.pipeline.overrides(for: plan)))
            #expect(rest.isSuperset(of: trip.assetIDs.subtracting(out)), "a photo nobody took out is missing")
            added.append(rest.intersection(out).count)
            try await user.putBack(out, into: trip)
        }
        return added
    }

    /// The second round (R2-1): one part of a split trip keeps its ID, and what was taken out of the other one came into the album.
    @Test(arguments: [1, 2, 3]) func aPlanMadeBeforeTheSplit(day: Int) async throws {
        var user = try await Self.user(Self.twoTrips)
        let trip = try await user.trips()[0], plan = Self.plan(for: trip)
        try await user.split(trip, before: day)
        #expect(try await Self.added(by: plan, takenOutOfEachTripOf: &user) == [0, 0])
    }

    /// The same when Photos refused the album and the user tries again.
    @Test func triedAgainAfterTheSplit() async throws {
        var user = try await Self.user(Self.twoTrips)
        let trip = try await user.trips()[0]
        var refused = Self.plan(for: trip)
        for index in refused.steps.indices { refused.steps[index].state = .failed(reason: "refused") }
        refused.status = .completedWithErrors
        try await user.split(trip, before: 2)
        let again = try #require(RetryPlanner().retryPlan(for: refused, current: CollectionInventory()))
        #expect(try await Self.added(by: again, takenOutOfEachTripOf: &user) == [0, 0])
    }

    /// And when „Reisen wieder automatisch erkennen“ parts a merged trip.
    @Test func aPlanMadeBeforeTheTripsWereDetectedAnew() async throws {
        var user = try await Self.user(Self.twoTrips)
        let trips = try await user.trips()
        try await user.merge(trips[0], trips[1])
        let plan = Self.plan(for: try await user.trips()[0])
        try await user.analysis.pipeline.setTripCorrections(user.analysis.pipeline.tripCorrections().withoutSplitsAndMerges())
        try await user.analyse()
        #expect(try await Self.added(by: plan, takenOutOfEachTripOf: &user) == [0, 0])
    }

    /// A photo offered in two trips (without a place, between them) and taken out of one: the plan of the other one keeps it.
    @Test func outOfTheOtherTripOnly() async throws {
        let user = try await Self.user(Self.twoTrips), trips = try await user.trips(), plan = Self.plan(for: trips[0])
        let photo = Self.last(1, of: trips[0], user), said = photo.map { UserOverride(scope: .assetInSource($0, trips[1].id), decision: .neverAdd) }
        try await user.analysis.store.changeOverrides(adding: said)
        #expect(TakenOutCheck.added(by: plan.respecting(try await user.analysis.pipeline.overrides(for: plan))) == trips[0].assetIDs)
    }

    /// M2: taken out of the trip still shown while the run has stored the merged one: the app knows at once that they are out of that one.
    @Test func whatTheAppShowsWhileTheTripsChange() async throws {
        var user = try await Self.user(Self.twoTrips)
        let old = try await user.trips()
        try await user.takeOut(Self.first(2, of: old[0], user), of: old[0])
        let shown = try await user.derived().removed
        try await user.merge(old[0], old[1])
        let one = try await user.trips()[0], out = Self.last(3, of: old[1], user), before = user.out
        try await user.takeOut(out, of: old[1])
        let stored = try await user.analysis.store.overrides()
        let now = DerivedLibrary.removed(shown, with: out, as: stored)
        // The merged trip goes on under the first one's ID: what was taken out of that one before stays said.
        #expect(one.id == old[0].id && now == [one.id: before.union(out), old[1].id: out], "\(now)")
        let back = try await user.analysis.pipeline.putBack(out, into: one)
        #expect(DerivedLibrary.removed(now, with: out, as: back) == shown)
        user.out.subtract(out)
        try await user.analyse()
        try await Self.expect(user, [30], "put back")
    }
}

/// The rule of the check itself.
extension TakenOutOfTripsTests {
    /// A trip that is missing in the count is told, whether or not a home is known (K2, R2-2).
    @Test(arguments: [Fixture.Places.munichHome, nil]) func aTripMissingInTheCount(home: GeoCoordinate?) async throws {
        let user = try await Self.user(Self.twoTrips)
        var derived = try await user.derived()
        derived.travelCount = TravelCount()
        let found = TakenOutCheck.differences(out: [], in: derived, try await user.snapshot(),
                                              with: .init(albums: CollectionInventory(), home: home, calendar: Fixture.calendar))
        let counts = try await user.counts()
        #expect(found.map(\.place) == [.count, .count] && found.map(\.missing).sorted() == counts.sorted())
    }
}
