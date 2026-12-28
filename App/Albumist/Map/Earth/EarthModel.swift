import SwiftUI
import UIKit
import AlbumistCore
import AlbumistMap

/// „Deine Welt“ while it is open (E30-111): where the earth stands and what has its colour (`EarthMotion`, `EarthColours`, `EarthShow`,
/// all tested on Linux), moved on by the renderer once for each picture, and what SwiftUI shows over it. SwiftUI's part changes only
/// when it really differs, so a page that rests draws nothing. Fingers and cards: `EarthModel+Fingers`, the story: `EarthModel+Story`.
@MainActor @Observable
final class EarthModel {
    /// What is big over the cards while „2011 bis heute“ runs.
    enum Telling: Equatable {
        case home(year: Int)
        case step(year: Int, EarthStory.Words)
        case quiet(year: Int)
        case total(countries: Int, since: Int)
    }

    /// Which card the row goes to, asked for by the earth, not by a finger on the cards.
    struct RowTarget: Equatable {
        var trip: AlbumistID
        var isAnimated: Bool
        var id = UUID()
    }

    private(set) var content = EarthContent()
    var year: Int?
    /// The trip whose card is in the middle.
    var current: AlbumistID?
    var rowTarget: RowTarget?
    var tapped: EarthContent.Land?
    var telling: Telling?
    /// The card of the trip in the middle is unfolded (`EarthTripSheet`): the earth stands above it.
    var isUnfolded = false
    /// The place whose photo on the map unfolded the card, into `TripGeometry.places`.
    var chosenPlace: Int?
    /// The earth cannot be drawn (no Metal, a picture gone): the cards and the map still work.
    private(set) var problem: String?
    /// The earth is drawn and its colours have come or are on their way.
    private(set) var bloomed = false

    // MARK: In step with the earth

    private(set) var pins = EarthPins()
    /// Countries too small to show their colour from here.
    private(set) var dots: [EarthView.Point] = []
    private(set) var showsAll = true
    private(set) var showsPhotos = false
    /// As near as the earth's own picture goes, and Apple's map is not there (`EarthLimitWords`).
    private(set) var isAtEnd = false
    /// The compass direction at the top, in degrees; 0 while north is up, and then there is no compass.
    private(set) var heading = 0.0
    /// Land runs under the title, which ends at `titleBottom`.
    private(set) var isVeiled = false
    /// How much of Apple's map is seen over the earth, from 0 to 1 (E30-133).
    private(set) var landing = 0.0
    private(set) var titleBottom = 112.0
    /// The earth's shadow on the paper: only under the whole earth.
    private(set) var shadow: Shadow?
    /// Between two pictures with Reduce Motion.
    private(set) var isFaded = false

    /// On its way out of the start page's tile or back into it (`EarthModel+Way`); nil once the page lies open.
    var opening: Opening?

