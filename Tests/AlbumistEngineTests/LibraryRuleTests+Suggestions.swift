import Foundation
import AlbumistCore
@testable import AlbumistEngine
import AlbumistTestSupport

/// A148: the rules on the suggestions of one analysis (F1, F3, F4, F5, F7 and F12 of the Fable round).
/// Fuchs answered on F1 and F4 on 16.12.2026 (E30-69). Each returns what broke it, or nil.
extension LibraryRuleTests {
    // MARK: F1 every trip has an album

    /// Every trip the analysis found that is big enough for an album (`TripSettings.minShots`; day trips only when they
    /// are on) is a suggestion of its own, open or turned down, or an album stands for it (`StandIn`: a routine visit in
    /// the album of its place) and holds all its photos with a place. Otherwise a trip goes without a word (F1, Z193).
    /// E30-69: three short visits a year to a place without a name are three trips; the app loses them today (Z251), the
    /// libraries here cannot make that case yet (Fable G1). Counted in shots: a burst is one (E30-58).
    static func everyTripHasAnAlbum(_ result: Result) -> String? {
        let snapshot = result.snapshot
        let known = Dictionary((snapshot.proposals + snapshot.dismissed).map { ($0.id, $0) }) { first, _ in first }
        let settings = Analysis.settings.trips
        for trip in result.trips.sorted(by: { $0.start < $1.start }) where result.shots(in: trip.geotaggedAssetIDs) >= settings.minShots {
            if (trip.kind == .dayTrip && !settings.includeDayTrips) || known[trip.id] != nil { continue }
            let members = Set(trip.geotaggedAssetIDs)
            let held = snapshot.standIns.filter { $0.dropped == trip.id }.reduce(into: Set<AssetID>()) { held, standIn in
                if let album = known[standIn.suggestion] { held.formUnion(album.assetIDs.intersection(members)) }
            }
            guard held != members else { continue }
            return "the \(trip.kind) from \(RandomLibraryTests.iso(trip.start)) with \(members.count) photos has no album; "
                + "\(held.count) of them are in an album that stands for it"
        }
        return nil
    }

    // MARK: F3 home is home

    /// No photo of a trip counts as taken at home (the ring leaves it out as „zu Hause“), and no everyday photo from home
    /// is in a trip or in an album of a place (F3; Z231, Z228, Z223; E30-52: a holiday place is no home).
    static func homeIsHome(_ result: Result) -> String? {
        let atHome = Set(result.derived.reasons.notCounted.filter { $0.value == .home }.keys)
        let wrong = result.travelled.intersection(atHome)
        if !wrong.isEmpty { return "\(wrong.count) of the \(result.travelled.count) photos taken on trips count as taken at home" }
        let everyday = result.everyday
        for album in result.snapshot.proposals.sorted(by: { $0.title < $1.title }) where isAboutPlaces(album.kind) {
            let home = album.assetIDs.intersection(everyday)
            if !home.isEmpty { return "„\(album.title)“ holds \(home.count) everyday photos from home among its \(album.assetIDs.count)" }
        }
        return nil
    }

    /// Suggestions that gather photos by where they were taken.
    static func isAboutPlaces(_ kind: ProposalKind) -> Bool {
        switch kind {
        case .trip, .placeCollection, .frequentPlace: true
        default: false
        }
    }

    // MARK: F4 one trip, whole

