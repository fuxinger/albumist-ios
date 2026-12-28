import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// E30-187 (Fuchs 28.12.2026, BEFUNDE Z710: „Ja, aber nur als Beigabe“): pictures that surely came through a messenger may lie in a motif's
/// album, but never make one and are never its cover. The cases and their numbers were given before the code (three real libraries, A227).
@Suite("Forwarded pictures in the albums of motifs")
struct ForwardedThemeTests {
    static let sea = ProposalEngine.themeID("nature.sea")

    /// `count` pictures of a motif, spread over `days`.
    static func pictures(_ name: String, _ count: Int, days: Range<Int> = 0..<5, forwarded: Bool = false, motif: String = "nature.sea",
                         beauty: Double? = nil) -> [AssetFacts] {
        (0..<count).map { index in
            let day = days.lowerBound + index % days.count
            var facts = AssetFacts(asset: AssetSnapshot(id: AssetID("\(name)\(index)"), kind: .image, creationDate:
                                                            Fixture.date("2026-05-01 12:00").addingTimeInterval(Double(day) * 86_400 + Double(index) * 300)),
                                   categories: [motif: .certain], contentKnown: true)
            facts.isForwarded = forwarded
            facts.aestheticsScore = beauty
            return facts
        }
    }

    static func suggestions(_ facts: [AssetFacts], applied: Set<AlbumistID> = [], chosen: Set<AlbumistID> = [], trips: [Trip] = []) -> Suggestions {
        var analysis = AnalysisSnapshot(facts: facts, trips: trips)
        (analysis.applied, analysis.chosen) = (applied, chosen)
        return germanEngine { $0.enabledAreas = [.imageCategories, .trips] }.suggestions(for: analysis)
    }

    static func seaAlbum(_ facts: [AssetFacts]) -> AlbumProposal? { suggestions(facts).open.first { $0.id == sea } }

    // MARK: They make no album

    @Test("Fifteen forwarded pictures and none of one's own: no album")
    func onlyForwarded() {
        let found = Self.suggestions(Self.pictures("wa", 15, forwarded: true))
        #expect(found.open.isEmpty && found.dismissed.isEmpty)
        // One's own album of that name still counts as sorted.
        #expect(found.withheld.map(\.id) == [Self.sea])
        #expect(Self.seaAlbum(Self.pictures("wa", 15)) != nil, "the same pictures, one's own")
    }

