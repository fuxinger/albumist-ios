import Foundation
import Testing
@testable import AlbumistEngine
@testable import AlbumistCore

/// Which trip keeps which id from one analysis to the next, against independent expected cases (`TripIdentityReference`,
/// E30-51), through the two steps of an analysis: `TripIdentity.carryOver` and the identities remembered after it
/// (`AnalysisPipeline.mergedIdentities`). A trip's name, decisions and the album Albumist made hang on its id.
/// Z326: two trips that had become one changed the id of the merged trip at every analysis, so the trip lost its album.
@Suite("Trip identity")
struct TripIdentityReferenceTests {
    static func trip(_ members: [Int]) -> Trip {
        let photos = members.map(photo)
        return Trip(id: .stable("trip", photos.first?.rawValue ?? ""), start: Date(timeIntervalSince1970: Double(members.first ?? 0)),
                    end: Date(timeIntervalSince1970: Double(members.last ?? 0)), geotaggedAssetIDs: photos, inferredAssetIDs: [],
                    centroid: GeoCoordinate(latitude: 0, longitude: 0), maxDistanceFromHomeMeters: 0, distinctStops: 1, kind: .vacation)
    }

    static func photo(_ number: Int) -> AssetID { AssetID("p\(number)") }

    /// The id of each trip of each analysis ("0.a" = trip a of analysis 0), the trips in the order of their photos, as the
    /// detection finds them.
    static func ids(_ analyses: [[String: [Int]]]) -> [String: AlbumistID] {
        let library = Set(analyses.flatMap { $0.values.joined() }.map(photo))
        var known: [TripIdentity] = [], ids: [String: AlbumistID] = [:]
        for (number, analysis) in analyses.enumerated() {
            let found = analysis.sorted { ($0.value.min() ?? 0) < ($1.value.min() ?? 0) }
            let trips = TripIdentity.carryOver(found.map { trip($0.value.sorted()) }, from: known)
            known = AnalysisPipeline.mergedIdentities(known, trips, library: library)
            for (label, trip) in zip(found.map(\.key), trips) { ids["\(number).\(label)"] = trip.id }
        }
        return ids
    }

    @Test(arguments: TripIdentityReference.cases)
    func aTripKeepsItsIDAsTheRulesSay(_ reference: TripIdentityReference.Case) throws {
        let ids = Self.ids(reference.analyses)
        for (one, other) in reference.same {
            #expect(try #require(ids[one]) == #require(ids[other]), "\(one) and \(other) are the same trip")
        }
        for (one, other) in reference.different {
            #expect(try #require(ids[one]) != #require(ids[other]), "\(one) and \(other) are two trips")
        }
        for number in reference.analyses.indices {
            let own = ids.filter { $0.key.hasPrefix("\(number).") }.values
            #expect(Set(own).count == own.count, "two trips of analysis \(number) have one id")
        }
    }

    /// Z326 as the B12 seeds 2480040 and 2520115 had it: a trip remembered from before holds more than half of the photos
    /// of the trip it became part of. The merged trip keeps its id at every further analysis (it changed at each one).
    @Test(arguments: [
        // Two parts of a trip of 13, found one after the other from some of its photos (7 each, one in both).
        [Array(1...7), Array(7...13), Array(1...13)],
        // Two trips of 115 and 110 become one, then more photos of the first one are deleted.
        [Array(1...115), Array(1...225), Array(41...210)],
    ])
    func aMergedTripKeepsItsIDAtEveryAnalysis(_ history: [[Int]]) {
        let second = history[1].count == 225 ? ["b": Array(116...225)] : [:]
        var analyses = history.map { ["a": $0] }
        analyses[0].merge(second) { first, _ in first }
        analyses += Array(repeating: ["a": history[2]], count: 4)
        let ids = Self.ids(analyses)
        #expect(Set((2..<analyses.count).map { ids["\($0).a"] }).count == 1)
    }
}
