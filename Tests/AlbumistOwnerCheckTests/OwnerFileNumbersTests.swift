import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistOwnerCheck
import AlbumistTestSupport

/// Whose photos these are by the running numbers of their names (T21, finding Z274), with invented ones: only counts, for the report.
struct OwnerFileNumbersTests {
    typealias Numbers = OwnerFileNumbers
    static let begin = Fixture.date("2024-01-01 08:00")
    static let day = 86_400.0

    static func photo(_ id: String, _ time: Date?, _ name: String?, _ place: GeoCoordinate? = Fixture.Places.munichHome, country: String? = "DE",
                      subtypes: MediaSubtypes = [], type: String? = nil) -> AssetFacts {
        AssetFacts(asset: AssetSnapshot(id: AssetID(id), subtypes: subtypes, creationDate: time, location: place, originalFilename: name,
                                        uniformTypeIdentifier: type),
                   place: PlaceComponents(isoCountryCode: country), placeSource: .gpsReverseGeocoded)
    }

    static func name(_ number: Int) -> String { String(format: "IMG_%04d.HEIC", number % 10_000) }

    /// Ten photos a day, of every fourteen shots ten are kept: 1,000 days, 14,000 numbers from 7,000 on, so the counter begins anew twice.
    static func own(days: Int = 1_000) -> [AssetFacts] {
        (0..<days * 10).map { shot in
            photo("own-\(shot)", begin + Double(shot / 10) * day + Double(shot % 10) * 1_800, name(7_000 + shot * 14 / 10))
        }
    }

    /// Twenty photos of one day, taken two minutes apart from noon on, with these numbers.
    static func group(_ id: String, day number: Int, from first: Int, country: String = "IT") -> [AssetFacts] {
        (0..<20).map { photo("\(id)-\($0)", begin + Double(number) * day + 14_400 + Double($0) * 120, name(first + $0), Fixture.Places.rome, country: country) }
    }

    static func trip(_ photos: [AssetFacts]) -> Trip {
        Trip(id: AlbumistID(photos[0].id.rawValue), start: begin, end: begin, geotaggedAssetIDs: photos.map(\.id), inferredAssetIDs: [],
             centroid: Fixture.Places.rome, maxDistanceFromHomeMeters: 500_000, distinctStops: 1, kind: .shortTrip)
    }

    @Test(arguments: [("IMG_4711.HEIC", 4_711), ("img_0001.jpg", 1), ("IMG_E4711.JPG", 4_711), ("IMG_4711 2.HEIC", 4_711), ("IMG_4711(1).jpeg", 4_711),
                      ("IMG_4711", 4_711), ("IMG_20260712_101233.jpg", nil), ("IMG-20260712-WA0007.jpg", nil), ("IMG_2026-07-12.jpg", nil),
                      ("IMG_471.JPG", nil), ("DSC_4711.JPG", nil), ("IMG_4711x.JPG", nil), ("IMG_", nil), ("", nil)] as [(String, Int?)])
    func onlyAnIPhonesOwnNameHasANumber(name: String, number: Int?) {
        #expect(Numbers.number(in: name) == number)
    }

