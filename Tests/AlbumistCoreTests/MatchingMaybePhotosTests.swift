import Foundation
import Testing
@testable import AlbumistCore
import AlbumistTestSupport

/// Fuchs' iPhone, 17.12.2026 (A160 F13, „Völlig bescheuert“): a trip of 83 photos with a place and 34 without one from
/// the same days („Vielleicht passend“). His own album already held all 83 and 37 more; the suggestion said „Ähnliches
/// Album gefunden … Albumist legt ein neues Album an“ and offered to make a second album of the same trip. The photos
/// Albumist itself counts as maybe belonging to the trip counted against his album as photos of something else.
@Suite("Matching: the maybe photos of a trip are not other photos (A160 F13)")
struct MatchingMaybePhotosTests {
    let matcher = AlbumMatcher()

    func trip(optional: Set<AssetID>, located: Range<Int> = 0..<83) -> AlbumProposal {
        AlbumProposal(id: AlbumistID("trip-stadt"), kind: .trip, title: "Stadt 2025", folderPath: ["Reisen", "Land"],
                      assetIDs: ids("trip", located), optionalAssetIDs: optional)
    }

    /// His case: the album is the trip with its photos without a place, and 3 more: complete, 3 other photos.
    @Test func anAlbumWithTheTripAndItsMaybePhotosIsTheTrip() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land - Stadt",
                                       assetIDs: ids("trip", 0..<83).union(ids("maybe", 0..<34)).union(ids("x", 0..<3)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.albumID == "own")
        #expect(result.reasons == [.albumContains(album: "Land - Stadt", contained: 83, total: 83),
                                   .albumHasOtherItems(album: "Land - Stadt", count: 3)])
    }

    /// The album misses three photos of the trip: it is the trip's album, and Albumist adds them (it was a possible
    /// match, and a second album of the trip).
    @Test func anAlbumWithMostOfTheTripAndItsMaybePhotosIsExtended() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land - Stadt", assetIDs: ids("trip", 0..<80).union(ids("maybe", 0..<34)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .extendable)
        #expect(result.reasons.contains(.missingItems(count: 3)))
    }

    /// The control: an album with the trip and 37 photos of other times stays a broader album (a new trip album is right).
    @Test func anAlbumWithTheTripAndOtherTimesStaysBroader() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Land", assetIDs: ids("trip", 0..<83).union(ids("other", 0..<37)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .possibleMatch)
        #expect(result.reasons.contains(.albumHasOtherItems(album: "Land", count: 37)))
    }

    /// Without maybe photos in the album nothing changes: 83 and 3 others is complete as before.
    @Test func anAlbumWithoutTheMaybePhotosIsJudgedAsBefore() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "own", title: "Stadt", assetIDs: ids("trip", 0..<83).union(ids("x", 0..<3)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.metrics == OverlapMetrics(proposalCount: 83, albumCount: 86, intersection: 83))
    }

    /// Fable review of F13, M1: a few photos of the trip among many of its maybe photos („Feier“, a chat with pictures of
    /// those days) do not make the album the trip's. It stays a weak overlap, and the trip gets its own album (before, 15
    /// photos of the trip were to go into „Feier“ by default).
    @Test(arguments: [("Feier", 20, 5, 50), ("Chat", 12, 3, 300)])
    func aFewTripPhotosAmongManyMaybePhotosAreNoTripAlbum(title: String, located: Int, shared: Int, maybe: Int) throws {
        let proposal = trip(optional: ids("maybe", 0..<maybe), located: 0..<located)
        let album = CollectionSnapshot(id: "own", title: title, assetIDs: ids("trip", 0..<shared).union(ids("maybe", 0..<maybe)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .ambiguous)
        #expect(result.reasons == [.weakOverlapOnly(album: title, shared: shared)])
    }

    /// Fable review of F13, M2: the album with the whole trip stays its complete album next to one with most of the trip
    /// and its maybe photos, which looks the better fit now (at launch the trip became „Mehrere passende Alben“); and, by
    /// the same rule, next to one with most of the trip alone (as next to an album of the trip's name, `wholeElsewhere`).
    @Test(arguments: [true, false])
    func theAlbumWithTheWholeTripStaysCompleteNextToOneWithMostOfIt(withMaybePhotos: Bool) throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let whole = CollectionSnapshot(id: "a", title: "Land", assetIDs: ids("trip", 0..<83).union(ids("other", 0..<20)))
        let most = CollectionSnapshot(id: "b", title: "Fotos Juni",
                                      assetIDs: ids("trip", 0..<70).union(withMaybePhotos ? ids("maybe", 0..<34) : []))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([whole, most]))[proposal.id])
        #expect(result.status == .alreadyComplete)
        #expect(result.best?.albumID == "a")
        #expect(result.reasons == [.albumContains(album: "Land", contained: 83, total: 83), .albumHasOtherItems(album: "Land", count: 20)])
        #expect(result.alternatives.map(\.albumID) == ["b"])
    }

    /// The album Albumist made or extended for the trip stays its album next to another one with all of it: it is filled
    /// again, never a second album of the trip, and the other album is left alone.
    @Test func theTripsOwnAlbumStaysItsAlbumNextToAnotherWithAllOfIt() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let whole = CollectionSnapshot(id: "a", title: "Land", assetIDs: ids("trip", 0..<83).union(ids("other", 0..<20)))
        let made = CollectionSnapshot(id: "made", title: "Stadt 2025", assetIDs: ids("trip", 0..<70).union(ids("maybe", 0..<34)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([whole, made]),
                                                assignments: [proposal.id: "made"])[proposal.id])
        #expect(result.status == .extendable)
        #expect(result.best?.albumID == "made")
        #expect(result.reasons.contains(.missingItems(count: 13)))
    }

    /// The album Albumist made for the trip that holds only its maybe photos is still its album (Fable review of F13):
    /// it is filled again instead of a second album of the trip.
    @Test func theTripsAlbumWithOnlyItsMaybePhotosStaysItsAlbum() throws {
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "made", title: "Kamera", assetIDs: ids("maybe", 0..<34))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]),
                                                assignments: [proposal.id: "made"])[proposal.id])
        #expect(result.status == .extendable)
        #expect(result.best?.albumID == "made")
    }

    /// An album Albumist made for another suggestion of the same days (a period) with the trip and its maybe photos is
    /// not the trip's album (Fable review of F13): the trip gets its own album, as before.
    @Test func anAlbumOfAnotherSuggestionWithTheMaybePhotosLeavesTheTripItsOwnAlbum() throws {
        let days = ids("trip", 0..<83).union(ids("maybe", 0..<34))
        let period = AlbumProposal(id: AlbumistID("period"), kind: .customPeriod, title: "Fest", folderPath: [], assetIDs: days)
        let proposal = trip(optional: ids("maybe", 0..<34))
        let album = CollectionSnapshot(id: "made", title: "Fest", assetIDs: days)
        let results = matcher.match([period, proposal], against: CollectionInventory([album]), assignments: [period.id: "made"])
        #expect(results[proposal.id]?.status == .newAlbumRequired)
        #expect(results[period.id]?.status == .alreadyComplete)
    }

    /// A maybe photo that is also a photo of the suggestion is its photo and is left out nowhere (only
    /// `AlbumProposal.init` keeps the two apart; Fable review of F13): 83 and 60 others stay a possible match.
    @Test func aMaybePhotoThatIsAlsoATripPhotoIsNotLeftOut() throws {
        var proposal = trip(optional: ids("maybe", 0..<34))
        proposal.optionalAssetIDs.formUnion(ids("trip", 0..<40))
        let album = CollectionSnapshot(id: "own", title: "Land", assetIDs: ids("trip", 0..<83).union(ids("x", 0..<60)))
        let result = try #require(matcher.match([proposal], against: CollectionInventory([album]))[proposal.id])
        #expect(result.status == .possibleMatch)
        #expect(result.reasons.contains(.albumHasOtherItems(album: "Land", count: 60)))
    }

    /// A place with maybe photos (the album of routine visits, Z367) leaves each photo without a place out once in its album
    /// of the same name: 20 other photos with a place stay other photos.
    @Test func aPlaceWithMaybePhotosLeavesEachPhotoOutOnce() throws {
        var place = AlbumProposal(id: AlbumistID("city-stadt"), kind: .placeCollection(.locality), title: "Stadt",
                                  folderPath: ["Orte"], assetIDs: ids("trip", 0..<83))
        place.optionalAssetIDs = ids("maybe", 0..<34)
        let album = CollectionSnapshot(id: "own", title: "Stadt", assetIDs: ids("trip", 0..<83).union(ids("maybe", 0..<34))
                                        .union(ids("x", 0..<10)).union(ids("y", 0..<20)))
        let result = try #require(matcher.match([place], against: CollectionInventory([album]),
                                                unlocated: ids("maybe", 0..<34).union(ids("x", 0..<10)))[place.id])
        #expect(result.best?.metrics == OverlapMetrics(proposalCount: 83, albumCount: 103, intersection: 83))
    }

    /// Which album is a place's is judged the same with and without the photos its album offers (Z367): in an album of its
    /// name with few of its photos among many without a place, in one of another name, in one Albumist made for it and in
    /// one it once made for other photos.
    @Test(arguments: ["Stadt", "Familie"], [0, 3, 10, 80, 83])
    func whatAPlaceOffersChangesNoAlbumOfItsOwn(title: String, located: Int) {
        let place = AlbumProposal(id: AlbumistID("trip-place-stadt"), kind: .placeCollection(.locality), title: "Stadt",
                                  folderPath: ["Reisen"], assetIDs: ids("trip", 0..<83), madeOfTrips: true)
        var offering = place
        offering.optionalAssetIDs = ids("maybe", 0..<40)
        for (others, made) in [(0, false), (10, false), (60, false), (0, true), (10, true), (60, true)] {
            let album = CollectionSnapshot(id: "own", title: title, assetIDs: ids("trip", 0..<located).union(ids("maybe", 0..<40)).union(ids("x", 0..<others)))
            func result(_ proposal: AlbumProposal) -> MatchResult? {
                matcher.match([proposal], against: CollectionInventory([album]), assignments: made ? [proposal.id: "own"] : [:],
                              unlocated: ids("maybe", 0..<40))[proposal.id]
            }
            #expect(result(offering) == result(place), "\(others) \(made)")
        }
    }
}