    struct Shadow: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var opacity: Double
    }

    @ObservationIgnored var motion = EarthMotion(frame: EarthModel.firstRoom, aim: .init(middle: GeoCoordinate(latitude: 40, longitude: 10), radius: 190))
    /// What the screen leaves the earth between the title and the cards (`layout`).
    @ObservationIgnored private var room = EarthModel.firstRoom
    private static let firstRoom = EarthFrame(width: 402, height: 874, top: 112, bottom: 600)
    @ObservationIgnored var colours = EarthColours()
    @ObservationIgnored var show: EarthShow?
    @ObservationIgnored private(set) var sizes = EarthPins.Sizes.large
    /// Where an unfolded card begins, as the last one did, and whether the one that is unfolded now has said so (`noteCard`).
    @ObservationIgnored private var cardTop: Double?
    @ObservationIgnored private var isCardKnown = false
    @ObservationIgnored private(set) var shapes: [AtlasShape] = []
    /// By code: half its width, and how far its land reaches from where its colour starts.
    @ObservationIgnored var halfWidths: [String: Double] = [:]
    @ObservationIgnored var reaches: [String: Double] = [:]
    @ObservationIgnored private(set) var isOpen = false
    @ObservationIgnored var isReady = false
    @ObservationIgnored var way: Way?
    /// How far the drawn earth is there, 0…1: told by the renderer.
    @ObservationIgnored var appear = 0.0
    @ObservationIgnored private var fades = 0
    /// Two fingers hold the earth, and where.
    @ObservationIgnored var grip: EarthGrip?
    @ObservationIgnored var gripPoint = EarthView.Point(x: 0, y: 0)
    @ObservationIgnored private var longestGap = 0.0
    /// The last hold went down to the ground.
    @ObservationIgnored var wentDown = false
    /// Apple's map is drawn and may come over the earth (`EarthMap`).
    @ObservationIgnored private(set) var hasMap = false
    /// Tells the map after each picture where the earth stands, and whether it rests there.
    @ObservationIgnored var moved: (_ rests: Bool) -> Void = { _ in }
    /// Whether the earth has its pictures: they may go while only the map is seen (`EarthRenderer`).
    @ObservationIgnored var isDrawn: () -> Bool = { true }
    /// The finger on the earth ended the story.
    @ObservationIgnored var endsStory = false
    /// The film or Apple's map covers the earth: its pictures may go when the iPhone runs short of memory.
    @ObservationIgnored var isCovered = false { didSet { if oldValue, !isCovered { needsPicture() } } }
    /// Asks the renderer to draw until the earth rests.
    @ObservationIgnored var needsPicture: () -> Void = {}
    @ObservationIgnored let seen: EarthSeen
    /// Asked anew each time: the user can turn Reduce Motion on while the earth is open.
    @ObservationIgnored private let reducesMotion: @MainActor () -> Bool

    init(seen: EarthSeen = EarthSeen(), reducesMotion: @escaping @MainActor () -> Bool = { UIAccessibility.isReduceMotionEnabled }) {
        self.seen = seen
        self.reducesMotion = reducesMotion
    }

    var calm: Bool { reducesMotion() }

    // MARK: What the renderer reads

    var view: EarthView { opening?.step.view ?? motion.view }
    /// The country of the trip in the middle, a little brighter.
    var front: String? { showsPhotos && telling == nil ? trip(current)?.mainCountry : nil }
    var tappedCode: String? {
        switch tapped {
        case .known(let code, _, _), .transfer(let code, _), .asked(let code, _), .unknown(let code): code
        case .disputed, nil: nil
        }
    }

    var trips: [EarthContent.Trip] { content.trips(year: year) }
    func trip(_ id: AlbumistID?) -> EarthContent.Trip? { content.trips.first { $0.id == id } }

    // MARK: Opening

    /// The user's trips. The first ones open the earth over the place where most lie; later ones (a new analysis) leave it where it is.
    func show(_ content: EarthContent, geography: EarthGeography?) {
        let isNew = content != self.content, wasEmpty = self.content.isEmpty
        guard isNew || geography != nil else { return }
        self.content = content
        if let geography { (shapes, halfWidths, reaches) = (geography.shapes, geography.halfWidths, geography.reaches) }
        // Only the shapes came: what has its colour or is getting it stays as it is.
        guard isNew || !bloomed else { return needsPicture() }
        if let year, !content.years.contains(year) { self.year = nil }
        if !trips.contains(where: { $0.id == current }) {
            // Its trip is gone, and with it the unfolded card.
            fold()
            current = trips.first?.id
            if isOpen, let current { rowTarget = RowTarget(trip: current, isAnimated: false) }
        }
        tapped = nil
        if !isOpen || wasEmpty {
            isOpen = true
            motion.jump(to: motion.frame.opening(over: trips.map(\.place)))
        }
        if telling != nil { return }
        if bloomed {
            colours.set(content.coloured(year: year))
        } else {
            // On the way out of the tile what was seen before has its colour already.
            if way != nil { colours.set(content.coloured(year: year).subtracting(new.map(\.visit.code))) }
            bloom()
        }
        needsPicture()
    }

    /// Where the earth stands: between the title and the buttons over the cards.
    func layout(_ frame: EarthFrame, sizes: EarthPins.Sizes) {
        guard frame != room || sizes != self.sizes, frame.width > 0, frame.bottom > frame.top + 80 else { return }
        let atRest = !motion.isMoving, wasAll = motion.showsAll
        if frame.height != room.height { cardTop = nil }
        room = frame
        motion.fit(free)
        self.sizes = sizes
        change(\.titleBottom, to: frame.top)
        if !isOpen || !bloomed, !isUnfolded {
            motion.jump(to: frame.opening(over: trips.map(\.place)))
        } else if atRest {
            // The same picture in the new room (a larger text, another year's cards).
            let radius = wasAll ? frame.whole : min(motion.nearest, max(frame.whole, motion.aim.radius))
            motion.jump(to: .init(middle: motion.aim.middle, radius: radius, heading: motion.aim.heading))
        }
        needsPicture()
    }

    /// The earth is there: now the colours may run.
    func ready(milliseconds: Int, megabytes: Int) {
        isReady = true
        EarthDiagnostics.store(loadMilliseconds: milliseconds, megabytes: megabytes)
        bloom()
    }

    /// `begun`: `BackOnScreen.times` when the loading began; nil for what another try cannot change.
    func failed(_ message: String, begun: Int? = nil) {
        if let begun, !BackOnScreen.shared.stayed(since: begun) {
            // Refused while the app was away: once it is back it loads again (`EarthScreen`, `EarthRenderer.loadAgain`).
            if BackOnScreen.shared.isOnScreen { needsPicture() }
            return
        }
        problem = message
        arrive()
        place()
        EarthDiagnostics.store(problem: message)
    }

    private var new: [(visit: EarthStory.Visit, after: Double)] { calm ? [] : content.story.bloom(seen: seen.codes) }

    /// Whatever is new since the last visit gets its colour; the first time that is every country. Never on the way out of the tile.
    func bloom() {
        guard isReady, isOpen, !bloomed, !content.isEmpty, !shapes.isEmpty, way == nil else { return }
        bloomed = true
        let new = self.new
        colours.set(content.coloured(year: year).subtracting(new.map(\.visit.code)))
        for (visit, after) in new { colours.start(visit, whole: reaches[visit.code] ?? 0.3, after: after + 0.25) }
        if new.isEmpty { seen.add(content.story.visits.map(\.code)) }
        needsPicture()
    }

    // MARK: Each picture

    /// Moves everything on by `seconds`; whether there is more to come.
    func advance(by seconds: Double) -> Bool {
        for event in show?.advance(by: seconds) ?? [] { tell(event) }
        meetMap()
        let moves = motion.advance(by: seconds), isOnWay = goOn(by: seconds)
        let wasRunning = colours.isRunning, runs = colours.advance(by: seconds)
        if wasRunning, !runs, telling == nil { seen.add(content.story.visits.map(\.code)) }
        place()
        moved(!moves && !isOnWay && grip == nil)
        return moves || runs || show != nil || isOnWay
    }

    /// A picture came `gap` seconds after the one before: the longest wait between globe and map is what a finger feels there, and only an
    /// iPhone can say it (`EarthDiagnostics`).
    func drew(after gap: Double) {
        if motion.landing > 0, motion.landing < 1 {
            longestGap = max(longestGap, gap)
        } else if longestGap > 0 {
            if motion.landing == 1 { EarthDiagnostics.store(passageMilliseconds: Int(max(longestGap, gap) * 1_000)) }
            longestGap = 0
        }
    }

    // MARK: Apple's map

    /// The map can be seen now, or no longer: not allowed any more it goes at once, offline once the earth is back.
    func mapChanged(isThere: Bool, atOnce: Bool = false) {
        guard isThere != hasMap || atOnce else { return }
        hasMap = isThere
        if atOnce, !isThere, motion.lands {
            motion.staysOnGlobe()
            motion.comeBack(calm: true)
            grip = nil
        }
        meetMap()
        needsPicture()
    }

    /// The map comes over an upright earth only, for its own globe is always north up; a hold goes on from where it is. An earth that
    /// was turned stays so until it is brought nearer; only where the map would be the next thing seen it turns back by itself.
    private func meetMap() {
        if hasMap, !motion.lands, telling == nil {
            if motion.canLand {
                motion.lands = true
                grip?.renew(motion, at: gripPoint)
            } else if grip == nil, !motion.isMoving {
                north()
            }
        } else if !hasMap, motion.lands, motion.landing == 0 {
            motion.staysOnGlobe()
        }
    }

    /// Only the map is seen, and the earth far below: its pictures may go when memory runs short, and come again on the way back.
    var isOnGround: Bool { motion.landing == 1 && motion.aim.radius > motion.frame.landed * 3 }

    /// What stands over the earth in this picture.
    private func place() {
        let view = motion.view, frame = motion.frame
        change(\.opening, to: way.map { Opening($0, to: view, appear: appear) })
        change(\.showsAll, to: motion.showsAll)
        change(\.showsPhotos, to: motion.showsPhotos)
        change(\.landing, to: isDrawn() || motion.landing == 0 ? motion.landing : 1)
        change(\.isAtEnd, to: motion.isClosest && !motion.lands && !hasMap && telling == nil && problem == nil)
        change(\.heading, to: telling == nil ? motion.aim.heading : 0)
        change(\.isVeiled, to: view.radius > frame.width * 1.24)
        // Without the earth (`problem`) nothing stands in an empty sky; the cards and the lists are there all the same.
        change(\.pins, to: telling == nil && problem == nil
            ? EarthPins(trips: trips, current: current, chosen: chosenPlace, home: content.home, view: view, frame: frame, sizes: sizes) : EarthPins())
        change(\.dots, to: content.story.visits.compactMap { visit in
            let isSmall = EarthCountries.withoutPixel.contains(visit.code) || (halfWidths[visit.code] ?? 1) * view.radius < 7
            guard isSmall, problem == nil, colours.codes.contains(visit.code) else { return nil }
            let (point, front) = view.point(of: visit.place)
            return front > 0.15 ? point : nil
        })
        let under = 1 - EarthView.smooth(frame.whole, frame.whole * 1.35, view.radius)
        change(\.shadow, to: under > 0 ? Shadow(x: view.centre.x, y: view.centre.y + view.radius * 1.1 - 3, width: view.radius * 1.6, opacity: under) : nil)
    }

    func change<Value: Equatable>(_ path: ReferenceWritableKeyPath<EarthModel, Value>, to value: Value) {
        if self[keyPath: path] != value { self[keyPath: path] = value }
    }

    // MARK: Moving

    /// The earth's room now: less while a card is unfolded.
    var free: EarthFrame { isUnfolded ? room.unfolded(card: cardTop) : room }

    /// The unfolded card begins at `top`; whether that is news. Only once for each: pulled up or down by a finger it does not take the earth
    /// along, and one as high as the screen (the large text sizes) leaves the earth nothing anyway.
    func noteCard(at top: Double) -> Bool {
        guard !isCardKnown, top > room.height * 0.4, top < room.height * 0.6 else { return false }
        isCardKnown = true
        let before = free.bottom
        cardTop = top
        return abs(free.bottom - before) >= 1
    }

    /// The card unfolded or folded up: the earth glides with it, with Reduce Motion it fades to its new place.
    func makeRoom() {
        if !isUnfolded { isCardKnown = false }
        if calm { fade { _ in } } else { motion.fit(free, seconds: 0.45) }
        needsPicture()
    }

    /// Turns the earth, or with Reduce Motion fades to the other picture.
    func go(to aim: EarthFrame.Aim, seconds: Double? = nil) {
        if calm {
            guard aim != motion.aim else { return }
            fade { $0.motion.jump(to: aim) }
        } else {
            motion.fly(to: aim, seconds: seconds)
        }
        needsPicture()
    }

    func fade(_ change: @escaping @MainActor (EarthModel) -> Void) {
        fades += 1
        let mine = fades
        withAnimation(.easeInOut(duration: 0.2)) { isFaded = true }
        Task {
            try? await Task.sleep(for: .milliseconds(210))
            // A later one goes somewhere else.
            guard mine == fades else { return }
            motion.fit(free)
            change(self)
            needsPicture()
            withAnimation(.easeInOut(duration: 0.2)) { isFaded = false }
        }
    }
}
