import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// The same picture loaded into the library again counts as one shot (BEFUNDE Z711), as a burst does (E30-58), and a copy that lost its
/// place is not offered beside its original. Written from `uebergabe/z711-sollwerte.md` (A227), cases 1 and 4 to 8.
extension ProposalCurationRuleTests {
    /// `photos` with `copies` smaller copies of each, taken at the same moment and place.
    static func loadedAgain(_ photos: [AssetSnapshot], copies: Int = 1, change: (inout AssetSnapshot) -> Void = { _ in }) -> [AssetSnapshot] {
        photos.flatMap { photo in
            (0..<copies).map { number in
                var copy = photo
                copy.id = AssetID("\(photo.id.rawValue)-copy\(number)")
                (copy.pixelWidth, copy.pixelHeight) = (2_048, 1_536)
                change(&copy)
                return copy
            }
        }
    }

    /// Case 1, and more copies of fewer photos.
    @Test(arguments: [(3, 1), (4, 1), (2, 4), (1, 9)])
    func copiesMakeNoTripOfAFewPhotos(photos: Int, copies: Int) {
        var (assets, ids) = marrakesh(independent: photos)
        // Of a full second five are the most (`aDayOfScansWithOneTimeCounts`), of an iPhone's fraction any number.
        if copies > 4 { for index in assets.indices where ids.contains(assets[index].id) { assets[index].creationDate?.addTimeInterval(0.37) } }
        let again = Self.loadedAgain(assets.filter { ids.contains($0.id) }, copies: copies)
        #expect(again.count + photos > 5)
        #expect(analysis(assets).trips.isEmpty)
        let analysis = analysis(assets + again)
        #expect(analysis.trips.isEmpty, "no trip, so no country")
        #expect(germanEngine().proposals(for: analysis).allSatisfy { $0.kind != .trip })
    }

    /// Case 4: the album is suggested as without the copies, and they may all be in it.
    @Test func aTripOfItsOwnKeepsTheCopies() {
        let (assets, ids) = marrakesh(independent: 5), again = Self.loadedAgain(assets.filter { ids.contains($0.id) })
        let albums = tripAlbums(assets + again), before = tripAlbums(assets)
        #expect(albums.count == 1 && before.count == 1)
        #expect(albums.first?.title == before.first?.title && albums.first?.assetIDs == Set(ids + again.map(\.id)))
    }

    /// Case 5: another moment, another place, another shape or kind: another shot.
    @Test func anotherShotCounts() {
        let (assets, ids) = marrakesh(independent: 3), own = assets.filter { ids.contains($0.id) }
        func isTrip(_ change: (inout AssetSnapshot) -> Void) -> Bool { !tripAlbums(assets + Self.loadedAgain(own, change: change)).isEmpty }
        #expect(!isTrip { _ in })
        #expect(isTrip { $0.creationDate?.addTimeInterval(0.1) })
        #expect(isTrip { $0.location?.latitude += 0.000_2 })
        #expect(isTrip { ($0.pixelWidth, $0.pixelHeight) = (2_048, 2_048) })
        #expect(isTrip { $0.kind = .video })
        // What the file rounds is no difference: the time to a thousandth of a second, the place to a hundredth of an arc second.
        #expect(!isTrip { $0.creationDate?.addTimeInterval(0.000_4); $0.location?.longitude += 0.000_002 })
        // Unknown sizes are surely nothing.
        #expect(isTrip { ($0.pixelWidth, $0.pixelHeight) = (0, 0) })
    }

    /// Scans to which a tool gave one time a day and one place, all of one shape: every one is a photo, and the trip stays.
    @Test func aDayOfScansWithOneTimeCounts() {
        let (assets, _) = marrakesh(independent: 0)
        func trips(perDay: Int, fraction: Double = 0) -> [Int] {
            let scans = (0..<3 * perDay).map { number in
                AssetSnapshot(id: AssetID("scan-\(number)"),
                              creationDate: Fixture.date("2025-05-03 12:00").addingTimeInterval(Double(number / perDay) * 86_400 + fraction),
                              location: Self.marrakeshSpot, pixelWidth: 1_800, pixelHeight: 1_200)
            }
            return tripAlbums(assets + scans).map(\.assetIDs.count)
        }
        #expect(trips(perDay: 10) == [30])
        #expect(trips(perDay: 6) == [18])
        // As few as a picture's copies, or at one fraction of a second: three shots.
        #expect(trips(perDay: 5).isEmpty)
        #expect(trips(perDay: 10, fraction: 0.37).isEmpty)
    }

    @Test func aCopyOfAPhotoInABurstBelongsToTheBurst() {
        let (assets, _) = marrakesh(independent: 4, burst: 6)
        let frames = assets.filter { $0.burstIdentifier != nil }
        let again = Self.loadedAgain(frames) { $0.burstIdentifier = nil }
        let facts = (assets + again).map { AssetFacts(asset: $0) }, profile = LibraryProfile(facts: facts, trips: [])
        #expect(profile.shots(in: (frames + again).map(\.id)) == 1)
        #expect(profile.shots(in: again.map(\.id)) == 1)
    }

