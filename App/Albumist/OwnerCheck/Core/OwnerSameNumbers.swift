#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap

/// The same photos of a trip on its page, in its album, on the map and in the count of the trips (`TakenOutCheck`), for the whole library as
/// it is: without what the user took out, and with everything else.
enum OwnerSameNumbers {
    static func checks(_ library: DerivedLibrary, _ snapshot: ProposalSnapshot, with surroundings: TakenOutCheck.Surroundings,
                       numbers: OwnerNumbers) -> [OwnerReport.CheckResult] {
        let begun = ContinuousClock.now
        let trips = (snapshot.proposals + snapshot.dismissed + snapshot.withheld).filter { $0.kind == .trip }
        let out = takenOut(library, snapshot)
        // Without a place between two trips a photo is offered in both, and out of one it may well be in the other: nobody can say what is right.
        let unclear = Set(trips.filter { !$0.assetIDs.intersection(out).subtracting(library.removed[$0.id] ?? []).isEmpty }.map(\.id))
        let found = TakenOutCheck.differences(out: out, in: library, snapshot, with: surroundings).filter { !unclear.contains($0.trip) }
        let seconds = (begun.duration(to: .now) / .milliseconds(1)).rounded() / 1_000
        return TakenOutCheck.Place.allCases.map { place in
            let wrong = found.filter { $0.place == place }
            let how = wrong.prefix(OwnerFilm.storiesKept).map {
                "\(numbers.number(of: $0.trip).map(String.init) ?? "-"): \($0.back) back, \($0.missing) missing"
            }
            return .init(code: "T1 the photos of a trip, \(place.rawValue)", isFault: true, count: wrong.count, why: nil,
                         suggestions: wrong.compactMap { numbers.number(of: $0.trip) }.sorted(), seconds: seconds, how: how.isEmpty ? nil : Array(how),
                         tried: "\(trips.count) trips" + (unclear.isEmpty ? "" : ", \(unclear.count) left out"))
        }
    }

    /// What the app's views say of each trip, the way each view takes it (`AppModel.tripFigures`, A229): its card, the map, the film, the passport
    /// and Siri give it the same name and the same numbers. The report says which views stand apart, never a name.
    static func views(_ views: [AlbumistID: [TripFigures]]?, numbers: OwnerNumbers) -> [OwnerReport.CheckResult] {
        guard let views else { return [] }
        let compared = views.filter { $0.value.count > 1 }
        let found = compared.flatMap { trip, views in TripFigures.differences(views).map { (trip: numbers.number(of: trip), difference: $0) } }
            .sorted { ($0.trip ?? .max) < ($1.trip ?? .max) }
        let shown = TripFigures.View.allCases.map { view in "\(view.rawValue) \(views.values.count { $0.contains { $0.view == view } })" }
        return TripFigures.What.allCases.map { what in
            let wrong = found.filter { $0.difference.what == what }
            let how = wrong.prefix(OwnerFilm.storiesKept).map { "\($0.trip.map(String.init) ?? "-"): \($0.difference)" }
            return .init(code: "T2 a trip in two views, \(what.rawValue)", isFault: true, count: compared.isEmpty && !views.isEmpty ? nil : wrong.count,
                         why: compared.isEmpty && !views.isEmpty ? "one view" : nil, suggestions: wrong.compactMap(\.trip), seconds: nil,
                         how: how.isEmpty ? nil : Array(how), tried: "\(compared.count) trips: " + shown.joined(separator: ", "))
        }
    }

    /// The photos the user took out of a trip, also out of one the app no longer suggests, such as visits to a place: the map knows it still.
    static func takenOut(_ library: DerivedLibrary, _ snapshot: ProposalSnapshot) -> Set<AssetID> {
        let suggested = (snapshot.proposals + snapshot.dismissed + snapshot.withheld).filter { $0.kind == .trip }.map { ($0.id, $0.assetIDs) }
        return (suggested + library.trips.map { ($0.id, Set($0.albumAssetIDs)) })
            .reduce(into: []) { $0.formUnion((library.removed[$1.0] ?? []).intersection($1.1)) }
    }
}
#endif
