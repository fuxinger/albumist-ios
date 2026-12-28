import Foundation
import AlbumistCore

/// What a complete analysis worked on and what it suggested, as digests (A157, S6): the next one on the same photos, albums,
/// settings and decisions must suggest the same. Kept in the app's database until the next run, never shown or reported.
public struct SelfCheckRun: Hashable, Sendable, Codable {
    /// The build and the versions of its analysis: another build may suggest something else on purpose.
    var build: String
    /// The photos with all that is known about each, and the albums.
    var library: UInt64
    /// What the user set and decided (`AnalysisPipeline.selfCheckUserState`).
    var user: UInt64
    /// What each open or turned down suggestion says and holds, by its id.
    var suggestions: [String: UInt64]

    init(_ input: SelfCheckInput, user: UInt64, build: String) {
        self.build = [build, String(AnalysisPipeline.contentVersion), String(AnalysisPipeline.labelsVersion), String(AlbumMatcher.version)]
            .joined(separator: "|")
        self.user = user
        var library = SelfCheckDigest()
        library.add(input.facts.count)
        library.add(SelfCheckDigest.sum(input.facts, Self.add))
        library.add(SelfCheckDigest.of(input.inventory))
        library.add(SelfCheckDigest.of(input.scope))
        library.add(input.calendar.timeZone.identifier)
        // The suggestions take only the photos of their own day along, and a photo dated later may have come of age since.
        library.add(unordered: input.snapshot.datedAfterwards.map(\.rawValue))
        self.library = library.value
        suggestions = Dictionary((input.snapshot.proposals + input.snapshot.dismissed).map { ($0.id.rawValue, Self.digest($0)) },
                                 uniquingKeysWith: { first, _ in first })
    }

    /// The suggestions this run made otherwise than the one before, nil when that worked on something else: `now` holds those
    /// there are now, `count` also those that are gone; one that only came back under another id is one, not two.
    func differences(from before: SelfCheckRun) -> (count: Int, now: [AlbumistID])? {
        guard build == before.build, library == before.library, user == before.user else { return nil }
        let new = suggestions.filter { before.suggestions[$0.key] != $0.value }
        let gone = before.suggestions.filter { suggestions[$0.key] != $0.value }
        return (max(new.count, gone.count), new.keys.sorted().map { AlbumistID($0) })
    }

    /// A suggestion without its id and without the cover Albumist picked by itself.
    private static func digest(_ suggestion: AlbumProposal) -> UInt64 {
        var suggestion = suggestion, digest = SelfCheckDigest()
        digest.add(unordered: suggestion.assetIDs.lazy.map(\.rawValue))
        digest.add(unordered: suggestion.optionalAssetIDs.lazy.map(\.rawValue))
        digest.add(unordered: (suggestion.unofferedAssetIDs ?? []).lazy.map(\.rawValue))
        suggestion.assetIDs = []
        suggestion.optionalAssetIDs = []
        suggestion.unofferedAssetIDs = nil
        suggestion.id = AlbumistID("")
        suggestion.coverAssetID = nil
        digest.add(SelfCheckDigest.of(suggestion))
        return digest.value
    }

    /// Everything an analysis knows of a photo before it looks for trips and places; not what it makes of it itself (`tripID`,
    /// `atHome`, `frequentPlaceID`, the zone of its clock, the key of its town, `TownKeys`). `SelfCheckRunTests` holds the
    /// fields against the types, so a new one is added here or named there.
    private static func add(_ digest: inout SelfCheckDigest, _ facts: AssetFacts) {
        let asset = facts.asset
        digest.add(asset.id.rawValue)
        digest.add(asset.kind.rawValue)
        digest.add(Int(asset.subtypes.rawValue))
        digest.add(asset.creationDate?.timeIntervalSinceReferenceDate)
        digest.add(asset.modificationDate?.timeIntervalSinceReferenceDate)
        digest.add(asset.location?.latitude)
        digest.add(asset.location?.longitude)
        digest.add(asset.locationAccuracy)
        digest.add(asset.pixelWidth)
        digest.add(asset.pixelHeight)
        digest.add(asset.duration)
        digest.add(asset.burstIdentifier)
        digest.add(asset.isFavorite)
        digest.add(asset.originalFilename)
        digest.add(asset.uniformTypeIdentifier)
        if let place = facts.place {
            for part in [place.isoCountryCode, place.country, place.administrativeArea, place.subAdministrativeArea, place.locality,
                         place.subLocality, place.thoroughfare, place.areaOfInterest, place.inlandWater, place.ocean,
                         place.timeZoneIdentifier, place.administrativeAreaKey, place.disputedArea] { digest.add(part) }
        }
        digest.add(facts.placeSource?.rawValue)
        digest.add(facts.countryOutOfReach)
        digest.add(facts.categories.count)
        digest.add(SelfCheckDigest.sum(facts.categories) { digest, category in
            digest.add(category.key)
            digest.add(category.value.rawValue)
        })
        digest.add(unordered: facts.textCategories)
        digest.add(facts.document.map { SelfCheckDigest.of($0) } ?? 0)
        digest.add(facts.messenger.map { SelfCheckDigest.of($0) } ?? 0)
        digest.add(unordered: facts.groupIDs.map(\.rawValue))
        digest.add(unordered: facts.albumIDs.map(\.rawValue))
        digest.add(facts.recognizedText)
        digest.add(unordered: facts.keywords)
        digest.add(facts.looksLikeDocument)
        digest.add(facts.nothingToRead)
        digest.add(facts.contentKnown)
        digest.add(facts.aestheticsScore)
        digest.add(facts.isForwarded)
    }
}