    /// Two pictures without a place and with the same full second (saved together from a chat, scanned): two shots.
    @Test func picturesWithoutAPlaceStayTheirOwnShots() {
        let date = Fixture.date("2025-05-03 09:00")
        let pictures = (0..<4).map { AssetSnapshot(id: AssetID("p\($0)"), creationDate: date, pixelWidth: 1_600, pixelHeight: 1_200) }
        #expect(LibraryProfile(facts: pictures.map { AssetFacts(asset: $0) }, trips: []).shots(in: pictures.map(\.id)) == 4)
        #expect(SameShot.copies(in: pictures).isEmpty)
    }

    /// Cases 6 to 8.
    @Test func aCopyWithoutItsPlaceIsNotOfferedBesideItsOriginal() throws {
        var (assets, ids) = marrakesh(independent: 6)
        // An iPhone's photo has a fraction of a second; the copies are of the third.
        let index = try #require(assets.firstIndex { $0.id == ids[2] })
        assets[index].creationDate?.addTimeInterval(0.37)
        let original = assets[index]
        func offers(overrides: OverrideSet = OverrideSet(), _ change: (inout AssetSnapshot) -> Void) throws -> Bool {
            let copy = Self.loadedAgain([original]) { $0.location = nil; change(&$0) }[0]
            let album = try #require(tripAlbums(assets + [copy], overrides: overrides).first)
            #expect(album.optionalAssetIDs.contains(copy.id) != (album.unofferedAssetIDs?.contains(copy.id) == true), "it belongs to these days")
            #expect(!album.assetIDs.contains(copy.id))
            return album.optionalAssetIDs.contains(copy.id)
        }
        #expect(try !offers { _ in }, "the same moment")
        #expect(try !offers { $0.creationDate?.addTimeInterval(-0.37) }, "the full second")
        #expect(try offers { $0.creationDate?.addTimeInterval(0.2) }, "another moment of that second")
        #expect(try offers { $0.creationDate?.addTimeInterval(-1.37) }, "another second")
        #expect(try offers { ($0.pixelWidth, $0.pixelHeight) = (2_048, 1_152) }, "another shape")
        #expect(try offers { $0.kind = .video })
        // The original is not in the album.
        let taken = UserOverride(scope: .asset(original.id), decision: .ignoreAsset)
        #expect(try offers(overrides: OverrideSet([taken])) { _ in })
        let trip = try #require(tripAlbums(assets).first).id
        let takenOut = UserOverride(scope: .assetInSource(original.id, trip), decision: .neverAdd)
        #expect(try offers(overrides: OverrideSet([takenOut])) { _ in })
    }
}

/// `SameShot.copies` against comparing each photo with every one before it.
@Suite("The same picture loaded again")
struct SameShotTests {
    @Test func findsWhatComparingEachFinds() {
        var random = SeededRandom(seed: 711), foundMany = false
        for _ in 0..<300 {
            let photos = (0..<Int.random(in: 0...160, using: &random)).map { number in
                let taken = Double(Int.random(in: 0..<4, using: &random)) + ([0, 0.25, 0.999_7].randomElement(using: &random) ?? 0)
                return AssetSnapshot(id: AssetID("p\(number)"), kind: Int.random(in: 0..<9, using: &random) == 0 ? .video : .image,
                              creationDate: Int.random(in: 0..<9, using: &random) == 0 ? nil : Date(timeIntervalSinceReferenceDate: taken),
                              location: Int.random(in: 0..<9, using: &random) == 0 ? nil
                                  : GeoCoordinate(latitude: 10 + Double(Int.random(in: 0..<2, using: &random)), longitude: 20),
                              pixelWidth: [4_032, 2_016].randomElement(using: &random)!, pixelHeight: [3_024, 1_512].randomElement(using: &random)!)
            }
            var firsts: [AssetSnapshot] = [], expected: [AssetID: AssetID] = [:]
            for photo in photos {
                if let first = firsts.first(where: { SameShot.isSame($0, photo) }) { expected[photo.id] = first.id } else { firsts.append(photo) }
            }
            // Six or more of one full second are shots of their own.
            for first in firsts where expected.values.count(where: { $0 == first.id }) > 4 {
                guard let time = first.creationDate?.timeIntervalSinceReferenceDate, abs(time - time.rounded(.down) - 0.25) > 0.1 else { continue }
                expected = expected.filter { $0.value != first.id }
                foundMany = true
            }
            #expect(SameShot.copies(in: photos) == expected)
        }
        #expect(foundMany)
    }

    /// Smaller by any factor, to the pixel.
    @Test func aSmallerCopyHasTheSameShape() {
        func photo(_ width: Int, _ height: Int) -> AssetSnapshot { AssetSnapshot(id: "p", pixelWidth: width, pixelHeight: height) }
        for (width, height) in [(4_032, 3_024), (3_024, 4_032), (5_712, 4_284), (4_032, 2_268), (1_179, 2_556)] {
            for longest in [320, 1_080, 1_600, 2_048] {
                let scale = Double(longest) / Double(max(width, height))
                let small = photo(Int((Double(width) * scale).rounded()), Int((Double(height) * scale).rounded()))
                #expect(SameShot.hasSameAspectRatio(photo(width, height), small) && SameShot.hasSameAspectRatio(small, photo(width, height)))
                #expect(!SameShot.hasSameAspectRatio(photo(height, width), small))
            }
        }
        #expect(!SameShot.hasSameAspectRatio(photo(0, 0), photo(0, 0)))
    }
}