    @Test("Twelve of one's own and three forwarded: no album")
    func tooFewOfOnesOwn() { #expect(Self.seaAlbum(Self.pictures("own", 12) + Self.pictures("wa", 3, forwarded: true)) == nil) }

    @Test("Fifteen of one's own on five days and three forwarded: one album with all eighteen and a cover of one's own")
    func enoughOfOnesOwn() throws {
        // However beautiful the forwarded ones are, and also as favourites.
        var sent = Self.pictures("wa", 3, forwarded: true, beauty: 1)
        sent[0].asset.isFavorite = true
        let facts = Self.pictures("own", 15, beauty: -0.2) + sent, album = try #require(Self.seaAlbum(facts))
        #expect(album.assetIDs == Set(facts.map(\.id)) && album.reasons == [.recognizedContent(count: 18, label: "Meer")])
        #expect(try #require(album.coverAssetID).rawValue.hasPrefix("own"))
        let ranks = PreviewRank.ranks(of: facts), byID = FactsByID(facts)
        let dates = Dictionary(uniqueKeysWithValues: facts.map { ($0.id, $0.asset.creationDate!) })
        #expect(Set(ranks.keys) == Set(sent.map(\.id)))
        for preferred in [nil, AssetID("wa0")] {
            #expect(PreviewPicker.cover(album.assetIDs, preferred: preferred, proposal: album.id, ranks: ranks)?.rawValue.hasPrefix("own") == true)
        }
        let tried = BeautifulCovers.candidates(album.assetIDs, lead: "wa0", own: album.id, dates: dates, ranks: ranks, count: 18, look: byID.look)
            + PreviewPicker.coverCandidates(album.assetIDs, cover: "wa0", dates: dates, ranks: ranks, favorites: byID.favorites, count: 18)
            + PreviewPicker.pick(album.assetIDs, dates: dates, cover: "wa0", count: 8, ranks: ranks)
        #expect(tried.count == 15 + 15 + 8 && tried.allSatisfy { $0.rawValue.hasPrefix("own") })
        #expect(PreviewPicker.newest(album.assetIDs, dates: dates, ranks: ranks)?.rawValue.hasPrefix("own") == true)
    }

    @Test("Their days do not count either: fifteen of one's own on four days and three forwarded on a fifth are no album")
    func daysOfOnesOwn() {
        let own = Self.pictures("own", 15, days: 0..<4)
        #expect(Self.seaAlbum(own + Self.pictures("wa", 3, days: 4..<5, forwarded: true)) == nil)
        #expect(Self.seaAlbum(own + Self.pictures("more", 3, days: 4..<5)) != nil)
    }

    // MARK: Which motifs are shown, and beside what

    @Test("Of more than eight motifs those with the most of one's own photos are shown")
    func theBiggestByOnesOwn() {
        let motifs = ["animal.dog", "animal.cat", "vehicle.car", "nature.mountain", "nature.lake", "nature.forest", "nature.flower", "vehicle.bicycle"]
            .filter { ImageTaxonomy.byID[$0] != nil && !ProposalEngine.incidentalThemes.contains($0) }
        let others = motifs + ImageTaxonomy.all.map(\.id).filter { !ProposalEngine.incidentalThemes.contains($0) && !motifs.contains($0) && $0 != "nature.sea" }
        let facts = others.prefix(8).flatMap { Self.pictures($0, 20, motif: $0) } + Self.pictures("own", 16) + Self.pictures("wa", 100, forwarded: true)
        let found = Self.suggestions(facts)
        #expect(found.open.count == ProposalEngine.maximumThemes && !found.open.contains { $0.id == Self.sea })
        #expect(found.withheld.map(\.id) == [Self.sea])
        #expect(Self.suggestions(facts, applied: [Self.sea]).open.contains { $0.id == Self.sea }, "with its album it stays")
    }

    @Test("An afternoon at the sea inside a trip is no album beside the trip because somebody sent pictures")
    func insideATrip() {
        let engine = germanEngine(), photos = Self.pictures("own", 15), sent = Self.pictures("wa", 3, forwarded: true)
        let trip = AlbumProposal(id: AlbumistID("trip"), kind: .trip, title: "Reise", assetIDs: Set(photos.map(\.id)).union(ids("t", 0..<30)))
        let theme = AlbumProposal(id: Self.sea, kind: .imageCategory("nature.sea"), title: "Meer", assetIDs: Set((photos + sent).map(\.id)))
        let alike = AlbumProposal(id: AlbumistID("lake"), kind: .imageCategory("nature.lake"), title: "See", assetIDs: Set(photos.map(\.id)))
        func kept(_ proposals: [AlbumProposal], users: Set<AlbumistID> = []) -> [AlbumistID] {
            var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
            return engine.curated(proposals, home: HomeContext(), standIns: &standIns, insideTrips: &insideTrips, users: users, facts: photos + sent).map(\.id)
        }
        #expect(kept([trip, theme]) == [trip.id])
        // The album there is already stays as it was: fifteen of its eighteen are no nine tenths.
        #expect(kept([trip, theme], users: [Self.sea]) == [trip.id, Self.sea])
        // Nor do they make two albums of the same photos.
        #expect(kept([theme, alike]).count == 1)
    }

    /// Two motifs with the same photos of one's own, and forwarded ones in the second or in both: like is compared with like. The second check
    /// found the user's own „Meer“ gone for a bigger motif, and beside it another one of the very same photos.
    @Test("Two motifs of the same photos: the user's own is weighed with all its photos, two new ones by one's own")
    func twoMotifsOfTheSamePhotos() {
        let second = "nature.lake"
        func both(_ own: Int, _ sentToo: Int = 0, onlySecond: Int = 0) -> [AssetFacts] {
            let shared = (Self.pictures("own", own) + Self.pictures("wa", sentToo, forwarded: true)).map { facts in
                var facts = facts
                facts.categories[second] = .certain
                return facts
            }
            return shared + Self.pictures("wb", onlySecond, forwarded: true, motif: second)
        }
        func open(_ facts: [AssetFacts], applied: Set<AlbumistID> = [], chosen: Set<AlbumistID> = []) -> [AlbumistID: Int] {
            Dictionary(uniqueKeysWithValues: Self.suggestions(facts, applied: applied, chosen: chosen).open.map { ($0.id, $0.assetIDs.count) })
        }
        let lake = ProposalEngine.themeID(second)
        // With an album or chosen, „Meer“ is no other name of a motif more than twice its size.
        for found in [open(both(40, onlySecond: 60), applied: [Self.sea]), open(both(40, onlySecond: 60), chosen: [Self.sea])] {
            #expect(found == [Self.sea: 40, lake: 100])
        }
        // All photos the same: one album, the user's or (both new) one of them.
        #expect(open(both(20, 10), applied: [Self.sea]).count == 1 && open(both(20, 10)).count == 1)
        // Of two new ones that with more of one's own photos stays, however many were sent.
        let more = both(18, onlySecond: 60) + Self.pictures("sea", 2)
        #expect(open(more) == [Self.sea: 20])
    }

    /// The photos of one's own were counted anew for every pair of suggestions: thirty times as long as without forwarded ones, half a
    /// minute with 30 motifs (second check, N1). Compared with the same library on the same computer, so a slow one changes nothing.
    @Test("50,000 photos in 300 trips and eight motifs: that every fifth was forwarded costs next to no time")
    func aHugeLibrary() {
        let photos = (0..<50_000).map { AssetID("photo\($0)") }, start = Fixture.date("2016-01-01 12:00"), engine = germanEngine()
        func facts(forwarded: Bool) -> [AssetFacts] {
            photos.enumerated().map { index, id in
                let asset = AssetSnapshot(id: id, kind: .image, creationDate: start.addingTimeInterval(Double(index) * 3_600))
                var facts = AssetFacts(asset: asset, contentKnown: true)
                facts.isForwarded = forwarded && index % 5 == 0
                return facts
            }
        }
        let trips = (0..<300).map { trip in
            AlbumProposal(id: AlbumistID("trip\(trip)"), kind: .trip, title: "Reise \(trip)", assetIDs: Set(photos[(trip * 160)..<(trip * 160 + 100)]))
        }
        let motifs = (0..<8).map { motif in
            AlbumProposal(id: AlbumistID("motif\(motif)"), kind: .imageCategory("motif\(motif)"), title: "Motiv \(motif)",
                          assetIDs: Set(photos.indices.filter { ($0 / 7 + motif) % 10 == 0 }.map { photos[$0] }))
        }
        func seconds(_ facts: [AssetFacts]) -> Double {
            (0..<3).map { _ in
                var standIns: [StandIn] = [], insideTrips: [AlbumProposal] = []
                let began = ContinuousClock.now
                #expect(engine.curated(trips + motifs, home: HomeContext(), standIns: &standIns, insideTrips: &insideTrips, facts: facts).count == 308)
                return (ContinuousClock.now - began) / .seconds(1)
            }.min()!
        }
        let without = seconds(facts(forwarded: false)), with = seconds(facts(forwarded: true))
        print("FORWARDED_CURATION without=\(String(format: "%.2f", without)) with=\(String(format: "%.2f", with))")
        #expect(with < without * 6 + 0.1)
    }

    // MARK: An album there is already

    @Test("An album there is already, or one the user chose, stays and is filled as before")
    func anAlbumStays() throws {
        for facts in [Self.pictures("wa", 15, forwarded: true), Self.pictures("own", 12) + Self.pictures("wa", 3, forwarded: true)] {
            for found in [Self.suggestions(facts, applied: [Self.sea]), Self.suggestions(facts, chosen: [Self.sea])] {
                let album = try #require(found.open.first { $0.id == Self.sea })
                #expect(album.assetIDs == Set(facts.map(\.id)) && album.coverAssetID != nil && found.withheld.isEmpty)
            }
        }
    }

    // MARK: The rank

    @Test("A forwarded picture shows only where nothing else is, also before blurred photos of one's own; a document stays a document")
    func rank() {
        var sent = Self.pictures("wa", 1, forwarded: true, beauty: 0.9)[0]
        #expect(PreviewRank(sent) == .forwarded)
        sent.asset.isFavorite = true
        #expect(PreviewRank(sent) == .forwarded)
        sent.contentKnown = false
        #expect(PreviewRank(sent) == .forwarded)
        sent.document = DocumentInfo(type: .letter, typeReliability: .likely, keywords: [], sensitivity: .financial)
        #expect(PreviewRank(sent) == .sensitive)

        let ranks: [AssetID: PreviewRank] = ["wa": .forwarded, "wb": .forwarded, "blurred": .unfit, "new": .unknown, "shot": .document, "card": .sensitive]
        func covers(_ ids: Set<AssetID>) -> [Set<AssetID>] {
            [Set(PreviewPicker.coverCandidates(ids, cover: "wa", dates: [:], ranks: ranks)),
             Set(BeautifulCovers.candidates(ids, lead: "wa", dates: [:], ranks: ranks, look: { _ in CoverLook(isFavorite: true) })),
             Set(BeautifulCovers.candidates(ids, own: Self.sea, dates: [:], ranks: ranks, look: { _ in CoverLook() }))]
        }
        for (ids, shown) in [(["wa", "blurred"], ["blurred"]), (["wa", "new"], ["new"]), (["wa", "photo", "blurred"], ["photo"]),
                             (["wa", "wb", "shot"], ["wa", "wb"]), (["shot", "card"], [])] as [(Set<AssetID>, Set<AssetID>)] {
            #expect(covers(ids).allSatisfy { $0 == shown }, "\(ids)")
        }
        #expect(PreviewPicker.firstSuited(["shot", "wa", "blurred"], count: 3, ranks: ranks) == ["blurred", "wa", "shot"])
        #expect(SearchStartingPoints.isPhoto("wa", ranks: ranks) && !SearchStartingPoints.isPhoto("shot", ranks: ranks))
    }
}