    /// A trip suggestion holds the photos of exactly one trip of the library, unless the user cannot have been home
    /// between two of them: no everyday photo between them that they can have taken on their way (Fuchs 16.12.2026,
    /// E30-69: two places far apart without a possible photo from home between stay one trip). A trip of the library is
    /// in one trip suggestion at most, and then with all its photos that have a place (F4: the old rule 3 was content with
    /// 80 % in any suggestion, so two trips in one album or a trip cut in two stayed green).
    static func oneTripWhole(_ result: Result) -> String? {
        for suggestion in result.tripSuggestions {
            let joined = result.library.trips.filter { !suggestion.assetIDs.isDisjoint(with: $0.photos) }
            if joined.count > 1, let text = homeBetween(joined, result: result) { return "„\(suggestion.title)“ joins two trips: " + text }
        }
        for trip in result.library.trips.sorted(by: { $0.start < $1.start }) {
            let holders = result.tripSuggestions.filter { !$0.assetIDs.isDisjoint(with: trip.photos) }
            let day = RandomLibraryTests.iso(trip.start)
            if holders.count > 1 { return "the trip from \(day) is cut into \(holders.count) suggestions: \(holders.map(\.title))" }
            guard let holder = holders.first else { continue }
            let located = Set(trip.photos).intersection(result.located)
            let missing = located.subtracting(holder.assetIDs)
            if !missing.isEmpty {
                return "„\(holder.title)“ holds the trip from \(day) without \(missing.count) of its \(located.count) photos with a place"
            }
        }
        return nil
    }

    /// The first everyday photo between two of these trips that the user can have taken at home: reachable from the last
    /// photo of the trip before and in time for the first photo of the trip after.
    static func homeBetween(_ trips: [RandomLibraryTests.PlannedTrip], result: Result) -> String? {
        typealias Moment = (date: Date, place: GeoCoordinate)
        let ends = trips.compactMap { trip -> (first: Moment, last: Moment)? in
            let taken = trip.photos.compactMap { id -> Moment? in
                guard let date = result.dates[id], let place = result.places[id] else { return nil }
                return (date, place)
            }.sorted { $0.date < $1.date }
            guard let first = taken.first, let last = taken.last else { return nil }
            return (first, last)
        }.sorted { $0.first.date < $1.first.date }
        let everyday = result.everyday
        for (before, after) in zip(ends, ends.dropFirst()) {
            let left = before.last, back = after.first
            let possible = everyday.filter { photo in
                guard let date = result.dates[photo], let place = result.places[photo], date > left.date, date < back.date else { return false }
                return date.timeIntervalSince(left.date) >= travelTime(left.place, place)
                    && back.date.timeIntervalSince(date) >= travelTime(place, back.place)
            }
            if !possible.isEmpty {
                return "\(possible.count) photos from home between \(RandomLibraryTests.iso(left.date)) and \(RandomLibraryTests.iso(back.date))"
            }
        }
        return nil
    }

    /// The least time to get from one place to another: 250 km/h over land, or by plane at 900 km/h with half an hour on
    /// top, whichever is sooner. The same bounds as `TripDetector.minimumTravelTime`, written out here so that a change
    /// there shows.
    static func travelTime(_ from: GeoCoordinate, _ to: GeoCoordinate) -> TimeInterval {
        let meters = GeoMath.distance(from, to)
        guard meters > 0 else { return 0 }
        return min(meters / (250_000 / 3_600), 30 * 60 + meters / (900_000 / 3_600))
    }

    // MARK: F7 stand-ins

    /// An album that stands for photos without an album of their own (`StandIn`) is among the suggestions, open, turned
    /// down or held back, and holds these photos (F7: the ring counts them as sorted through it; Z229, M10).
    static func standInsHoldTheirPhotos(_ result: Result) -> String? {
        let snapshot = result.snapshot
        let albums = snapshot.proposals + snapshot.dismissed + snapshot.withheld
        let known = Dictionary(albums.map { ($0.id, $0) }) { first, _ in first }
        for standIn in snapshot.standIns.sorted(by: { $0.assetIDs.count < $1.assetIDs.count }) {
            guard let album = known[standIn.suggestion] else {
                return "an album that stands for \(standIn.assetIDs.count) photos (\(standIn.reason)) is no suggestion"
            }
            let outside = standIn.assetIDs.subtracting(album.assetIDs.union(album.optionalAssetIDs))
            if !outside.isEmpty {
                return "„\(album.title)“ stands for \(standIn.assetIDs.count) photos (\(standIn.reason)) and lacks \(outside.count) of them"
            }
        }
        return nil
    }

    // MARK: F12 names and dates