    /// A friend's groups keep his numbers, others get this iPhone's number on the day they come: each is found, and no own photo is lost, also
    /// where the counter begins anew.
    @Test func strangersFallOutOfTheRow() throws {
        let own = Self.own(), row = { (day: Int) in 7_000 + day * 14 }
        // Far from what this iPhone counts on that day.
        let kept = [100, 300, 500, 700].map { Self.group("kept\($0)", day: $0, from: row($0) + 4_000) }
        // The numbers of forty days later.
        let given = [200, 400].map { Self.group("given\($0)", day: $0, from: row($0 + 40)) }
        var added = Dictionary(uniqueKeysWithValues: own.compactMap { photo in photo.asset.creationDate.map { (photo.id, $0 + 5) } })
        for photo in given.joined() { added[photo.id] = try #require(photo.asset.creationDate) + 40 * Self.day }
        for photo in kept.joined() { added[photo.id] = try #require(photo.asset.creationDate) + 9 * Self.day }
        let mine = Array(own[6_000..<6_100])
        let found = Numbers(own + kept.joined() + given.joined(), trips: (kept + given + [mine]).map(Self.trip), countries: ["DE", "IT"], added: added)

        // The very first and last photo have nothing around them.
        #expect(found.tallies[.untold]?.photos == 2)
        #expect(found.tallies[.row]?.photos == own.count - 2 && found.tallies[.out]?.photos == 80 && found.tallies[.came]?.photos == 40,
                "\(found.tallies)")
        #expect(found.tallies[.row]?.late == 0 && found.tallies[.out]?.late == 80 && found.tallies[.out]?.placed == 80)
        #expect(found.tallies[.row]?.trips == 1 && found.tallies[.out]?.trips == 4 && found.tallies[.came]?.trips == 2)
        // Italy hangs on both kinds, on neither with nine of ten; Germany is his but for the two photos.
        #expect(found.tallies[.out]?.countries == 0 && found.tallies[.row]?.countries == 0 && found.tallies[.row]?.countriesNearly == 1)
        #expect(found.verdicts == [.own: 1, .foreign: 6], "\(found.verdicts)")
        #expect(found.foreignLate == 6 && found.foreignCountries == 1)
        #expect(found.asked == 120 && found.chance.row < 0.02 && found.chance.came < 0.03 && abs(found.rounds - 1.4) < 0.01, "\(found.chance), \(found.rounds)")
    }

    /// He was there too: a trip with a fifth of his own photos is not a stranger's, and the few ones do not become his.
    @Test func aTripOfBothIsNoStrangers() {
        let own = Self.own(days: 200), friends = Self.group("friend", day: 100, from: 2_000)
        let some = own.filter { ["own-1000", "own-1001", "own-1002", "own-1003", "own-1004"].contains($0.id.rawValue) }
        let found = Numbers(own + friends, trips: [Self.trip(friends + some)], countries: ["IT"], added: [:])
        #expect(found.verdicts == [.both: 1] && found.tallies[.out]?.photos == 20 && found.foreignCountries == 0)
        #expect(found.tallies[.out]?.countries == 1 && found.asked == 0 && found.tallies[.came] == nil)
    }

    /// A new iPhone that begins to count at 1, and a backward step of shots of one second, leave the row whole.
    @Test func aNewIPhoneAndOneSecondAreTheSameRow() {
        let old = Self.own(days: 100)
        let new = (0..<800).map { Self.photo("new-\($0)", Self.begin + 100 * Self.day + Double($0) * 3_600, Self.name(1 + $0)) }
        var swapped = old
        swapped[500].asset.originalFilename = old[501].asset.originalFilename
        swapped[501].asset.originalFilename = old[500].asset.originalFilename
        let found = Numbers(swapped + new, trips: [], countries: [], added: [:])
        #expect(found.tallies[.out] == nil && (found.tallies[.untold]?.photos ?? 0) <= 4, "\(found.tallies)")
    }

    /// „Keine Nummer ist auch eine Nummer“: by a camera's kind or name, by a messenger's, by another name, and no name at all.
    @Test func noNumberIsAKindToo() {
        let time = Self.begin
        var inAlbum = Self.photo("album", time, "bild.jpg")
        inAlbum.isForwarded = true
        let photos = [Self.photo("live", time, "3F2504E0-4F89.JPG", subtypes: .livePhoto), Self.photo("heic", time, "a.HEIC"),
                      Self.photo("nikon", time, "DSC_0815.JPG"),
                      Self.photo("whatsapp", time, "IMG-20260712-WA0007.jpg", nil), inAlbum, Self.photo("saved", time, "3F2504E0-4F89.JPG", nil),
                      Self.photo("nameless", time, nil), Self.photo("empty", time, ""), Self.photo("undated", nil, "IMG_4711.JPG")]
        let trips = [Self.trip(Array(photos[0...2])), Self.trip(Array(photos[3...5]))]
        let found = Numbers(photos, trips: trips, countries: ["DE"], added: ["saved": time + 90_000])
        #expect(found.tallies.mapValues(\.photos) == [.camera: 3, .messenger: 2, .other: 1, .nameless: 2, .untold: 1])
        #expect(found.tallies[.camera]?.trips == 1 && found.tallies[.messenger]?.trips == 0 && found.tallies[.other]?.late == 1)
        #expect(found.verdicts == [.untold: 2])
    }

    @Test func anEmptyLibraryIsNoError() {
        let found = Numbers([], trips: [], countries: [], added: [:])
        #expect(found.tallies.isEmpty && found.lines.count == 2)
        let one = Numbers([Self.photo("a", Self.begin, "IMG_0001.JPG")], trips: [], countries: [], added: [:])
        #expect(one.tallies[.untold]?.photos == 1)
    }

    /// The best chain by trying every one, in small rows of any numbers.
    @Test func theChainIsTheBestOne() {
        var random = OwnerEdits.Dice(seed: 274)
        for _ in 0..<300 {
            let numbers = (0..<Int.random(in: 1...9, using: &random)).map { _ in Int.random(in: 1...9_999, using: &random) }
            let cost = Double.random(in: 0.5...4, using: &random), chain = OwnerNumberRow.chain(numbers, cost: cost)
            func worth(_ chain: [Int]) -> Double {
                let steps = zip(chain, chain.dropFirst()).map { OwnerNumberRow.steps(from: numbers[$0], to: numbers[$1]) }
                return Double(chain.count) - cost * Double(steps.reduce(0, +)) / Double(OwnerNumberRow.round)
            }
            let best = (1..<(1 << numbers.count)).map { set in worth(numbers.indices.filter { set & (1 << $0) != 0 }) }.max() ?? 0
            #expect(abs(worth(chain) - best) < 1e-9, "\(numbers), cost \(cost): \(chain)")
        }
    }

    /// The report has the counts whether Photos says when the photos came or not, and never a name.
    @Test func theReportHasTheCountsOnly() async throws {
        let world = try await OwnerCheckWorld()
        var around = world.surroundings()
        around.added = { photos in Dictionary(uniqueKeysWithValues: photos.map { ($0, OwnerCheckWorld.made) }) }
        let lines = try await world.work.run(around, made: OwnerCheckWorld.made).diagnosis.filter { $0.hasPrefix("running number") }
        #expect(lines.count >= 3 && lines[0].hasPrefix("running numbers: 0 photos have one") && !lines.joined().contains("GEHEIM"), "\(lines)")
        around.added = { _ in throw CocoaError(.featureUnsupported) }
        let silent = try await world.work.run(around, made: OwnerCheckWorld.made).diagnosis
        #expect(silent.contains("photos added later than taken: Photos did not say") && silent.contains { $0.hasPrefix("running numbers: ") })
        #expect(try await !world.report().diagnosis.contains { $0.hasPrefix("running number") })
    }
}
