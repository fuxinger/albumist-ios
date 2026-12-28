import Foundation

/// Where the user lives when, as the detection of the trips sees it, and which photos it sees another home for after a change
/// that must not matter (A157, N1).
extension SelfCheckDetection {
    /// The photos the detection goes through, in its order (`TripDetector.located`): with a date and a place, none the user
    /// took out, no screenshots.
    var located: [AssetSnapshot] {
        assets.filter { $0.creationDate != nil && $0.usableLocation != nil && !$0.isScreenshotLike && !corrections.excludedAssets.contains($0.id) }
            .sorted { ($0.creationDate!, $0.id) < ($1.creationDate!, $1.id) }
    }

    /// The home of every date, made from `photos` (`located`) as the detection makes it (`TripDetector.analyse`).
    func homes(_ photos: [AssetSnapshot]) -> HomeReference {
        let oftenHere = answers.oftenHere.map(\.center)
        let area = HabitualArea(assets: photos, calendar: calendar, windowDays: configuration.homeWindowDays, homeRadius: configuration.homeRadiusMeters,
                                extraHomes: oftenHere, tripPlaces: answers.staysAreTrips.map(\.center))
        return HomeReference(detection: area, settings: home, radius: configuration.homeRadiusMeters, extraHomes: oftenHere)
    }

    /// The photos for which the detection gets another answer about home after `change`: a trip begins, goes on and ends by
    /// these answers, whether or not a photo of it is at home (`difference`). One photo day a month at each of two places
    /// makes the first of them home, both or neither (a quarter of the photo days, three weeks from the first to the last), and
    /// an hour decides which day a photo at midnight is of; a home of few photo days moves by some hundred metres, and a day out
    /// 150 km from it is one 151 km away (sparse random timelines, 23.12.2026, after 4 of 494 real ones).
    ///
    /// The questions are those of `TripDetector.analyse`: at home, within a day trip, far away; for two photos away from home one
    /// after the other, whether home is on the way (`wentHomeUnseen`) and whether a time away is split between them
    /// (`HomeReference.movedOn`). A photo between two trips may be at home on one side only, though it is on neither trip: then
    /// the next photo away from home goes on from another one there (1 of the 494 real timelines, 28.12.2026). After „Kein
    /// Zuhause“ the place lived at asks them too, and no photo is said to be at home.
    func photosWithAnotherHome(after change: Change) -> Set<AssetID> {
        let other = changed(by: change), shift: TimeInterval = if case .hoursLater(let hours) = change { TimeInterval(hours) * 3_600 } else { 0 }
        let photos = located, before = homes(photos), after = other.homes(other.located)
        let limits = [configuration.homeRadiusMeters, TripDetector.dayTripReachMeters, configuration.farAwayMeters]
        let detour = 2 * configuration.homeRadiusMeters
        var found = Set<AssetID>(), lastAway: (before: AssetSnapshot?, after: AssetSnapshot?)
        for photo in photos {
            let date = photo.creationDate!, place = photo.usableLocation!
            let old = before.distanceToHome(place, at: date), new = after.distanceToHome(place, at: date + shift)
            if limits.contains(where: { (old > $0) != (new > $0) }) { found.insert(photo.id) }
            guard old > configuration.homeRadiusMeters || new > configuration.homeRadiusMeters else { continue }
            defer {
                if old > configuration.homeRadiusMeters { lastAway.before = photo }
                if new > configuration.homeRadiusMeters { lastAway.after = photo }
            }
            guard lastAway.before?.id == lastAway.after?.id else {
                found.insert(photo.id)
                continue
            }
            guard let from = lastAway.before?.creationDate, let start = lastAway.before?.usableLocation else { continue }
            let direct = GeoMath.distance(start, place) + detour
            let isOnTheWay = before.wayViaHome(start, place, at: date) <= direct, isSplit = before.movedOn.contains { $0 > from && $0 <= date }
            if isOnTheWay != (after.wayViaHome(start, place, at: date + shift) <= direct)
                || isSplit != after.movedOn.contains(where: { $0 > from + shift && $0 <= date + shift }) {
                found.insert(photo.id)
            }
        }
        return found
    }
}