    /// Names, folders and dates fit the photos (F12, E30-23): no two suggestions of the same name in one folder; every
    /// trip in „Reisen › Land“, its dates exactly the span of its photos (the mutation probe moved the end a day, M05, and
    /// every test stayed green), its cover one of its photos and the numbers of its reasons its photos; an album of a town
    /// only for a town of two trips or more. Visits are counted by the trips of the library, not by the names: the test
    /// geocoder names every place after one of four (Fable G3).
    static func namesAndDatesFit(_ result: Result) -> String? {
        let names = Dictionary(grouping: result.snapshot.proposals) { ($0.folderPath + [$0.title]).joined(separator: " › ") }
        if let twice = names.filter({ $0.value.count > 1 }).keys.min() { return "two suggestions named \(twice)" }
        for trip in result.tripSuggestions {
            if let text = tripFits(trip, dates: result.dates, inACountry: result.inACountry) { return "„\(trip.title)“: " + text }
        }
        for town in result.snapshot.proposals.sorted(by: { $0.title < $1.title }) where town.kind == .placeCollection(.locality) {
            // Whose visits photos of nobody's trip are, the library does not say; nor does one without planned trips.
            guard !result.library.trips.isEmpty, town.assetIDs.isDisjoint(with: result.unsettled) else { continue }
            let visits = result.library.trips.filter { !town.assetIDs.isDisjoint(with: $0.photos) }.count
            if visits < 2 { return "the album of the town „\(town.title)“ holds photos of \(visits) trips" }
        }
        return nil
    }

    /// Folder, dates, cover and reasons of one trip suggestion. A trip without a photo in any country, a crossing at sea, is
    /// in „Reisen“ itself (`ProposalEngine.tripFolder`).
    static func tripFits(_ trip: AlbumProposal, dates: [AssetID: Date], inACountry: Set<AssetID>) -> String? {
        let nowhere = trip.folderPath == ["Reisen"] && trip.assetIDs.isDisjoint(with: inACountry)
        if !nowhere, trip.folderPath.count != 2 || trip.folderPath.first != "Reisen" || trip.folderPath.last?.isEmpty != false {
            return "in the folder \(trip.folderPath), not „Reisen › country“"
        }
        let taken = trip.assetIDs.compactMap { dates[$0] }
        guard let first = taken.min(), let last = taken.max() else { return "no photo with a date" }
        if trip.dateRange != DateInterval(start: first, end: last) {
            return "dates \(trip.dateRange.map { "\($0.start) to \($0.end)" } ?? "none") for photos taken \(first) to \(last)"
        }
        if let cover = trip.coverAssetID, !trip.assetIDs.contains(cover) { return "its cover is none of its photos" }
        for reason in trip.reasons {
            switch reason {
            case let .photosInPlaceDuringPeriod(count, _, start, end) where count != trip.assetIDs.count || start != first || end != last:
                return "a reason names \(count) photos taken \(start) to \(end) for \(trip.assetIDs.count) taken \(first) to \(last)"
            case let .inferredWithoutLocation(count) where count != trip.optionalAssetIDs.count:
                return "a reason names \(count) photos without a place for \(trip.optionalAssetIDs.count)"
            default:
                continue
            }
        }
        return nil
    }

    // MARK: F5 a second analysis in full

    /// A second analysis right after the first gives the same in full: the same suggestions with the same photos, names,
    /// folders, dates and reasons, the same albums standing for photos and the same places held back (F5: the old rule 4
    /// compared the ids only and missed a changed name and two more stand-ins, Z229, Z250). Compared by content, never by
    /// id: an id may stay from an earlier state on purpose (`TripIdentity`).
    static func secondRunInFull(_ result: Result) async throws -> String? {
        let pipeline = result.analysis.pipeline
        guard try await pipeline.run().isComplete, let again = try await pipeline.latestProposals() else {
            return "the second analysis did not finish"
        }
        let differences = Outcome(result.snapshot).differences(from: Outcome(again))
        return differences.isEmpty ? nil : "the second analysis: " + differences.joined(separator: "; ")
    }
}
