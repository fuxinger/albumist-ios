import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 5, „Zwei Fotos versetzt“ (Fuchs 3.12.2026, 15:51: „Bau 5,6,7“), on top of two beats (Fuchs' pick of idea
/// 4): „Foto 1 steht 2,2 s im Vollbild. 2,2 bis 3,0 s gleitet Foto 2 als etwas kleinerer Abzug mit hellem Rand versetzt
/// darüber. 3,0 bis 5,5 s stehen beide. Dann fallen sie nacheinander in den Punkt zurück. Zwei Querformat-Fotos stehen
/// übereinander, gegeneinander verschoben.“
extension TripFlightTests {
    static let screens: [(Double, Double)] = [(390, 844), (375, 667), (440, 956), (320, 568)]
    /// A portrait photo over a landscape one (print), a landscape over a portrait (print), two landscape ones (stacked).
    static let printOverLandscape = PhotoPair(first: 1.5, second: 0.62)
    static let printOverPortrait = PhotoPair(first: 0.62, second: 1.5)
    static let stacked = PhotoPair(first: 1.33, second: 1.78)

    static func pairFilm(_ pairs: [Int: PhotoPair], km: Double = 30, calm: Bool = false) -> TripFlight {
        TripFlight(stops: stops(km, count: 3), home: nil, calm: calm, bloom: .twoBeats, pairs: pairs)
    }

    @Test("Two photos: the first alone 2.2 s, the second glides in until 3.0 s, both stand until 5.5 s, then one after the other")
    func pairKeepsFablesTimes() throws {
        let flight = Self.pairFilm([1: Self.stacked])
        let single = flight.visits[0], pair = flight.visits[1]
        #expect(abs(pair.slide - pair.full - 2.2) < 1e-9 && abs(pair.slid - pair.full - 3.0) < 1e-9)
        #expect(abs(pair.fall - pair.full - 5.5) < 1e-9 && abs(pair.shrink - pair.fall - 0.4) < 1e-9)
        #expect(abs(pair.closed - pair.shrink - TripFlight.photoShrink) < 1e-9)
        #expect(single.pair == nil && single.slide == single.shrink && single.fall == single.shrink)
        #expect(abs(single.shrink - single.full - 4.5) < 1e-9)
        // Nothing of the second before it glides in; in its place from 3.0 s; gone once it is back in the point.
        #expect(flight.frame(at: pair.slide - 0.01).second == nil)
        let entering = try #require(flight.frame(at: pair.slide + 0.001).second)
        #expect(entering.stop == 1 && entering.slide < 0.02 && entering.growth == 1)
        let lying = try #require(flight.frame(at: pair.slid).second)
        #expect(lying.slide == 1 && lying.growth == 1 && lying.opacity == 1)
        #expect(flight.frame(at: pair.fall + TripFlight.photoShrink).second == nil)
        // Both stand: the first fills its place until it follows the second.
        for t in stride(from: pair.full, to: pair.shrink, by: 1.0 / 60) {
            let photo = try #require(flight.frame(at: t).photo)
            #expect(photo.stop == 1 && photo.growth == 1, "the first goes back too early at \(t) s")
        }
        var growth = 2.0
        for t in stride(from: pair.fall, to: pair.fall + TripFlight.photoShrink, by: 1.0 / 60) {
            let second = try #require(flight.frame(at: t).second)
            #expect(second.growth <= growth + 1e-12, "the second grows again at \(t) s")
            growth = second.growth
        }
        // A stop with two photos lasts 1.4 s longer: 5.5 s instead of 4.5 s, and 0.4 s between the two going back.
        let none = Self.pairFilm([:])
        #expect(abs(flight.duration - none.duration - 1.4) < 1e-6)
    }

    @Test("Stacked, the first goes from the whole screen to its place above the second while the second glides in")
    func stackedFirstMovesUp() throws {
        let flight = Self.pairFilm([0: Self.stacked, 2: Self.printOverLandscape])
        let stacked = flight.visits[0], print = flight.visits[2]
        #expect(try #require(flight.frame(at: stacked.slide).photo).pair == 0)
        #expect(try #require(flight.frame(at: stacked.slid).photo).pair == 1)
        #expect(try #require(flight.frame(at: stacked.shrink + 0.3).photo).pair == 1)
        var share = -1.0
        for t in stride(from: stacked.full, to: stacked.closed, by: 1.0 / 60) {
            let photo = try #require(flight.frame(at: t).photo)
            #expect(photo.pair >= share, "the first goes back towards the whole screen at \(t) s")
            share = photo.pair
        }
        // In the print form the first stays on the whole screen.
        for t in stride(from: print.full, to: print.closed, by: 1.0 / 60) {
            #expect(try #require(flight.frame(at: t).photo).pair == 0)
        }
    }

    @Test("The name goes before either photo goes back; the film waits for the map with both still standing")
    func pairWaitsWithBothStanding() throws {
        let flight = Self.pairFilm([1: Self.printOverLandscape])
        let pair = flight.visits[1]
        #expect(try #require(flight.frame(at: pair.slid + 1).photo).caption > 0.99)
        #expect(try #require(flight.frame(at: pair.fall).photo).caption < 1e-9)
        #expect(flight.reveals == [0] + flight.visits.map(\.fall))
        #expect(flight.preloads.dropFirst().map(\.reveal) == flight.visits.map(\.fall))
        // The camera stands still from the reveal until the first goes back, where the next flight starts.
        #expect(flight.camera(at: pair.fall) == flight.camera(at: pair.shrink))
        // The map shows again only once the first is on its way back, as with one photo.
        #expect(flight.frame(at: pair.shrink).mapDim >= 0.999)
    }

    @Test("Print: the second, a little smaller, lies right of and below the middle; the first shows around it")
    func printLiesOverTheFirst() {
        for (width, height) in Self.screens {
            for aspect in [0.5, 0.62, 0.75, 1.0, 1.33, 1.5, 2.5] {
                let pair = PhotoPair(first: aspect >= 1 ? 0.62 : 1.5, second: aspect)
                #expect(pair.form == .print)
                let place = pair.secondPlace(width: width, height: height)
                #expect(abs(place.width / place.height - aspect) < 1e-9, "the print is not its photo's shape")
                #expect(place.x >= 0.05 * width && place.maxX <= width - 0.02 * width, "\(aspect) at \(width) pt: off the sides")
                #expect(place.y >= 0.14 * height, "\(aspect) at \(width) pt: reaches the pause button")
                #expect(place.maxY <= 0.82 * height, "\(aspect) at \(width) pt: covers the place's name")
                #expect(place.midX > width / 2 && place.midY > height / 2, "not right of and below the middle")
                #expect(place.width >= 0.7 * width || place.height >= 0.5 * height, "\(aspect) at \(width) pt: too small for a print")
                let first = pair.firstPlace(width: width, height: height)
                #expect(first == PhotoPair.Rect(x: 0, y: 0, width: width, height: height))
                let start = pair.secondStart(width: width, height: height)
                #expect(start.x >= width && start.width == place.width, "it does not glide in from off the screen")
            }
        }
    }

    @Test("Stacked: two landscape photos one above the other, the upper to the left, the lower to the right, almost whole")
    func stackedLandscapePhotos() {
        for (width, height) in Self.screens {
            for (a1, a2) in [(1.33, 1.33), (1.5, 1.5), (1.33, 1.78), (1.78, 1.5), (2.0, 3.0), (1.05, 1.1)] {
                let pair = PhotoPair(first: a1, second: a2)
                #expect(pair.form == .stacked)
                let upper = pair.firstPlace(width: width, height: height), lower = pair.secondPlace(width: width, height: height)
                #expect(abs(upper.width / upper.height - a1) < 1e-9 && abs(lower.width / lower.height - a2) < 1e-9)
                #expect(upper.midX < width / 2 && lower.midX > width / 2, "not shifted against each other")
                #expect(upper.x >= 0 && lower.maxX <= width, "off the screen at \(width) pt")
                #expect(upper.y >= 0.16 * height - 1e-9, "\(a1)/\(a2) at \(width) pt: reaches the pause button")
                #expect(lower.maxY <= 0.8 * height + 1e-9, "\(a1)/\(a2) at \(width) pt: covers the place's name")
                // One above the other, overlapping a little like two prints on a table.
                let overlap = upper.maxY - lower.y
                #expect(overlap > 0 && overlap <= 0.07 * min(upper.height, lower.height) + 1e-9)
                // Each shows far more of its photo than the whole screen does (its middle third).
                #expect(upper.width >= 0.6 * width && lower.width >= 0.6 * width, "\(a1)/\(a2) at \(width) pt: too small")
            }
        }
    }

    @Test("Every frame of both photos moves smoothly: no jump, into the point, from the edge of the screen")
    func pairFramesMoveSmoothly() throws {
        for pair in [Self.stacked, Self.printOverLandscape, Self.printOverPortrait] {
            let flight = Self.pairFilm([1: pair])
            let visit = flight.visits[1]
            for (width, height) in Self.screens {
                let middle = (x: width / 2, y: height / 2)
                var lastFirst: PhotoPair.Rect?, lastSecond: PhotoPair.Rect?
                for t in stride(from: visit.full, to: visit.closed, by: 1.0 / 60) {
                    let frame = flight.frame(at: t)
                    let photo = try #require(frame.photo)
                    let first = pair.firstFrame(share: photo.pair, growth: photo.growth, origin: middle, side: 34, width: width,
                                                height: height)
                    if let lastFirst { #expect(Self.step(lastFirst, first) < 0.06 * height, "the first jumps at \(t) s, \(pair)") }
                    lastFirst = first
                    if let second = frame.second {
                        let rect = pair.secondFrame(slide: second.slide, growth: second.growth, origin: middle, side: 34, width: width,
                                                    height: height)
                        if let lastSecond { #expect(Self.step(lastSecond, rect) < 0.12 * height, "the second jumps at \(t) s, \(pair)") }
                        lastSecond = rect
                    }
                }
                // Both end in the point, the second before the first.
                let end = pair.secondFrame(slide: 1, growth: 0, origin: middle, side: 34, width: width, height: height)
                #expect(abs(end.midX - middle.x) < 1e-9 && abs(end.width - 34) < 1e-9)
                let first = pair.firstFrame(share: 1, growth: 0, origin: middle, side: 34, width: width, height: height)
                #expect(abs(first.midY - middle.y) < 1e-9 && abs(first.height - 34) < 1e-9)
            }
        }
    }

    static func step(_ a: PhotoPair.Rect, _ b: PhotoPair.Rect) -> Double {
        max(abs(a.x - b.x), abs(a.y - b.y), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
    }

    @Test("The first photo shows the screen's cut while it fills the screen and its whole self in its place, never stretched")
    func pairWindowsKeepTheShape() {
        let screen = 390.0 / 844
        for aspect in [1.33, 1.5, 1.78] {
            // The cut as the app makes it (`FilmPictureCut.window`), around a point right of the middle.
            let w = screen / aspect, focus = (x: 0.7, y: 0.45)
            let cutX = min(max(focus.x - w / 2, 0), 1 - w)
            let from = (x: cutX + w / 2, y: 0.5)
            let start = PhotoPair.window(aspect: aspect, frameAspect: screen, from: from, share: 0)
            #expect(abs(start.x - cutX) < 1e-9 && abs(start.width - w) < 1e-9 && start.y == 0 && start.height == 1)
            let end = PhotoPair.window(aspect: aspect, frameAspect: aspect, from: from, share: 1)
            #expect(abs(end.x) < 1e-9 && abs(end.width - 1) < 1e-9 && abs(end.y) < 1e-9 && abs(end.height - 1) < 1e-9)
            for share in stride(from: 0.0, through: 1.0, by: 0.05) {
                let frameAspect = screen + (aspect - screen) * share
                let window = PhotoPair.window(aspect: aspect, frameAspect: frameAspect, from: from, share: share, scale: 1.03,
                                              focus: (x: from.x, y: 0.45))
                #expect(abs(window.width * aspect / window.height - frameAspect) < 1e-9, "stretched at \(share)")
                #expect(window.x >= -1e-9 && window.maxX <= 1 + 1e-9 && window.y >= -1e-9 && window.maxY <= 1 + 1e-9)
            }
        }
    }

    @Test("The calm version shows one photo a stop; a pair for a stop the trip does not have is left out")
    func calmShowsOnePhoto() {
        let calm = Self.pairFilm([1: Self.stacked], calm: true)
        #expect(calm.pairs.isEmpty && calm.visits.allSatisfy { $0.pair == nil })
        #expect(Self.frames(calm).allSatisfy { $0.frame.second == nil })
        let odd = Self.pairFilm([7: Self.stacked])
        #expect(odd.pairs.isEmpty && odd.visits == Self.pairFilm([:]).visits)
    }
}
