import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// A photo the film ends softly in (`FilmSoftLanding`, A272, Fuchs 30.12.2026: „Ja, so einbauen“): it grows out of the light the ground's page
/// draws at its place, lies on the bright landscape and goes back into the light, frame by frame, on a large and on a small iPhone.
@Suite("Trip film: ending softly in a photo")
struct FilmSoftLandingTests {
    typealias Screen = (width: Double, height: Double)

    static let screens: [Screen] = [(402, 874), (375, 667)]
    /// Upright, square, across, a panorama and a very high one.
    static let shapes = [0.75, 1, 1.5, 3.2, 0.4]

    static let flight = FilmGroundPicturesTests.film(FilmGroundPicturesTests.trips[0])

    /// A landing that shows its photo at once, and one that first shows its place's name large (`FilmShowcase`).
    static func visits() throws -> [TripFlight.Visit] {
        var plain = try #require(flight.visits.first { $0.pass == nil && $0.pair == nil })
        plain.show = nil
        var named = plain
        named.show = .sight
        let longer = FilmShowcase.sight.alone + FilmShowcase.sight.fan - (named.shrink - named.open)
        (named.shrink, named.fall, named.closed) = (named.shrink + longer, named.fall + longer, named.closed + longer)
        return [plain, named]
    }

    static func place(on screen: Screen) -> (x: Double, y: Double) { (screen.width * 0.31, screen.height * 0.66) }

    static func state(_ visit: TripFlight.Visit, at time: Double, count: Int, shape: Double = 0.75, on screen: Screen) -> FilmStopFanState? {
        FilmStopFanLayout.evaluateStop(stop: 1, time: time, visit: visit, photoGrowth: 1, availableCount: count, aspects: [shape, 1.33, 1, 0.8],
                                       anchor: place(on: screen), marker: (x: 10, y: 10), softly: true, screen: screen)
    }

    static func frames(_ visit: TripFlight.Visit) -> [Double] { Array(stride(from: visit.open - 0.1, to: visit.closed + 0.1, by: 1.0 / 60)) }

    /// As the page has it (`weichStand` in the landscape's `foto.js`, edition 11), worked out by the page's own program: seconds since the photo
    /// began to grow and until it is back, how large, how opaque, how bright. Both draw the same moment, the page the light and the app the photo.
    @Test func theTimesAreThePages() {
        let page = [(0.00, 3.80, 0.0000, 0.0000, 0.5500), (0.05, 3.75, 0.1514, 0.2086, 0.5392), (0.10, 3.70, 0.2862, 0.6310, 0.5093),
                    (0.20, 3.60, 0.5103, 1.0000, 0.4074), (0.35, 3.45, 0.7480, 1.0000, 0.2069), (0.55, 3.25, 0.9223, 1.0000, 0.0108),
                    (1.00, 2.80, 1.0000, 1.0000, 0.0000), (2.90, 0.90, 1.0000, 1.0000, 0.0000), (3.05, 0.75, 0.9590, 1.0000, 0.0000),
                    (3.25, 0.55, 0.6964, 1.0000, 0.0613), (3.40, 0.40, 0.4271, 0.7407, 0.3840), (3.50, 0.30, 0.2539, 0.2593, 0.5000),
                    (3.60, 0.20, 0.1111, 0.0000, 0.5000), (3.75, 0.05, 0.0018, 0.0000, 0.5000)]
        for (since, left, size, opacity, bright) in page {
            let stand = FilmSoftLanding.stand(since, left: left)
            #expect(abs(stand.size - size) < 1e-3 && abs(stand.opacity - opacity) < 1e-3 && abs(stand.bright - bright) < 1e-3, "\(since) s: \(stand)")
        }
    }

