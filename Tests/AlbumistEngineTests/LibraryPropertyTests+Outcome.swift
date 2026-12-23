import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore
import AlbumistWorldMap

/// A148: the result of an analysis in a form in which two runs can be compared.
extension LibraryPropertyTests {
    /// What a suggestion holds: its kind and its photos. Two runs are compared by this, never by the ids: a trip
    /// keeps an earlier id when photos come later (`TripIdentity`), so the same trip can have another id in two runs
    /// on purpose (Fable round 1 of A148, F9 and F14: 22 of 40 libraries whose photos came in another order). Nor by
    /// the cover the app draws by the id (Z273, `Outcome.init`).
    struct Content: Hashable {
        var kind: String
        var members: [String]

        init(_ proposal: AlbumProposal) {
            kind = String(describing: proposal.kind)
            members = proposal.assetIDs.map(\.rawValue).sorted()
        }

        /// The id the comparison gives the suggestion in place of its own.
        var id: AlbumistID { AlbumistID("\(kind)|\(members.joined(separator: ","))") }
    }

    /// What the user gets from an analysis, without the moment it was made and without ids: the suggestions, the ones
    /// held back, the albums that stand for photos, the matches with the user's albums and how many places are home.
    struct Outcome: Equatable {
        var proposals: [Content: AlbumProposal]
        var withheld: [Content: AlbumProposal]
        var standIns: Set<StandIn>
        /// The matches by content; two when a suggestion held back has the photos of an open one ("Frankreich" of the day
        /// trips there and the country kept back, seed 3290070). Only one of them kept, which one hung on the order of a
        /// dictionary, and the same result compared as another one in some of the runs.
        var matches: [Content: Set<MatchResult>]
        var homePlaces: Int

        init(_ snapshot: ProposalSnapshot) {
            let all = snapshot.proposals + snapshot.withheld + snapshot.dismissed
            let contents = Dictionary(all.map { ($0.id, Content($0)) }, uniquingKeysWith: { first, _ in first })
            func keyed(_ list: [AlbumProposal]) -> [Content: AlbumProposal] {
                Dictionary(list.map { proposal in
                    var proposal = proposal
                    let content = Content(proposal)
                    // The cover the app picks by itself is drawn by the id (`AlbumProposal.cover(for:from:)`), so it
                    // differs with the id on purpose (Z273: in two stages the trip keeps the id of the first one). Such
                    // a cover counts as the pick for the id the comparison gives; a cover set otherwise counts as it is.
                    if proposal.coverAssetID == AlbumProposal.cover(for: proposal.id, from: proposal.assetIDs) {
                        proposal.coverAssetID = AlbumProposal.cover(for: content.id, from: proposal.assetIDs)
                    }
                    proposal.id = content.id
                    proposal.placeKeys = proposal.placeKeys.map(Self.withoutLanguage)
                    return (content, proposal)
                }, uniquingKeysWith: { first, _ in first })
            }
            proposals = keyed(snapshot.proposals)
            withheld = keyed(snapshot.withheld)
            // A stand-in names its album by the album's content; the trip it stands for is gone from the lists, so
            // only that it stands for one counts.
            standIns = Set(snapshot.standIns.map { standIn in
                var standIn = standIn
                standIn.suggestion = contents[standIn.suggestion]?.id ?? standIn.suggestion
                standIn.dropped = standIn.dropped.map { contents[$0]?.id ?? AlbumistID("a suggestion left out") }
                return standIn
            })
            matches = Dictionary(snapshot.matches.compactMap { id, match -> (Content, Set<MatchResult>)? in
                guard let content = contents[id] else { return nil }
                var match = match
                match.proposalID = content.id
                return (content, [match])
            }, uniquingKeysWith: { $0.union($1) })
            homePlaces = snapshot.homePlaces.count
        }

        /// `key` with the map's region by a name no language changes (Z329, seed 3040001): a region keeps the key of its first stored
        /// photos for good (`OfflineWorldMap.RegionKeys`), "bavaria" from the test's lookup or "bayern" from the app's map, so two
        /// stages can store the other one than a single run. Title, folder and photos are the same, and nobody sees the key.
        static func withoutLanguage(_ key: PlaceKey) -> PlaceKey {
            var parts = key.path.components(separatedBy: "/")
            guard key.level >= .administrativeArea, parts.count > 1,
                  let region = regions?.regionIdentity(of: .init(isoCountryCode: parts[0], administrativeArea: parts[1])) else { return key }
            parts[1] = region
            return PlaceKey(level: key.level, path: parts.joined(separator: "/"))
        }

        private static let regions = (try? WorldMapResource.load())?.renamer(to: .german)

