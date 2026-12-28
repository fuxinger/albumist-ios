import Foundation
import Testing
@testable import AlbumistEngine
import AlbumistCore
import AlbumistStore
import AlbumistTestSupport

/// What the 35 cases do not reach, found by the second check of A180: the trial year, and a suggestion chosen before "Dein Zuhause"
/// changed.
@Suite("Forwarded photos are not offered: the trial year and a change of home")
struct ForwardedOtherWaysTests {
    /// The stays of the case `id` without the case's own photos, and `photos` instead.
    private static func world(like id: String, with photos: [AssetSnapshot]) throws -> ForwardedCasesTests.World {
        let item = try #require(ForwardedCasesTests.cases.first { $0.id == id })
        var world = try ForwardedCasesTests.world(item, neutral: false)
        let own = Set(world.photos.values.flatMap { $0 })
        world.assets.removeAll { own.contains($0.id) }
        world.assets += photos
        return world
    }

    private static func photo(_ id: String, _ name: String, _ time: String, _ zone: String, at place: GeoCoordinate? = nil) -> AssetSnapshot {
        AssetSnapshot(id: AssetID(id), creationDate: LocalTimePipelineTests.local(time, zone), location: place, pixelWidth: 1_600, pixelHeight: 1_200,
                      originalFilename: name, uniformTypeIdentifier: "public.jpeg")
    }

    private static func pipeline(_ world: ForwardedCasesTests.World, _ store: AlbumistStore, _ reader: InMemoryLibraryReader) -> AnalysisPipeline {
        var settings = OrganizationSettings()
        settings.titleLanguage = .german
        settings.privacy.allowOnlineGeocoding = true
        return AnalysisPipeline(store: store, reader: reader, analyzer: FakeContentAnalyzer(), geocoder: FakeGeocoder(answers: world.answers),
                                map: PipelineTests.map, conditions: FakeConditions(), settings: settings,
                                calendar: LocalTimePipelineTests.calendar("Europe/Berlin"), time: ManualTime().source,
                                now: { Fixture.date("2027-03-15") })
    }

    /// A trip over New Year comes whole into the trial year: what was forwarded is not offered, whichever of the two years it is from.
    @Test(arguments: [nil, 2026, 2027] as [Int?]) func aTripOverNewYearInTheTrialYear(year: Int?) async throws {
        let world = try Self.world(like: "A180-33", with: [
            Self.photo("sent before", "IMG-20261229-WA0001.jpg", "2026-12-29 12:00", "Australia/Sydney"),
            Self.photo("own before", "DSC_0417.JPG", "2026-12-30 12:00", "Australia/Sydney"),
            Self.photo("sent after", "IMG-20270103-WA0002.jpg", "2027-01-03 12:00", "Australia/Sydney"),
            Self.photo("own after", "DSC_0418.JPG", "2027-01-04 12:00", "Australia/Sydney")
        ])
        let pipeline = Self.pipeline(world, try AlbumistStore(url: nil), InMemoryLibraryReader(assets: world.assets, inventory: CollectionInventory()))
        _ = try await pipeline.run(scope: year.map { .year($0) } ?? .all)
        let trips = try #require(try await pipeline.latestProposals()).proposals.filter { $0.kind == .trip && !$0.assetIDs.isDisjoint(with: world.sure) }
        #expect(trips.map(\.optionalAssetIDs) == [["own before", "own after"]])
        #expect(trips.map(\.unofferedAssetIDs) == [["sent before", "sent after"]])
    }

