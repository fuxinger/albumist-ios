import Foundation
@testable import AlbumistEngine
import AlbumistCore

/// A148: the result of an analysis in a form in which two runs can be compared.
extension LibraryPropertyTests {
    /// What the user gets from an analysis, without the moment it was made: the suggestions, the ones held back, the
    /// albums that stand for photos, the matches with the user's albums and the places taken as home.
    struct Outcome: Equatable {
        var proposals: [AlbumistID: AlbumProposal]
        var withheld: [AlbumistID: AlbumProposal]
        var standIns: Set<StandIn>
        var matches: [AlbumistID: MatchResult]
        var homePlaces: Set<AlbumistID>

        init(_ snapshot: ProposalSnapshot) {
            proposals = Dictionary(snapshot.proposals.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            withheld = Dictionary(snapshot.withheld.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            standIns = Set(snapshot.standIns)
            matches = snapshot.matches
            homePlaces = snapshot.homePlaces
        }

        /// What differs, as a few short lines with titles and photo counts.
        func differences(from other: Outcome, limit: Int = 6) -> [String] {
            var lines = Self.differences(proposals, other.proposals, what: "suggestion")
            lines += Self.differences(withheld, other.withheld, what: "held back")
            let others: [(Bool, String)] = [
                (standIns != other.standIns, "stand-ins \(standIns.count) → \(other.standIns.count) differ"),
                (matches != other.matches, "matches with the user's albums differ"),
                (homePlaces != other.homePlaces, "home places \(homePlaces.count) → \(other.homePlaces.count) differ"),
            ]
            lines += others.filter(\.0).map(\.1)
            guard lines.count > limit else { return lines }
            return Array(lines.prefix(limit)) + ["… \(lines.count - limit) more"]
        }

        static func differences(_ one: [AlbumistID: AlbumProposal], _ other: [AlbumistID: AlbumProposal], what: String) -> [String] {
            var lines: [String] = []
            for (id, proposal) in one.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
                guard let counterpart = other[id] else {
                    lines.append("only the first time: \(what) \(name(proposal))")
                    continue
                }
                if proposal != counterpart { lines.append("\(what) \(name(proposal)) changes: \(change(proposal, counterpart))") }
            }
            for (id, proposal) in other.sorted(by: { $0.key.rawValue < $1.key.rawValue }) where one[id] == nil {
                lines.append("only the second time: \(what) \(name(proposal))")
            }
            return lines
        }

        static func name(_ proposal: AlbumProposal) -> String {
            "„\(proposal.title)“ (\(proposal.kind), \(proposal.assetIDs.count) photos)"
        }

        static func change(_ one: AlbumProposal, _ other: AlbumProposal) -> String {
            let gone = one.assetIDs.subtracting(other.assetIDs).count
            let new = other.assetIDs.subtracting(one.assetIDs).count
            let parts: [(Bool, String)] = [
                (one.title != other.title, "title „\(other.title)“"),
                (one.assetIDs != other.assetIDs, "photos \(one.assetIDs.count) → \(other.assetIDs.count) (−\(gone) +\(new))"),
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
            return parts.filter(\.0).map(\.1).joined(separator: ", ")
        }
    }
}