    @Test(arguments: [1, 2, 3, 4])
    func everyPhotoMovesWithoutAJump(count: Int) throws {
        for (visit, screen) in try Self.visits().flatMap({ visit in Self.screens.map { (visit, $0) } }) {
            var before: [Int: FilmStopFanCard] = [:], shown = Set<Int>()
            for time in Self.frames(visit) {
                let cards = Dictionary(uniqueKeysWithValues: (Self.state(visit, at: time, count: count, on: screen)?.cards ?? []).map { ($0.index, $0) })
                for (index, card) in cards {
                    guard let last = before[index] else {
                        #expect(card.opacity < 0.1, "photo \(index) comes at once at \(time) s")
                        continue
                    }
                    shown.insert(index)
                    let moved = hypot(card.rect.midX - last.rect.midX, card.rect.midY - last.rect.midY)
                    #expect(moved < 32 && abs(card.rect.width - last.rect.width) < 32, "photo \(index) at \(time) s: \(moved), \(card.rect.width)")
                    // The further ones come out from under the first one as over every map: there in six pictures of the film.
                    #expect(abs(card.opacity - last.opacity) < (index == 0 ? 0.2 : 0.35) && abs(card.bright - last.bright) < 0.1)
                    #expect(abs(card.rotationDegrees - last.rotationDegrees) < 0.5)
                }
                for (index, card) in before where cards[index] == nil { #expect(card.opacity < 0.1, "photo \(index) is gone at once at \(time) s") }
                before = cards
            }
            #expect(shown.count == count)
        }
    }

    /// It comes out of the light and goes back into it: small, bright, at the place.
    @Test(arguments: [1, 3])
    func outOfThePlaceAndBackIntoIt(count: Int) throws {
        for (visit, screen) in try Self.visits().flatMap({ visit in Self.screens.map { (visit, $0) } }) {
            let place = Self.place(on: screen)
            func apart(_ card: FilmStopFanCard) -> Double { hypot(card.rect.midX - place.x, card.rect.midY - place.y) }
            let first = try #require(Self.state(visit, at: visit.open + 0.02, count: count, on: screen)?.cards.first)
            #expect(apart(first) < 8 && first.rect.width < screen.width * 0.12 && first.bright > 0.5 && first.opacity < 0.1)
            #expect(Self.state(visit, at: visit.open - 0.01, count: count, on: screen) == nil)
            #expect(Self.state(visit, at: visit.closed, count: count, on: screen) == nil)
            // Away before it is a small white spot over the light, which is back by then.
            for time in Self.frames(visit) where time > visit.closed - 0.2 && time < visit.closed {
                let state = try #require(Self.state(visit, at: time, count: count, on: screen))
                #expect(state.cards.map(\.index) == [0] && state.cards[0].opacity < 0.001 && apart(state.cards[0]) < screen.height * 0.2)
            }
            // Of several the first one goes last.
            let leaving = try #require(Self.state(visit, at: visit.closed - 0.4, count: count, on: screen)).cards
            #expect(leaving.dropFirst().allSatisfy { $0.opacity < leaving[0].opacity })
        }
    }

    /// A single photo lies there uncut, wide, and clear of the large name over it, the buttons and the words under it.
    @Test func itLiesUncut() throws {
        for (visit, screen) in try Self.visits().flatMap({ visit in Self.screens.map { (visit, $0) } }) {
            for shape in Self.shapes {
                let there = Self.frames(visit).filter { $0 > visit.open + 1 && $0 < visit.closed - 0.85 }
                let cards = there.compactMap { Self.state(visit, at: $0, count: 1, shape: shape, on: screen)?.cards.first }
                let card = try #require(cards.first), named = visit.show != nil
                #expect(there.count > 60 && cards.count == there.count && cards.allSatisfy { $0.rect == card.rect && $0.opacity == 1 && $0.bright == 0 })
                #expect(cards.allSatisfy { $0.rotationDegrees == 0 })
                // As every photo of the film, one wider than 2.4 or narrower than .45 shows its middle.
                #expect(abs(card.rect.width / card.rect.height - min(max(shape, 0.45), 2.4)) < 1e-9)
                #expect(abs(card.rect.midX - screen.width / 2) < 1e-9 && card.rect.width <= screen.width * 0.93 + 1e-9)
                #expect(card.rect.width >= screen.width * 0.93 - 1e-9 || card.rect.height > screen.height * 0.5, "\(shape): as large as there is room")
                #expect(card.rect.y >= screen.height * (named ? FilmDepthStage.topShare : 0.18) - 1e-9)
                #expect(card.rect.y + card.rect.height <= screen.height * 0.82)
            }
        }
    }

    /// „Nothing is pretended“: the landscape stays bright, and the page's light alone marks the place.
    @Test func nothingDarkensTheLandscape() throws {
        for visit in try Self.visits() {
            for count in 1...4 {
                for time in Self.frames(visit) {
                    guard let state = Self.state(visit, at: time, count: count, on: Self.screens[0]) else { continue }
                    #expect(state.mapVeilOpacity == 0 && state.anchorOpacity == 0)
                }
            }
        }
    }

    /// A photo taken apart keeps the card it was laid out for, with its subject before the name.
    @Test func aPhotoTakenApartKeepsItsCard() throws {
        let visit = try Self.visits()[1], screen = Self.screens[0], stage = PhotoPair.Rect(x: 42, y: 220, width: 318, height: 380)
        let state = try #require(FilmStopFanLayout.evaluateStop(stop: 1, time: visit.open + 1.4, visit: visit, availableCount: 1, aspects: [0.75],
                                                                anchor: Self.place(on: screen), stage: stage, softly: true, screen: screen))
        #expect(state.alone == stage && state.cards[0].rect == stage && state.lead.depth == 1)
    }

    /// Over such a ground a stop with a single photo has it over the landscape too, never the whole screen dark; elsewhere all stays as it was.
    @Test func aSinglePhotoLeavesTheLandscapeInSight() {
        let flight = Self.flight, landings = flight.visits.indices.filter { flight.visits[$0].pass == nil && flight.wholeFirst != $0 }
        #expect(!landings.isEmpty)
        for stop in flight.visits.indices {
            let lands = landings.contains(stop)
            #expect(flight.fans(stop, photos: 1, softly: true) == lands && !flight.fans(stop, photos: 0, softly: true))
            #expect(flight.fans(stop, photos: 1) == (lands && flight.stops[stop].hasDetailed3D) && flight.fans(stop, photos: 2) == lands)
        }
        #expect(!flight.fans(flight.stops.count, photos: 1, softly: true))
    }

    /// Where the photo went back into the page's light, no round photo comes in its place, until the light runs along the whole trip.
    @Test func theLightMarksThePlace() throws {
        let flight = Self.flight, run = try #require(flight.runTime)
        for (index, visit) in flight.visits.enumerated() {
            for time in stride(from: visit.closed, to: max(run.lowerBound - TripFlight.markFade, visit.closed), by: 0.1) {
                #expect(flight.markOnDrawnLine(index, softly: true, at: time) == 0)
            }
            #expect([run.lowerBound, flight.duration].allSatisfy { flight.markOnDrawnLine(index, softly: true, at: $0) == 1 })
        }
    }
}