    /// Chosen, one of the photos without a location ignored, then home confirmed where it was anyway: the trip is not kept as it was, and
    /// photos that come later are in it.
    @Test(arguments: [false, true]) func aChosenTripStaysAliveWhenOnlyTheOfferChanged(ignoring: Bool) async throws {
        let world = try Self.world(like: "A180-18", with: [
            Self.photo("sent", "IMG-20260713-WA0007.jpg", "2026-07-13 12:00", "Europe/Athens"),
            Self.photo("own", "DSC_0417.JPG", "2026-07-13 12:01", "Europe/Athens"),
            Self.photo("own too", "DSC_0418.JPG", "2026-07-13 12:02", "Europe/Athens")
        ])
        let store = try AlbumistStore(url: nil), reader = InMemoryLibraryReader(assets: world.assets, inventory: CollectionInventory())
        let pipeline = Self.pipeline(world, store, reader)
        _ = try await pipeline.run()
        let trip = try #require(try await pipeline.latestProposals()?.proposals.first { $0.kind == .trip && $0.assetIDs == world.sure })
        #expect(trip.optionalAssetIDs == ["own", "own too"])
        try await store.setValue([trip.id: ProposalDecision.createNew(title: nil, folderPath: nil)], forKey: AnalysisPipeline.Key.decisions)
        if ignoring { try await store.addOverride(UserOverride(scope: .asset("own too"), decision: .ignoreAsset)) }
        let home = HomePlace(center: ForwardedCasesTests.cologne, components: world.answers[0].1)
        try await pipeline.setHomeSettings(HomeSettings(mode: .confirmed, confirmed: home))
        let notice = try await pipeline.resuggest()
        #expect(try await pipeline.heldSuggestions().isEmpty && notice?.held ?? 0 == 0)

        let crete = try #require(world.answers.last?.0)
        let later = (0..<5).map { Self.photo("later \($0)", "DSC_09\($0)0.JPG", "2026-07-14 12:0\($0)", "Europe/Athens", at: crete) }
        await reader.set(assets: world.assets + later)
        _ = try await pipeline.run()
        let after = try #require(try await pipeline.latestProposals()?.proposals.first { $0.id == trip.id })
        #expect(after.assetIDs == world.sure.union(later.map(\.id)))
        #expect(after.optionalAssetIDs == (ignoring ? ["own"] : ["own", "own too"]))
    }

    /// Which photos without a location are offered is no change of home, in both directions; what is sure in the trip, its name or its
    /// folder is. `earlier`: as a build before E30-117 stored it, everything offered.
    @Test func onlyWhatHomeChangesKeepsAChosenSuggestion() throws {
        func trip(_ offered: Set<AssetID>, not unoffered: Set<AssetID>?, sure: Set<AssetID> = ["a", "b"], title: String = "Kreta") -> AlbumProposal {
            var trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: title, assetIDs: sure, optionalAssetIDs: offered,
                                     reasons: [.inferredWithoutLocation(count: offered.count)], coverAssetID: "a")
            trip.unofferedAssetIDs = unoffered
            return trip
        }
        let decisions: [AlbumistID: ProposalDecision] = [AlbumistID("trip"): .createNew(title: nil, folderPath: nil)]
        let earlier = trip(["m", "n", "o"], not: nil), now = trip(["m"], not: ["n", "o"])
        for (before, new) in [(earlier, now), (now, trip(["m", "n"], not: ["o"]))] {
            #expect(HeldSuggestions.adding([before], to: [], decisions: decisions, new: Suggestions(open: [new], dismissed: [])).isEmpty)
            var suggestions = Suggestions(open: [new], dismissed: [])
            #expect(HeldSuggestions.apply([before], decisions: decisions, library: ["a", "b", "m", "n", "o"], to: &suggestions).isEmpty)
            #expect(suggestions.open == [new], "the offer of today is shown")
        }
        for changed in [trip(["m"], not: ["n", "o"], sure: ["a"]), trip(["m"], not: ["n", "o"], title: "Griechenland"), trip(["m"], not: ["n"])] {
            #expect(HeldSuggestions.adding([now], to: [], decisions: decisions, new: Suggestions(open: [changed], dismissed: [])) == [now])
            var suggestions = Suggestions(open: [changed], dismissed: [])
            #expect(HeldSuggestions.apply([now], decisions: decisions, library: ["a", "b", "m", "n", "o"], to: &suggestions) == [now])
            #expect(suggestions.open == [now])
        }
        #expect(HeldSuggestions.adding([now], to: [], decisions: decisions, new: Suggestions(open: [], dismissed: [])) == [now], "gone is a change")
    }
}
