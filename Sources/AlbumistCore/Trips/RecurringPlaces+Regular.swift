import Foundation

extension RecurringPlaceAnswers {
    static func answerID(_ center: GeoCoordinate) -> AlbumistID {
        .stable("place-answer", String(format: "%.4f,%.4f", center.latitude, center.longitude))
    }
}

extension RecurringPlaceReport {
    /// With the places found by itself, seen with „Dein Zuhause“ as it is: it does not ask about them.
    public func with(_ regular: [RegularPlace], home: HomeSettings) -> RecurringPlaceReport {
        guard !regular.isEmpty else { return self }
        var report = self
        (report.regular, report.regularHome) = (regular, home)
        report.candidates.removeAll { asked in regular.contains { GeoMath.distance($0.center, asked.center) <= RecurringPlaceAnswers.matchRadiusMeters } }
        return report
    }
}

/// The places Albumist found by itself (A274) beside what the user said.
extension [RegularPlace] {
    /// Those the user gave no answer for: theirs always wins, also „Nein, das sind Reisen“.
    public func without(_ answers: RecurringPlaceAnswers) -> [RegularPlace] { filter { answers.answer(near: $0.center) == nil } }

    /// Those „Dein Zuhause“ lists beside `home`, that of today: one the user moved to since is listed as that, any other can be taken back there.
    public func toShow(beside home: GeoCoordinate?, _ answers: RecurringPlaceAnswers) -> [RegularPlace] {
        without(answers).filter { place in home.map { GeoMath.distance($0, place.center) > RegularPlaces.placeMeters } ?? true }
    }

    /// The trips of `trips` that lie in the times of these places, with those places: visits, if they were mostly there (`ProposalEngine.regularDestinations`).
    /// Not one that is the user's: chosen, named or with its album (`theirs`), or split or joined by them.
    public func visits(among trips: [Trip], theirs: Set<AlbumistID>, corrections: TripCorrections) -> [AlbumistID: [RegularPlace]] {
        guard !isEmpty else { return [:] }
        var visits: [AlbumistID: [RegularPlace]] = [:]
        for trip in trips where !theirs.contains(trip.id) {
            let places = filter { place in place.times.contains { $0.intersects(trip.span) } }
            guard !places.isEmpty, corrections.changes(around: trip.span, margin: 3 * 86_400).isEmpty else { continue }
            visits[trip.id] = places
        }
        return visits
    }

    /// The diagnostic report's line: numbers only, no place, no date.
    public func diagnosticLine(answers: RecurringPlaceAnswers) -> String {
        let shown = without(answers), times = shown.flatMap(\.times)
        return "regular places \(count), answered by the user \(count - shown.count), times \(times.count), going on "
            + "\(times.count { $0.end == .distantFuture })"
    }
}