        /// The same outcome with the albums of its matches named anew (`names`: an album's id and the name it gets); the
        /// albums the same name holds, in their order by name.
        func namingAlbums(_ names: [CollectionID: String]) -> Outcome {
            guard !names.isEmpty else { return self }
            func renamed(_ id: CollectionID) -> CollectionID { names[id].map { CollectionID($0) } ?? id }
            func renamedCandidate(_ candidate: MatchCandidate) -> MatchCandidate {
                var candidate = candidate
                candidate.albumID = renamed(candidate.albumID)
                return candidate
            }
            var outcome = self
            outcome.matches = matches.mapValues { matches in
                Set(matches.map { match in
                    var match = match
                    match.best = match.best.map(renamedCandidate)
                    match.alternatives = match.alternatives.map(renamedCandidate)
                    match.sameNameAlbums = match.sameNameAlbums.map(renamed).sorted()
                    return match
                })
            }
            return outcome
        }

        /// What differs, as a few short lines with titles and photo counts.
        func differences(from other: Outcome, limit: Int = 6) -> [String] {
            var lines = Self.differences(proposals, other.proposals, what: "suggestion")
            lines += Self.differences(withheld, other.withheld, what: "held back")
            let others: [(Bool, String)] = [
                (standIns != other.standIns, "stand-ins \(standIns.count) → \(other.standIns.count) differ"),
                (matches != other.matches, "matches with the user's albums differ"),
                (homePlaces != other.homePlaces, "home places \(homePlaces) → \(other.homePlaces)"),
            ]
            lines += others.filter(\.0).map(\.1)
            guard lines.count > limit else { return lines }
            return Array(lines.prefix(limit)) + ["… \(lines.count - limit) more"]
        }

        static func differences(_ one: [Content: AlbumProposal], _ other: [Content: AlbumProposal], what: String) -> [String] {
            func order(_ a: (key: Content, value: AlbumProposal), _ b: (key: Content, value: AlbumProposal)) -> Bool {
                (a.value.title, a.key.members.count, a.key.kind) < (b.value.title, b.key.members.count, b.key.kind)
            }
            var lines: [String] = []
            for (content, proposal) in one.sorted(by: order) {
                guard let counterpart = other[content] else {
                    lines.append("only the first time: \(what) \(name(proposal))")
                    continue
                }
                if proposal != counterpart { lines.append("\(what) \(name(proposal)) changes: \(change(proposal, counterpart))") }
            }
            for (content, proposal) in other.sorted(by: order) where one[content] == nil {
                lines.append("only the second time: \(what) \(name(proposal))")
            }
            return lines
        }

        static func name(_ proposal: AlbumProposal) -> String {
            "„\(proposal.title)“ (\(proposal.kind), \(proposal.assetIDs.count) photos)"
        }

        static func change(_ one: AlbumProposal, _ other: AlbumProposal) -> String {
            let parts: [(Bool, String)] = [
                (one.title != other.title, "title „\(other.title)“"),
                (one.optionalAssetIDs != other.optionalAssetIDs,
                 "optional photos \(one.optionalAssetIDs.count) → \(other.optionalAssetIDs.count)"),
                (one.folderPath != other.folderPath, "folder \(one.folderPath) → \(other.folderPath)"),
                (one.dateRange != other.dateRange, "dates"),
                (one.placeKeys != other.placeKeys, "places"),
                (one.reasons != other.reasons, "reasons"),
                (one.reliability != other.reliability, "reliability"),
                (one.requiresUserName != other.requiresUserName || one.isSensitive != other.isSensitive, "care"),
                (one.madeOfTrips != other.madeOfTrips || one.coverAssetID != other.coverAssetID, "cover or kind of place album"),
            ]
            let named = parts.filter(\.0).map(\.1)
            return named.isEmpty ? "something else" : named.joined(separator: ", ")
        }
    }

    /// An open suggestion and one held back with the same photos: both matches count, in whatever order they come, and a
    /// change of either is a difference.
    @Test func bothMatchesOfTheSamePhotosCount() {
        let album = CollectionSnapshot(id: "made", title: "Frankreich", assetIDs: ["p1", "p2", "p3"])
        func proposal(_ id: String) -> AlbumProposal {
            AlbumProposal(id: AlbumistID(id), kind: .placeCollection(.country), title: "Frankreich", assetIDs: album.assetIDs)
        }
        let open = proposal("day-trips"), heldBack = proposal("country")
        let whole = AlbumMatcher().match([open, heldBack], against: CollectionInventory([album]), assignments: [open.id: album.id])
        #expect(whole[open.id]?.best?.score != whole[heldBack.id]?.best?.score)
        func outcome(_ matches: [AlbumistID: MatchResult]) -> Outcome {
            var snapshot = ProposalSnapshot(generatedAt: Date(), scope: .all, proposals: [open], matches: matches)
            snapshot.withheld = [heldBack]
            return Outcome(snapshot)
        }
        #expect(outcome(whole).matches.values.map(\.count) == [2])
        for id in [open.id, heldBack.id] {
            var changed = whole
            changed[id]?.status = .possibleMatch
            #expect(outcome(whole).differences(from: outcome(changed)) == ["matches with the user's albums differ"])
        }
    }
}
