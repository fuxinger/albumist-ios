import UIKit
import AlbumistCore
import AlbumistMap

/// The cards under the earth and the earth under a finger: whatever moves last leads the other.
extension EarthModel {
    // MARK: The cards

    /// A finger moves the cards: where the row stands is where the earth stands. `position` 1.5 is half way from the second to the third.
    func cardsMoved(to position: Double) {
        let trips = trips
        guard telling == nil, !trips.isEmpty else { return }
        let x = min(Double(trips.count - 1), max(0, position)), first = Int(x), second = min(trips.count - 1, first + 1)
        choose(trips[Int(x.rounded())].id)
        tapped = nil
        guard !calm else { return }
        let frame = motion.frame
        motion.follow(EarthMotion.between(frame.trip(at: trips[first].place), frame.trip(at: trips[second].place), at: x - Double(first)))
        needsPicture()
    }

    /// The row came to rest at a card without a finger on the earth: with Reduce Motion, or moved by VoiceOver.
    func cardsRested() {
        guard telling == nil, let trip = trip(current) else { return }
        let aim = motion.frame.trip(at: trip.place)
        if calm || !motion.isMoving { go(to: aim) }
    }

    private func choose(_ id: AlbumistID) {
        guard current != id else { return }
        current = id
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Shows a trip on the earth and its card, at least `radius` large.
    func select(_ id: AlbumistID, radius: Double? = nil) {
        guard let trip = trips.first(where: { $0.id == id }) else { return }
        current = id
        tapped = nil
        rowTarget = RowTarget(trip: id, isAnimated: true)
        var aim = motion.frame.trip(at: trip.place)
        if let radius { aim.radius = min(motion.frame.closest, max(aim.radius, radius)) }
        go(to: aim)
    }

    /// A tap on the card in the middle or on its photo (E30-133): the card unfolds upwards, the earth stands above it.
    func unfold(_ id: AlbumistID) {
        guard telling == nil, !isUnfolded, trips.contains(where: { $0.id == id }) else { return }
        isUnfolded = true
        makeRoom()
        select(id, radius: motion.aim.radius)
    }

    func fold() {
        guard isUnfolded else { return }
        isUnfolded = false
        makeRoom()
    }

    func choose(year: Int?) {
        guard year != self.year else { return }
        self.year = year
        tapped = nil
        current = trips.first?.id
        if let current { rowTarget = RowTarget(trip: current, isAnimated: false) }
        colours.set(content.coloured(year: year))
        let frame = motion.frame
        go(to: trips.count == 1 && year != nil ? frame.trip(at: trips[0].place) : frame.opening(over: trips.map(\.place)))
        needsPicture()
    }

    // MARK: The earth under a finger

    /// A finger came down: what moves stops; the story ends.
    func touched() {
        grip = nil
        endsStory = telling != nil
        if endsStory { return skip() }
        motion.halt()
    }

    /// One finger, or two before they zoom or turn, pulls the earth along.
    func turned(byX x: Double, y: Double) {
        guard telling == nil, grip == nil else { return }
        tapped = nil
        motion.turn(byX: x, y: y)
        needsPicture()
    }

    func letGo(x: Double, y: Double) {
        guard telling == nil else { return }
        let limit = 2_600.0
        if !motion.comeBack(calm: calm), !calm { motion.coast(x: min(limit, max(-limit, x)), y: min(limit, max(-limit, y))) }
        settle()
        needsPicture()
    }

    /// Two fingers began to zoom or turn, or a second finger is back: from here on what lies between them stays there.
    func gripped(at point: EarthView.Point) {
        guard telling == nil else { return }
        tapped = nil
        grip = EarthGrip(motion, at: point)
    }

    /// `scale` and `rotation` (clockwise, in radians) since `gripped(at:)`.
    func held(at point: EarthView.Point, scale: Double, rotation: Double) {
        guard telling == nil, grip != nil else { return }
        grip?.move(scale: scale, rotation: rotation, on: motion)
        if let grip { motion.hold(grip, at: point) }
        needsPicture()
    }

    func endGrip() {
        guard grip != nil else { return }
        grip = nil
        motion.comeBack(calm: calm)
        settle()
        needsPicture()
    }

    /// The compass: north is up again, the earth stays where it is.
    func north() {
        go(to: .init(middle: motion.aim.middle, radius: motion.aim.radius), seconds: 0.4)
    }

    /// After a turn by hand the trip nearest to the middle comes up in the cards; the earth stays where the finger left it. An unfolded
    /// card stays the one the user opened.
    private func settle() {
        guard !isUnfolded, motion.aim.radius > motion.frame.whole * 1.2 else { return }
        let middle = GlobeVector(motion.aim.middle)
        let nearest = trips.map { (id: $0.id, away: middle.angle(to: GlobeVector($0.place))) }.min { $0.away < $1.away }
        guard let nearest, nearest.away < 1.1, nearest.id != current else { return }
        current = nearest.id
        rowTarget = RowTarget(trip: nearest.id, isAnimated: true)
    }

    /// A tap on the earth: a photo, else the country there. A tap on the photo in the middle unfolds its card; over an unfolded one a tap
    /// on another photo changes to its trip, and beside the photos the card folds up, as on Apple's maps.
    func tap(atX x: Double, y: Double) -> AlbumistID? {
        // The same tap ended the story: it asks for nothing more.
        guard telling == nil, !endsStory else { return nil }
        if let pin = pins.pin(atX: x, y: y) { return tap(pin) }
        if isUnfolded {
            fold()
            return nil
        }
        let slack = 14 / motion.view.radius * 180 / .pi
        let land = motion.view.place(at: .init(x: x, y: y)).flatMap { content.tapped($0, in: shapes, slack: slack) }
        tapped = land == tapped ? nil : land
        needsPicture()
        return nil
    }

    /// Several trips under one photo: nearer first; as near as it goes, each tap brings the next one.
    private func tap(_ pin: EarthPins.Pin) -> AlbumistID? {
        let closest = motion.frame.closest
        guard pin.trips.count > 1 else {
            if pin.id == current { return pin.id }
            select(pin.id, radius: motion.aim.radius)
            return nil
        }
        let next = pin.trips.firstIndex { $0 == current }.map { pin.trips[($0 + 1) % pin.trips.count] } ?? pin.id
        select(motion.isClosest ? next : pin.id, radius: closest)
        return nil
    }

    func doubleTap(atX x: Double, y: Double) {
        guard telling == nil, let place = motion.view.place(at: .init(x: x, y: y)) else { return }
        go(to: .init(middle: GeoCoordinate(latitude: min(70, max(-70, place.latitude)), longitude: place.longitude),
                     radius: min(motion.frame.closest, motion.aim.radius * 2)), seconds: 0.45)
    }

    func showWhole() {
        tapped = nil
        let middle = motion.aim.middle
        go(to: .init(middle: GeoCoordinate(latitude: min(36, max(-25, middle.latitude - 6)), longitude: middle.longitude), radius: motion.frame.whole))
    }

    func closeWords() {
        tapped = nil
        needsPicture()
    }
}
