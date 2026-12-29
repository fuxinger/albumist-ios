import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// The way from the start page's photo into the film and back (`TravelStageWay`, A204): what was found in the draft's check (a layer that faded and
/// showed its last picture once more) must not come back. Every picture follows from the one before, and nothing stays halfway.
@Suite("Startseite: the way into the film and back")
struct TravelStageWayTests {
    typealias Way = TravelStageWay

    static let step = 1.0 / 60

    /// The parts of the page may move so much from one picture to the next, at the draft's fastest.
    private static func jumps(_ a: Way.Parts, _ b: Way.Parts) -> [String] {
        var found: [String] = []
        if abs(a.words - b.words) > 0.13 { found.append("words \(a.words) to \(b.words)") }
        if abs(a.sheet - b.sheet) > 0.135 { found.append("sheet \(a.sheet) to \(b.sheet)") }
        if let one = a.growth, let other = b.growth, abs(one.share - other.share) > 0.06 { found.append("photo \(one.share) to \(other.share)") }
        return found
    }

    /// Z607: "Film abspielen" and at once the Control Centre or a call. The film came paused, its first picture never did, and its screen lay
    /// over the page unseen: nothing answered a tap.
    @Test("Before the way begins: an album that is held shows the film's screen at once")
    func beforeIt() {
        for waits in [1, Way.longestWait] { #expect(Way.beforeIt(isOver: false, isShown: false, isHeld: false, waits: waits) == .waits) }
        #expect(Way.beforeIt(isOver: false, isShown: false, isHeld: true, waits: 1) == .isSkipped)
        #expect(Way.beforeIt(isOver: false, isShown: false, isHeld: false, waits: Way.longestWait + 1) == .isSkipped, "the page is locked for ever")
        for held in [false, true] {
            #expect(Way.beforeIt(isOver: false, isShown: true, isHeld: held, waits: 1_000) == .begins)
            for shown in [false, true] { #expect(Way.beforeIt(isOver: true, isShown: shown, isHeld: held, waits: 1) == .fades) }
        }
    }

    @Test("The page makes room in the draft's times, and the film takes the screen over only once the sheet is gone")
    func into() {
        var way = Way(isCalm: false)
        #expect(way.parts == Way.Parts())
        way.begin()
        var words: Double?, sheet: Double?, film: Double?, buttons: Double?, now = 0.0, last = way.parts
        #expect(last.words == 1 && last.sheet == 0 && last.film == 0, "the first picture is the page itself")
        for _ in 0..<120 {
            way.advance(by: Self.step)
            now += Self.step
            let parts = way.parts
            #expect(Self.jumps(last, parts).isEmpty, "\(now): \(Self.jumps(last, parts))")
            if words == nil, parts.words == 0 { words = now }
            if sheet == nil, parts.sheet == 1 { sheet = now }
            if film == nil, parts.film > 0 { film = now }
            if buttons == nil, parts.buttons > 0 { buttons = now }
            #expect(parts.film == 0 || (parts.sheet == 1 && parts.words == 0 && parts.film == 1), "\(now)")
            last = parts
        }
        #expect(abs((words ?? 9) - 0.24) < 0.03 && abs((sheet ?? 9) - 0.52) < 0.03 && abs((film ?? 9) - 0.6) < 0.03 && abs((buttons ?? 9) - 0.9) < 0.04)
        #expect(way.phase == .film && way.parts.buttons == 1 && way.parts.hidesBars)
    }

    @Test("Closed at any moment of the way in, it goes back from what is seen just then and ends as the untouched page", arguments: 0...130)
    func turnedBack(after pictures: Int) {
        var way = Way(isCalm: false), clock = TravelBookClock(score: TravelBookScore(version: .long, leaves: 3, fromStage: true)), now = 0.0
        way.begin()
        clock.advance(to: now, ready: false)
        for _ in 0..<pictures {
            now += Self.step
            way.advance(by: Self.step)
            clock.advance(to: now, ready: false)
        }
        guard clock.canTurnBack else {
            // The cover opens: from here on only the film fades (`later`).
            #expect(Double(pictures) * Self.step > 2)
            return
        }
        let reached = clock.score.way(clock.time) ?? 0, seen = way.parts
        way.turnBack(way: reached)
        clock.turnBack()
        // The page is under the album again, not beside the film's screen: no part of it moves at that moment.
        #expect(way.parts.words == seen.words && way.parts.sheet == seen.sheet && way.parts.film == 0)
        var last = way.parts, time = clock.time, count = 0
        while way.phase != .rest, count < 300 {
            now += Self.step
            count += 1
            way.advance(by: Self.step)
            clock.advance(to: now, ready: false)
            #expect(Self.jumps(last, way.parts).isEmpty, "\(count): \(Self.jumps(last, way.parts))")
            #expect(clock.time <= time && way.parts.sheet <= last.sheet + 1e-9 && way.parts.words >= last.words - 1e-9 && way.parts.film == 0)
            (last, time) = (way.parts, clock.time)
        }
        #expect(way.phase == .rest && way.parts == Way.Parts() && clock.isBack && clock.time == 0)
        // Half as fast again as the way in, and never longer than the page itself needs.
        #expect(Double(count) * Self.step < max(reached / 1.5, 0.56) + 0.05)
    }

    @Test("The album's way back also works for the short version, and while it was paused; after a tap that skips it there is none")
    func turnedClock() {
        for version in [TravelBookScore.Version.long, .short] {
            var clock = TravelBookClock(score: TravelBookScore(version: version, leaves: 2, fromStage: true))
            clock.advance(to: 0, ready: true)
            for picture in 1...50 { clock.advance(to: Double(picture) / 60, ready: true) }
            let reached = clock.score.way(clock.time) ?? 0
            clock.pause()
            #expect(clock.canTurnBack && !clock.isBack)
            clock.turnBack()
            #expect(!clock.canTurnBack)
            var pictures = 0
            clock.advance(to: 10, ready: true)
            while !clock.isBack, pictures < 200 {
                pictures += 1
                clock.advance(to: 10 + Double(pictures) / 60, ready: true)
            }
            #expect(abs(Double(pictures) / 60 - reached / 1.5) < 0.04, "\(version)")
            #expect(clock.time == 0 && !clock.isAtCut)
        }
        var elsewhere = TravelBookClock(score: TravelBookScore(version: .long, leaves: 2))
        elsewhere.turnBack()
        #expect(!elsewhere.canTurnBack && !elsewhere.isTurning)
        var skipped = TravelBookClock(score: TravelBookScore(version: .long, leaves: 2, fromStage: true))
        skipped.advance(to: 0, ready: true)
        skipped.skip()
        #expect(!skipped.canTurnBack)
    }

    @Test("Closed later, the whole page lies under the film at once and only the film fades, over the album's table first where the photo lies",
          arguments: [true, false])
    func later(overTable: Bool) {
        var way = Way(isCalm: false)
        way.begin()
        for _ in 0..<200 { way.advance(by: Self.step) }
        #expect(way.isStill, "while the film plays nothing here takes any time")
        way.leave(overTable: overTable)
        #expect(!way.isStill && way.parts.titles == 1, "the closing titles fade with the film's screen, they do not go before it")
        var film = 1.0, count = 0, table = 0.0
        #expect(way.parts.film == 1, "it begins with the picture that is seen")
        while way.phase != .rest, count < 100 {
            let parts = way.parts
            #expect(parts.words == 1 && parts.sheet == 0 && !parts.hidesBars && parts.growth == nil)
            #expect(parts.film <= film && parts.table >= table && (parts.table == 0 || overTable))
            // Nothing of the page is seen before the photo on the cover is gone.
            if overTable, parts.film < 1 { #expect(parts.table == 1) }
            (film, table) = (parts.film, parts.table)
            count += 1
            way.advance(by: Self.step)
        }
        #expect(way.parts == Way.Parts() && abs(Double(count) * Self.step - (overTable ? 0.51 : 0.34)) < 0.03)
    }

    @Test("After the closing titles the photo grows from the row into the stage without a jump, the words come last, and nothing of the film is left")
    func grows() {
        var way = Way(isCalm: false)
        way.begin()
        for _ in 0..<200 { way.advance(by: Self.step) }
        way.growBack()
        var last = way.parts, count = 0
        #expect(last.sheet == 1 && last.words == 0 && last.film == 0 && last.growth?.share == 0 && last.titles == 1)
        while way.phase != .rest, count < 200 {
            way.advance(by: Self.step)
            count += 1
            guard way.phase != .rest else { break }
            #expect(Self.jumps(last, way.parts).isEmpty && way.parts.sheet <= last.sheet && way.parts.words >= last.words && way.parts.film == 0)
            last = way.parts
        }
        // Its last picture is the page: what then goes away was covered already.
        #expect((last.growth?.share ?? 0) > 0.9998 && last.growth?.opacity == 1 && last.words == 1 && last.sheet < 0.001 && last.titles == 0)
        #expect(way.parts == Way.Parts() && abs(Double(count) * Self.step - 1) < 0.04)
    }

    @Test("Without motion nothing travels: the film fades in over the page and out again, from any moment", arguments: [0, 5, 20, 100])
    func calm(after pictures: Int) {
        var way = Way(isCalm: true)
        way.begin()
        var film = 0.0
        for _ in 0..<pictures {
            way.advance(by: Self.step)
            #expect(way.parts.words == 1 && way.parts.sheet == 0 && way.parts.growth == nil && !way.parts.hidesBars && way.parts.film >= film)
            film = way.parts.film
        }
        if pictures == 100 { way.growBack() } else { way.turnBack(way: 0.4) }
        #expect(way.phase == .fade && abs(way.parts.film - film) < 1e-9)
        for _ in 0..<40 {
            way.advance(by: Self.step)
            #expect(way.parts.film <= film + 1e-9 && way.parts.words == 1 && way.parts.sheet == 0)
            film = way.parts.film
        }
        #expect(way.parts == Way.Parts())
    }

    @Test("The app leaves the screen, or the film's trip goes: every phase ends whole at once, and the button plays again")
    func settles() {
        for phase in Way.Phase.allCases {
            var way = Way(isCalm: false)
            if phase != .rest { way.begin() }
            for _ in 0..<(phase == .rest ? 0 : phase == .into ? 10 : 100) { way.advance(by: Self.step) }
            switch phase {
            case .back: way.turnBack(way: 1.5)
            case .fade: way.leave(overTable: false)
            case .grow: way.growBack()
            case .rest, .into, .film: break
            }
            #expect(way.phase == phase)
            var gone = way
            way.settle()
            let parts = way.parts
            #expect(way.phase == (phase == .into || phase == .film ? .film : .rest), "\(phase)")
            #expect([0, 1].contains(parts.words) && [0, 1].contains(parts.sheet) && [0, 1].contains(parts.film) && parts.growth == nil, "\(phase)")
            gone.reset()
            #expect(gone.parts == Way.Parts())
            gone.begin()
            #expect(gone.phase == .into)
        }
    }

    @Test("A second tap, a tap on Close while it goes already, and a step after a long hitch change nothing")
    func twice() {
        var way = Way(isCalm: false)
        way.begin()
        way.advance(by: 0.05)
        let once = way
        way.begin()
        #expect(way == once)
        way.advance(by: 7)
        #expect(way.time < 0.15, "after a hitch it goes on where it was")
        for _ in 0..<100 { way.advance(by: Self.step) }
        way.leave(overTable: false)
        way.advance(by: Self.step)
        let leaving = way
        way.turnBack(way: 1)
        way.growBack()
        way.leave(overTable: true)
        #expect(way == leaving)
    }
}

// MARK: - The row and the photo that grows

extension TravelStageWayTests {
    @Test("The start page's photo lies in the middle of the row, no photo lies there twice, and the others stay the film's own")
    func row() {
        let ids = (0..<9).map { AssetID("p\($0)") }, title = ids[0]
        #expect(TravelBookFlock.row(own: [ids[1], ids[2], ids[3], ids[4], ids[5]], more: [], title: title) == [.own, .own, .title, .own, .own])
        // It is the first stop's own: that shows its next best, which no other place shows.
        let more = [[title, ids[2], ids[7]], [ids[2]], [], [], []]
        #expect(TravelBookFlock.row(own: [title, ids[2], ids[3], ids[4], ids[5]], more: more, title: title) == [.other(ids[7]), .own, .title, .own, .own])
        // It has no other: what would lie in the middle.
        #expect(TravelBookFlock.row(own: [ids[1], ids[2], ids[3], title], more: [[], [], [], [title]], title: title) == [.own, .own, .title, .middle])
        #expect(TravelBookFlock.row(own: [title], more: [[title]], title: title) == [.title])
        #expect(TravelBookFlock.row(own: [nil, nil], more: [], title: title) == [.own, .title] && TravelBookFlock.row(own: [], more: [], title: title).isEmpty)
    }

    @Test("The photo begins to grow exactly where the row has it and ends point for point on the stage, on every iPhone",
          arguments: [(402.0, 874.0, 3.0), (375, 667, 2), (440, 956, 3), (390, 844, 3)])
    func place(width: Double, height: Double, scale: Double) throws {
        let photo = TravelBookCover.Photo(columns: Int(width * scale)), lens = FilmLens(width: width, height: height, below: 14)
        let slots = FilmEditorialFinale.layoutPrints(selectedStops: [0, 1, 2, 3, 4], lens: lens, titlesTop: height * 0.52)
        let landings = slots.map { TravelBookFarewell.Landing(x: $0.x, y: $0.y, width: $0.width, height: $0.height) }
        let start = TravelBookOpening.Landing(x: 0, z: 0, distance: 90, tilt: 12, turn: 0, below: 0)
        let farewell = TravelBookFarewell(start: start, width: width, height: height, titlesTop: height * 0.52, small: 8, big: [], evening: nil,
                                          landings: landings, seed: 3)
        let middle = TravelBookFlock.middle(of: 5)
        #expect(farewell.print(middle, at: 12.9) == nil && farewell.print(7, at: 15) == nil, "it still flies, or there is none")
        #expect(farewell.print(middle, at: TravelBookFarewell.seconds) == landings[middle] && abs(landings[middle].x - width / 2) < 0.01)
        // "Fertig" is there from 14.2 s on, before the photo quite lies still: the growing one begins just where it is.
        var last: TravelBookFarewell.Landing?
        for time in stride(from: 14.2, through: 15.2, by: 1.0 / 60) {
            guard let print = farewell.print(middle, at: time) else { continue }
            if let last { #expect(hypot(last.x - print.x, last.y - print.y) < 1.2 && abs(last.width - print.width) < 0.8) }
            last = print
        }
        #expect(last == landings[middle])
        let print = landings[middle], first = Way.place(0, from: print, photo: photo, width: width), end = Way.place(1, from: print, photo: photo, width: width)
        #expect(first == Way.Place(x: print.x, y: print.y, width: print.width, height: print.height, corner: 6))
        let tall = Double(photo.rows) / scale
        #expect(end == Way.Place(x: width / 2, y: tall / 2, width: width, height: width * Double(photo.rows) / Double(photo.columns), corner: 0))
        #expect(abs(end.height - tall) < 1e-9, "point for point")
        // It never grows past the stage, nor shrinks on the way.
        var wide = 0.0
        for step in 0...60 {
            let now = Way.place(Way.swells.at(Double(step) / 60), from: print, photo: photo, width: width)
            #expect(now.width >= wide && now.width <= width + 1e-9)
            wide = now.width
        }
    }

    /// Fuchs 29.12.2026: the own landscape draws the film's line in its picture. The album's own line over it would be a second one.
    @Test("The album draws its line at once, or as the page takes over from a picture that shows one")
    func oneLine() {
        let start = TravelBookOpening.Landing(x: 0, z: 0, distance: 90, tilt: 12, turn: 0, below: 0)
        var farewell = TravelBookFarewell(start: start, width: 402, height: 874, titlesTop: 450, small: 8, big: [], evening: nil, landings: [], seed: 3)
        let times = stride(from: 0.0, through: 3, by: 0.05)
        #expect(times.allSatisfy { farewell.frame(at: $0).values.way.y == 1 })
        farewell.pictureHasLine = true
        for time in times {
            let values = farewell.frame(at: time).values
            // `wind.z`: how much of the film's picture still shows.
            #expect(abs(values.way.y - (1 - values.wind.z)) < 1e-6)
        }
        #expect(farewell.frame(at: 0.5).values.way.y == 0 && farewell.frame(at: 2).values.way.y == 1)
    }

    @Test("The curves are the browser's: known points of cubic-bezier")
    func curves() {
        let ease = Way.Curve(0.25, 0.1, 0.25, 1)
        #expect(abs(ease.at(0.5) - 0.8024) < 0.001 && abs(ease.at(0.2) - 0.2952) < 0.001 && ease.at(0) == 0 && ease.at(1) == 1 && ease.at(-1) == 0)
    }

    // MARK: The diagnostics report

    @Test("The report says how the way went, what was left out, and why there was none; never a trip")
    func report() {
        var line = TravelStageMeasurement()
        (line.version, line.prepared, line.megabytes, line.firstPicture, line.waited, line.seconds) = ("long", 0.62, 84, 0.12, false, 0.6)
        line.picture(after: 1.0 / 60, period: 1.0 / 60, isBack: false)
        line.picture(after: 3.0 / 60, period: 1.0 / 60, isBack: false)
        line.picture(after: 0, period: 1.0 / 60, isBack: false)
        #expect(line.line == "start page way: long, ready yes (0.6 s, 84 MB), first picture 0.1 s, waited no, took 0.6 s, pictures 4, dropped 2; back -")
        (line.back, line.backSeconds) = ("grew", 1)
        line.picture(after: 1.0 / 60, period: 1.0 / 60, isBack: true)
        #expect(line.line.hasSuffix("; back grew in 1.0 s, pictures 1, dropped 0"))
        #expect(TravelStageMeasurement(problem: "Reduce Motion").line == "start page way: none (Reduce Motion); back -")
    }
}
