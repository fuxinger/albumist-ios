import Foundation
import Testing
import AlbumistTestSupport
@testable import AlbumistCore

/// E30-132 (Fuchs 23.12.2026; finding Z257: the picture of a trip was a photo drawn by lot, once one of an injury): a trip shows its most
/// beautiful photo, favourites first, calmly while photos come in, and a country not the picture of its trip.
@Suite("Covers: the most beautiful photo")
struct BeautifulCoversTests {
    struct Photo {
        var id: AssetID
        var hour: Int?
        var beauty: Double?
        var favorite = false
        var trip: AlbumistID?
        var rank = PreviewRank.photo
    }

    static func candidates(_ photos: [Photo], lead: AssetID? = nil, own: AlbumistID? = nil, count: Int = 4) -> [AssetID] {
        let byID = Dictionary(photos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let dates = byID.compactMapValues { $0.hour.map { Date(timeIntervalSince1970: Double($0) * 3_600) } }
        return BeautifulCovers.candidates(photos.map(\.id), lead: lead, own: own, dates: dates,
                                          ranks: byID.compactMapValues { $0.rank == .photo ? nil : $0.rank }, count: count) { id in
            byID[id].map { CoverLook(isFavorite: $0.favorite, beauty: $0.beauty, trip: $0.trip) } ?? CoverLook()
        }
    }

    /// p0 the oldest, an hour apart.
    static func photos(_ beauty: [Double?], prefix: String = "p", trip: AlbumistID? = nil) -> [Photo] {
        beauty.enumerated().map { Photo(id: AssetID("\(prefix)\($0.offset)"), hour: $0.offset, beauty: $0.element, trip: trip) }
    }

    @Test("The most beautiful photo leads; the newest good one is the last that is tried")
    func mostBeautiful() {
        #expect(Self.candidates(Self.photos([0.2, 0.9, 0.5, 0.7, 0.1, 0.3])) == ["p1", "p3", "p2", "p5"])
        // The newest one is dark: no reason to try it.
        #expect(Self.candidates(Self.photos([0.2, 0.9, 0.5, 0.7, 0.3, -0.2])) == ["p1", "p3", "p2", "p4"])
        #expect(Self.candidates(Self.photos([0.2, 0.9, 0.5]), count: 1) == ["p1"])
        #expect(Self.candidates(Self.photos([0.2, 0.9])) == ["p1", "p0"])
        #expect(Self.candidates([]).isEmpty && Self.candidates(Self.photos([0.2]), count: 0).isEmpty)
    }

    @Test("Favourites first, among them the most beautiful, however Vision rates them")
    func favourites() {
        var photos = Self.photos([0.2, 0.9, -0.8, 0.4, 0.6])
        photos[2].favorite = true
        #expect(Self.candidates(photos).first == "p2")
        photos[3].favorite = true
        #expect(Array(Self.candidates(photos).prefix(3)) == ["p3", "p2", "p1"])
    }

    @Test("Without a rating a photo counts as the middle: after the beautiful ones, before the dark ones")
    func unrated() {
        #expect(Self.candidates(Self.photos([nil, 0.3, -0.3])) == ["p1", "p0", "p2"])
        #expect(CoverLook(beauty: .nan).step == 0 && CoverLook(beauty: .infinity).step == 0 && CoverLook().step == 0)
        #expect(CoverLook(beauty: 7).step == 10 && CoverLook(beauty: -7).step == -10)
        #expect(CoverLook(beauty: 0.64).step == 6 && CoverLook(beauty: 0.66).step == 7)
    }

    @Test("A new photo becomes the cover only when it is clearly more beautiful")
    func calm() {
        #expect(Self.candidates(Self.photos([0.3, 0.71, 0.74])).first == "p1")
        #expect(Self.candidates(Self.photos([0.3, 0.71, 0.82])).first == "p2")
        // Whatever comes in one hour after another: rarely, and never to a less beautiful one.
        var random = SeededRandom(seed: 180), changes = 0
        for _ in 0..<20 {
            var photos: [Photo] = [], shown: AssetID?
            for hour in 0..<150 {
                photos.append(Photo(id: AssetID("p\(hour)"), hour: hour, beauty: min(1, 0.5 + Double(random.next() % 1_000) / 1_000 * 0.9 - 0.45)))
                let now = Self.candidates(photos).first
                if let shown, now != shown {
                    changes += 1
                    #expect(now == photos[hour].id)
                }
                shown = now
            }
        }
        #expect(changes <= 20 * 4, "\(changes) times in 20 trips of 150 photos")
    }

    @Test("Unfit photos are the cover only alone, the least bad first; documents and sensitive ones never")
    func unfit() {
        var photos = Self.photos([-0.9, -0.6, 0.8, 0.9, 0.95])
        (photos[0].rank, photos[1].rank, photos[2].rank, photos[3].rank) = (.unfit, .unfit, .document, .sensitive)
        #expect(Self.candidates(photos) == ["p4"])
        #expect(Self.candidates(Array(photos.prefix(4))) == ["p1", "p0"])
        #expect(Self.candidates([photos[2], photos[3]], lead: "p2").isEmpty)
        photos[4].rank = .unknown
        #expect(Self.candidates(photos) == ["p4"])
    }

    @Test("Photos not analysed yet come after the others, before the analysis the suggestion's own first, then the newest")
    func notAnalysed() {
        var photos = Self.photos([nil, 0.1, nil, nil])
        for index in [0, 2, 3] { photos[index].rank = .unknown }
        #expect(Self.candidates(photos, lead: "p0") == ["p1", "p0", "p3", "p2"])
        photos[1].rank = .unknown
        #expect(Self.candidates(photos, lead: "p1") == ["p1", "p3", "p2", "p0"])
    }

    @Test("What another screen showed leads, unless it is dark or not among them")
    func lead() {
        let photos = Self.photos([0.2, 0.9, -0.3, 0.5, 0.6])
        #expect(Self.candidates(photos, lead: "p0") == ["p0", "p1", "p4", "p3"])
        #expect(Self.candidates(photos, lead: "p2").first == "p1")
        #expect(Self.candidates(photos, lead: "x").first == "p1")
        // Also one that is not among the best few.
        let many = Self.photos((0..<40).map { 0.02 * Double($0) })
        #expect(Self.candidates(many, lead: "p3").first == "p3")
        // The newest good one stays the last that is tried, whoever leads: Photos keeps it on the iPhone the longest (Z524).
        let falling = Self.photos((0..<40).map { 0.9 - 0.01 * Double($0) })
        #expect(Self.candidates(falling) == ["p0", "p1", "p2", "p39"])
        #expect(Self.candidates(falling, lead: "p20") == ["p20", "p0", "p1", "p39"])
        #expect(Self.candidates(falling, lead: "p39") == ["p39", "p0", "p1", "p2"])
    }

    @Test("A country shows none of its trips' pictures, and its town another one of its best")
    func ofItsOwn() throws {
        let rome = Self.photos((0..<60).map { Double($0 % 10) / 10 }, prefix: "r", trip: AlbumistID("rome"))
        let naples = Self.photos((0..<60).map { Double($0 % 7) / 8 }, prefix: "n", trip: AlbumistID("naples"))
        let trips = [Self.candidates(rome)[0], Self.candidates(naples)[0]]
        var shown: Set<AssetID> = []
        for name in ["italy", "lazio", "campania", "2026", "summer"] {
            let covers = Self.candidates(rome + naples, own: AlbumistID(name))
            #expect(covers.count == 4 && Set(covers).isDisjoint(with: trips), "\(name): \(covers)")
            let beauty = try #require((rome + naples).first { $0.id == covers[0] }?.beauty)
            #expect(beauty >= 0.7, "\(name) shows one of its best")
            shown.insert(covers[0])
        }
        #expect(shown.count >= 3, "five suggestions of the same photos show \(shown.count) pictures")
        // A photo of a trip each and nothing else: then one of them, the whole choice is there.
        let one = [rome[9], naples[6]]
        #expect(Set(Self.candidates(one, own: AlbumistID("italy"))) == ["r9", "n6"])
        // Dark photos are not drawn while there are others.
        let dark = Self.photos(Array(repeating: -0.3, count: 30) + [0.4], prefix: "d")
        for name in ["a", "b", "c", "d"] { #expect(Self.candidates(dark, own: AlbumistID(name)).first == "d30") }
    }

    @Test("A country's picture stays while photos come in")
    func ofItsOwnCalm() {
        var random = SeededRandom(seed: 7), changes = 0, photos: [Photo] = [], shown: AssetID?
        for hour in 0..<600 {
            photos.append(Photo(id: AssetID("p\(hour)"), hour: hour, beauty: Double(random.next() % 1_000) / 1_000, trip: AlbumistID("t\(hour / 100)")))
            let now = Self.candidates(photos, own: AlbumistID("italy")).first
            if hour > 100, now != shown { changes += 1 }
            shown = now
        }
        #expect(changes <= 6, "\(changes) times in 500 photos")
    }

    /// Against the rule written down once more, sorting everything: the same whatever the order of the photos.
    @Test("The same as sorting all photos, in any order", arguments: 0..<40)
    func asWrittenDown(seed: Int) {
        var random = SeededRandom(seed: UInt64(seed))
        func roll(_ count: Int) -> Int { Int(random.next() % UInt64(count)) }
        let ranks: [PreviewRank] = [.photo, .photo, .photo, .unknown, .unfit, .document, .sensitive]
        let photos = (0..<(1 + roll(70))).map { index in
            Photo(id: AssetID("p\(index)"), hour: roll(9) == 0 ? nil : roll(50), beauty: roll(6) == 0 ? nil : Double(roll(200)) / 100 - 1,
                  favorite: roll(12) == 0, trip: roll(3) == 0 ? nil : AlbumistID("t\(roll(4))"), rank: seed % 4 == 0 ? .unfit : ranks[roll(ranks.count)])
        }
        let expected = Self.sorted(photos)
        #expect(Self.candidates(photos) == expected)
        #expect(Self.candidates(photos.reversed()) == expected)
        #expect(Self.candidates(photos.shuffled(using: &random) + photos.prefix(3)) == expected)
        let own = Self.candidates(photos, own: AlbumistID("italy"))
        #expect(own == Self.candidates(photos.reversed(), own: AlbumistID("italy")) && Set(own).count == own.count)
        #expect(own.count == expected.count && Set(own).isSubset(of: Set(photos.map(\.id))))
    }

    static func sorted(_ photos: [Photo]) -> [AssetID] {
        func order(_ a: Photo, _ b: Photo, _ newest: Bool) -> Bool {
            if a.hour == b.hour { return a.id < b.id }
            guard let x = a.hour, let y = b.hour else { return a.hour != nil }
            return newest ? x > y : x < y
        }
        func step(_ photo: Photo) -> Int { CoverLook(beauty: photo.beauty).step }
        func best(_ rank: PreviewRank) -> [Photo] {
            photos.filter { $0.rank == rank }.sorted { a, b in
                a.favorite != b.favorite ? a.favorite : step(a) != step(b) ? step(a) > step(b) : order(a, b, false)
            }
        }
        var ordinary = best(.photo)
        let good = ordinary.filter { $0.favorite || step($0) >= 0 }
        if ordinary.count > 4 {
            ordinary = Array(ordinary.prefix(4))
            if let newest = good.min(by: { order($0, $1, true) }), !ordinary.contains(where: { $0.id == newest.id }) { ordinary[3] = newest }
        }
        let unseen = photos.filter { $0.rank == .unknown }.sorted { $0.favorite != $1.favorite ? $0.favorite : order($0, $1, true) }
        let found = (ordinary + unseen).prefix(4).map(\.id)
        return found.isEmpty ? best(.unfit).prefix(4).map(\.id) : found
    }

    @Test("The facts know what a cover needs, and say when it changed")
    func factsKnow() {
        var facts = SuggestionCoversTests.facts(5) { index, fact in fact.asset.isFavorite = index == 2 }
        let known = FactsByID(facts)
        #expect(known.look("p2") == CoverLook(isFavorite: true, beauty: 0.4, trip: AlbumistID("trip")))
        #expect(known.look("x") == CoverLook())
        #expect(FactsByID(facts.reversed()).looksMark == known.looksMark)
        facts[3].aestheticsScore = 0.41 // the same step: no cover changes
        #expect(FactsByID(facts).looksMark == known.looksMark)
        facts[3].aestheticsScore = 0.8
        let rated = FactsByID(facts)
        #expect(rated.looksMark != known.looksMark)
        facts[3].tripID = AlbumistID("other")
        #expect(FactsByID(facts).looksMark != rated.looksMark)
    }
}
