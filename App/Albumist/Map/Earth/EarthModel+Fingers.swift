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
        // Over the map the card waits until the row rests: from street to street it flies, and no finger could lead that way.
        guard !calm, motion.landing == 0 else { return }
        let frame = motion.frame
        motion.follow(EarthMotion.between(frame.trip(at: trips[first].place), frame.trip(at: trips[second].place), at: x - Double(first)))
        needsPicture()
    }

    /// The row came to rest at a card without a finger on the earth: with Reduce Motion, or moved by VoiceOver.
    func cardsRested() {
        guard telling == nil, let trip = trip(current) else { return }
        if calm || !motion.isMoving { go(to: motion.frame.trip(at: trip.place, radius: nearness)) }
    }

    /// How near a trip is shown: on the earth as its card stands for it, on the map as near as it is now, but never only a street.
    private var nearness: Double {
        let frame = motion.frame
        return motion.landing == 0 ? frame.near : max(frame.landed, min(motion.aim.radius, frame.town))
    }

    /// A finger chose trip `id`, or a place of it, whose card unfolds now: its card comes up below, the map does not have to move for it.
    private func choose(_ id: AlbumistID, place: Int?) {
        if id != current {
            choose(id)
            rowTarget = RowTarget(trip: id, isAnimated: true)
        }
        (chosenPlace, tapped) = (place, nil)
        needsPicture()
    }

    private func choose(_ id: AlbumistID) {
        guard current != id else { return }
        current = id
        UISelectionFeedbackGenerator().selectionChanged()
    }

    /// Shows a trip on the earth and its card, at least `radius` large; `place`: one of its places on the map.
    func select(_ id: AlbumistID, radius: Double? = nil, at place: GeoCoordinate? = nil) {
        guard let trip = trips.first(where: { $0.id == id }) else { return }
        if id != current { chosenPlace = nil }
        current = id
        tapped = nil
        rowTarget = RowTarget(trip: id, isAnimated: true)
        let frame = motion.frame, wanted = min(motion.nearest, max(frame.near, radius ?? nearness))
        go(to: frame.trip(at: place ?? trip.place, radius: frame.settled(wanted, down: true)))
    }

    /// A tap on the card in the middle or on its photo (E30-133): the card unfolds upwards, the earth stands above it.
    func unfold(_ id: AlbumistID) {
        guard telling == nil, !isUnfolded, trips.contains(where: { $0.id == id }) else { return }
        isUnfolded = true
        makeRoom()
        if id == current, motion.landing == 1 { keepInSight() } else { select(id, radius: motion.landing == 1 ? nil : motion.aim.radius) }
    }

    /// The unfolded card begins at the height `top`: known once it stands there. What was chosen stays in sight above it.
    func cardStands(at top: Double) {
        guard isUnfolded, noteCard(at: top) else { return }
        // A fade on its way takes the new room along.
        if !isFaded { makeRoom() }
        if motion.landing == 1 { keepInSight() }
    }

    /// One place of the trip alone was asked for on its card, or all of them again: on the map its photo is the large one, and in sight.
    func showPlace(_ place: Int?) {
        guard isUnfolded, place != chosenPlace else { return }
        chosenPlace = place
        if motion.landing == 1 { keepInSight() }
        needsPicture()
    }

    /// On the map the chosen trip or its tapped place stands free above the unfolded card. In sight there it stays where it is, else the map
    /// glides to it as near as it was: the room is smaller than before, so what a finger just met would else lie under the card (critique
    /// 24.12.2026, S1: of all heights a photo can stand at in 37 % on an iPhone 18 Pro).
    private func keepInSight() {
        guard isUnfolded, let trip = trip(current) else { return }
        let frame = free, aim = motion.goal
        let seen = EarthPins(trips: trips, current: current, chosen: chosenPlace, home: nil,
                             view: frame.view(of: aim.middle, radius: aim.radius, heading: aim.heading), frame: frame, sizes: sizes)
        // Without a place any photo of the trip will do.
        guard !seen.pins.contains(where: { frame.shows($0) && ($0.isCurrent || chosenPlace == nil && $0.trips.contains(trip.id)) }) else { return }
        let place = trip.places.first { chosenPlace == nil ? $0.isMain : $0.index == chosenPlace }?.coordinate ?? trip.place
        go(to: frame.trip(at: place, radius: chosenPlace == nil ? nearness : aim.radius, heading: aim.heading))
    }

    func fold() {
        chosenPlace = nil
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
        if !comeBack(), !calm { motion.coast(x: min(limit, max(-limit, x)), y: min(limit, max(-limit, y))) }
        needsPicture()
    }

    /// Two fingers began to zoom or turn, or a second finger is back: from here on what lies between them stays there.
    func gripped(at point: EarthView.Point) {
        guard telling == nil else { return }
        tapped = nil
        gripPoint = point
        grip = EarthGrip(motion, at: point)
    }

    /// `scale` and `rotation` (clockwise, in radians) since `gripped(at:)`.
    func held(at point: EarthView.Point, scale: Double, rotation: Double) {
        guard telling == nil, grip != nil else { return }
        gripPoint = point
        grip?.move(scale: scale, rotation: rotation, on: motion)
        if let grip { motion.hold(grip, at: point) }
        needsPicture()
    }

    func endGrip() {
        guard let last = grip else { return }
        (grip, wentDown) = (nil, last.isDown)
        comeBack()
        needsPicture()
    }

    /// The fingers are up: the earth goes where it can rest (`EarthMotion.comeBack`), and the cards show the trip there. With Reduce Motion a
    /// step anybody would see, from between globe and map to one of them, fades.
    @discardableResult
    private func comeBack() -> Bool {
        let rest = motion.rest(down: wentDown)
        settle(at: rest)
        guard calm, abs(log(rest.radius / motion.aim.radius)) > 0.1 else { return motion.comeBack(calm: calm, down: wentDown) }
        go(to: rest)
        return true
    }

    /// The compass: north is up again, the earth stays where it is.
    func north() {
        go(to: .init(middle: motion.aim.middle, radius: motion.aim.radius), seconds: 0.4)
    }

    /// After a turn by hand the trip nearest to where a chosen one stands comes up in the cards (`EarthFrame.nearest`); the earth stays where
    /// the finger left it. An unfolded card stays the one the user opened.
    private func settle(at aim: EarthFrame.Aim) {
        guard !isUnfolded, aim.radius > motion.frame.whole * 1.2 else { return }
        guard let nearest = motion.frame.nearest(trips, current: current, at: aim), nearest != current else { return }
        current = nearest
        rowTarget = RowTarget(trip: nearest, isAnimated: true)
    }

    /// A tap on the earth: a photo, else the country there. A tap on the photo in the middle unfolds its card, on the map one on any photo
    /// that stands for itself; over an unfolded one a tap on another photo changes to its trip, and beside the photos the card folds up, as
    /// on Apple's maps.
    func tap(atX x: Double, y: Double) -> AlbumistID? {
        // The same tap ended the story: it asks for nothing more.
        guard telling == nil, !endsStory else { return nil }
        if let pin = pins.pin(atX: x, y: y) { return tap(pin) }
        if isUnfolded {
            fold()
            return nil
        }
        // Apple's map says itself what lies there.
        guard motion.landing == 0 else { return nil }
        let slack = 14 / motion.view.radius * 180 / .pi
        let land = motion.view.place(at: .init(x: x, y: y)).flatMap { content.tapped($0, in: shapes, slack: slack) }
        tapped = land == tapped ? nil : land
        needsPicture()
        return nil
    }

    /// Several trips under one photo: nearer first; as near as it goes, each tap brings the next one. With the map they come as near as they
    /// need to stand apart, and what does not in a town (`EarthFrame.apart`) changes with each tap at once.
    private func tap(_ pin: EarthPins.Pin) -> AlbumistID? {
        let isOver = motion.lands
        if let apart = pin.apart, !isOver || apart * 1.2 < motion.frame.apart {
            guard !isOver, motion.isClosest else {
                select(pin.trip, radius: isOver ? apart * 1.2 : motion.nearest, at: pin.coordinate)
                return nil
            }
        }
        guard pin.trips.count > 1 else {
            if pin.trip == current || motion.landing == 1 {
                choose(pin.trip, place: pin.place)
                keepInSight()
                return pin.trip
            }
            select(pin.trip, radius: motion.aim.radius, at: pin.coordinate)
            return nil
        }
        let next = pin.trips.firstIndex { $0 == current }.map { pin.trips[($0 + 1) % pin.trips.count] } ?? pin.trip
        select(next, radius: isOver ? motion.aim.radius : motion.nearest, at: isOver ? pin.coordinate : nil)
        return nil
    }

    func doubleTap(atX x: Double, y: Double) {
        guard telling == nil, let place = motion.view.place(at: .init(x: x, y: y)) else { return }
        let radius = motion.frame.settled(min(motion.nearest, motion.aim.radius * 2), down: motion.lands), most = motion.landing > 0 ? 80.0 : 70
        go(to: .init(middle: GeoCoordinate(latitude: min(most, max(-most, place.latitude)), longitude: place.longitude), radius: radius), seconds: 0.45)
    }

    /// Two fingers tap: one step back out, as on Apple's maps; also VoiceOver's way to zoom, both ways.
    func step(nearer: Bool) {
        guard telling == nil else { return }
        if nearer { doubleTap(atX: motion.frame.width / 2, y: motion.frame.middleY) } else { go(to: motion.oneStepBack, seconds: 0.45) }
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
