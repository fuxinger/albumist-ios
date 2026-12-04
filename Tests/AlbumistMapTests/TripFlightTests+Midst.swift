import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's beginning B „Mitten hinein“ (FABLE-IDEEN.md, Phase 2, Schritt 5; the beginning of version 2 „Reisemagazin“,
/// Fuchs 3.12.2026, 18:24: „Ja“), second by second as Fable wrote it: out of the bright paper the first stop's region,
/// low and tilted, the camera already gliding; the name over the place, anchored to the landscape; three lines in turn at
/// the bottom; the camera sinks under the name to the place, where the first photo blooms.
@Suite("Trip flight: beginning B")
struct TripFlightMidstTests {
    static let tuscany = TripFlightCruiseTests.tuscany

    /// The film with beginning B; home is given and never used (it starts in the middle of the first place).
    static func film(_ stops: [TripFlight.Stop] = tuscany, calm: Bool = false) -> TripFlight {
        TripFlight(stops: stops, home: TripFlightTests.home, calm: calm, bloom: .twoBeats, opening: .midst, ending: .lightRun)
    }

    /// The camera's height over the ground it looks at.
    static func height(_ camera: FilmCamera) -> Double { camera.distance * cos(camera.pitch * .pi / 180) }

    @Test("The map loads under the paper; it shows at 0, gone at 0.6 s; the first photo blooms at 5.0 s; no title card, no home")
    func fablesTimes() throws {
        let flight = Self.film()
        #expect(flight.opening == .midst && flight.home == nil && flight.paperRoute == nil)
        #expect(abs(flight.start + TripFlight.midstPaperSeconds) < 1e-9 && flight.reveals.first == 0)
        let visit = try #require(flight.visits.first)
        #expect(abs(visit.arrival - TripFlight.midstLanding) < 1e-9)
        // The hidden map visits the first flight's views under the paper and shows its start at 0.
        let preload = try #require(flight.preloads.first)
        #expect(preload.start == flight.start && preload.reveal == 0 && preload.views.count >= 2)
        for t in stride(from: flight.start, through: 6, by: 0.1) {
            let frame = flight.frame(at: t)
            #expect(frame.cover == 0 && frame.title == 0 && frame.opening == nil, "at \(t)")
        }
        let under = try #require(flight.frame(at: -0.01).midst)
        #expect(under.paper == 1 && under.name == 0 && under.lineShows == 0)
        let going = try #require(flight.frame(at: 0.3).midst)
        #expect(abs(going.paper - 0.5) < 1e-9)
        #expect(flight.frame(at: 0.6).midst?.paper == 0)
        #expect(flight.frame(at: TripFlight.midstLanding).midst == nil)
        // The calm film (Reduce Motion) keeps the title card.
        #expect(Self.film(calm: true).opening == .titleCard)
    }

    @Test("Low and tilted, already gliding as the paper goes, then down to the place: nearer, lower and less tilted")
    func theCameraGlidesAndSinks() throws {
        let flight = Self.film()
        let first = try #require(Self.tuscany.first)
        let start = flight.frame(at: 0).camera, landed = flight.frame(at: TripFlight.midstLanding).camera
        // „tief und schräg“: as tilted as Apple's map allows there (`FilmLens.maximumPitch`), about 1.5 km up.
        #expect(start.pitch >= 50 && start.distance <= 2_620 && Self.height(start) < 1_600)
        #expect(GeoMath.distance(start.center, first.coordinate) < 1)
        // „die Kamera gleitet schon“: it moves as the paper goes.
        let before = flight.frame(at: -0.05).camera, after = flight.frame(at: 0.05).camera
        #expect(before.distance - after.distance > 0.5)
        // „sinkt … zum Ort“: lower and nearer at the landing, never climbing on the way.
        #expect(abs(landed.distance - TripFlight.midstLandDistance) < 30 && abs(landed.pitch - TripFlight.midstLandPitch) < 1)
        #expect(Self.height(start) - Self.height(landed) > 250)
        var last = Self.height(flight.frame(at: TripFlight.midstGlideFrom).camera)
        for t in stride(from: TripFlight.midstGlideFrom, through: TripFlight.midstLanding, by: 0.05) {
            let height = Self.height(flight.frame(at: t).camera)
            #expect(height <= last + 1e-6, "climbs at \(t)")
            last = height
        }
    }

    @Test("The name stands over the place, glides with the landscape and leaves at the top as the camera sinks under it")
    func theNameStandsInTheLandscape() throws {
        let flight = Self.film()
        let first = try #require(Self.tuscany.first)
        #expect(flight.frame(at: 0.59).midst?.name == 0)
        var lastY = Double.infinity
        for t in stride(from: 1.1, through: 2.0, by: 0.1) {
            let frame = flight.frame(at: t)
            let midst = try #require(frame.midst)
            let place = try #require(flight.lens.project(first.coordinate, height: first.height, camera: frame.camera))
            // Fully there, above the place, in the upper half, never under the buttons.
            #expect(midst.name == 1, "at \(t)")
            #expect(midst.nameY < place.y - 60 && midst.nameY > flight.lens.height * TripFlight.midstNameFadeFrom, "at \(t)")
            #expect(abs(midst.nameX - flight.lens.width / 2) < flight.lens.width * 0.15, "at \(t)")
            lastY = midst.nameY
        }
        // The camera sinks under it: it rises in the picture and fades before the buttons, gone at the landing.
        var faded = false
        for t in stride(from: 2.1, to: TripFlight.midstLanding, by: 0.1) {
            let midst = try #require(flight.frame(at: t).midst)
            #expect(midst.nameY <= lastY + 1e-6, "sinks at \(t)")
            if midst.nameY < flight.lens.height * TripFlight.midstNameGone { #expect(midst.name == 0, "under the buttons at \(t)") }
            if midst.name < 1 { faded = true }
            lastY = midst.nameY
        }
        #expect(faded && lastY < flight.lens.height * TripFlight.midstNameFadeFrom)
    }

    @Test("Three lines in turn at the bottom, half a second each, from 2.0 to 3.5 s")
    func threeLines() throws {
        let flight = Self.film()
        for (t, line) in [(2.25, 0), (2.75, 1), (3.25, 2)] {
            let midst = try #require(flight.frame(at: t).midst)
            #expect(midst.line == line && midst.lineShows == 1, "at \(t)")
        }
        for t in [1.9, 2.0, 2.5, 3.0, 3.5, 3.6, 4.5] {
            #expect(flight.frame(at: t).midst?.lineShows ?? 0 < 1e-9, "at \(t)")
        }
    }

    @Test("Played against a slow map, beginning B waits under the paper for the map and shows no view undrawn")
    func waitsForTheMap() throws {
        let run = FilmPlaybackTests.play(Self.film(), drawSeconds: 0.4)
        #expect(run.playback.isFinished)
        #expect(run.passed.allSatisfy { $0.drawn }, "undrawn at \(run.passed.filter { !$0.drawn }.map(\.reveal))")
    }
}

/// Fable's version 2 „Reisemagazin“ beyond its beginning: a line in each flight from the trip's own days (idea 8: „Im Flug
/// steht unten klein …“, never with a photo's caption) and the high point at Ort 4 („Ruhe, großes Foto, 6 s“).
@Suite("Trip flight: lines in the flights and the high point")
struct TripFlightStoryTests {
    static let tuscany = TripFlightCruiseTests.tuscany

    static func film(legLines: Bool = true, highlight: Int? = 3, calm: Bool = false) -> TripFlight {
        TripFlight(stops: tuscany, home: nil, calm: calm, bloom: .twoBeats, opening: .midst, ending: .lightRun, legLines: legLines,
                   highlight: highlight)
    }

    @Test("Each flight between two photos has its line, once no photo runs through it, until just before the landing")
    func oneLineEachFlight() throws {
        let flight = Self.film()
        #expect(flight.legLines && flight.visits.count == Self.tuscany.count)
        for from in flight.visits.indices.dropLast() {
            let leaving = flight.visits[from], coming = flight.visits[from + 1]
            let middle = (leaving.closed + coming.arrival) / 2
            let line = try #require(flight.frame(at: middle).legLine, "flight from stop \(from)")
            #expect(line.from == from && line.opacity == 1)
            #expect(flight.frame(at: leaving.closed).legLine == nil && flight.frame(at: coming.arrival - 0.5).legLine == nil)
        }
        // Never while a photo comes, stands or goes back: one line at a time.
        for visit in flight.visits {
            for t in stride(from: visit.open, through: visit.closed, by: 0.1) { #expect(flight.frame(at: t).legLine == nil, "at \(t)") }
        }
        #expect(Self.film(legLines: false).frame(at: (flight.visits[0].closed + flight.visits[1].arrival) / 2).legLine == nil)
        #expect(!Self.film(calm: true).legLines)
    }

    @Test("The high point: a second of calm, the photo 1.3 times slower, 6 s on the whole screen; the other stops as before")
    func theHighPoint() throws {
        let high = Self.film(), plain = Self.film(highlight: nil)
        let times = PhotoBloom.twoBeats.times
        let visit = high.visits[3]
        #expect(high.highlight == 3 && plain.highlight == nil)
        #expect(abs(visit.open - visit.arrival - (TripFlight.highlightCalm + times.open * TripFlight.highlightSlower)) < 1e-9)
        #expect(abs(visit.full - visit.arrival - (TripFlight.highlightCalm + times.full * TripFlight.highlightSlower)) < 1e-9)
        #expect(abs(visit.fall - visit.full - TripFlight.highlightSeconds) < 1e-9)
        for index in [0, 2, 4, 5] {
            let a = high.visits[index], b = plain.visits[index]
            #expect(abs((a.full - a.arrival) - (b.full - b.arrival)) < 1e-9 && abs((a.fall - a.full) - (b.fall - b.full)) < 1e-9)
        }
        #expect(TripFlight(stops: Self.tuscany, home: nil, highlight: 9).highlight == nil)
        #expect(Self.film(calm: true).highlight == nil)
    }

    @Test("The line goes over to the next photo's tone in the first part of each flight and keeps it at the stop")
    func theLineTakesTheNextPhotosTone() throws {
        let flight = Self.film()
        let visits = flight.visits
        #expect(flight.lineTone(at: flight.start) == FilmLineTone(from: 0, to: 0, share: 1))
        #expect(flight.lineTone(at: visits[0].open) == FilmLineTone(from: 0, to: 0, share: 1))
        for from in visits.indices.dropLast() {
            let start = visits[from].closed, end = visits[from + 1].arrival
            let early = try #require(flight.lineTone(at: start + 0.01))
            #expect(early.from == from && early.to == from + 1 && early.share < 0.01, "flight from stop \(from)")
            let middle = try #require(flight.lineTone(at: start + (end - start) * 0.3))
            #expect(abs(middle.share - 0.5) < 1e-9, "flight from stop \(from)")
            #expect(flight.lineTone(at: start + (end - start) * TripFlight.lineToneShare + 0.01) == FilmLineTone(from: from, to: from + 1, share: 1))
            let there = (visits[from + 1].arrival + visits[from + 1].closed) / 2
            #expect(flight.lineTone(at: there) == FilmLineTone(from: from + 1, to: from + 1, share: 1))
        }
        let last = visits.count - 1
        #expect(flight.lineTone(at: flight.duration) == FilmLineTone(from: last, to: last, share: 1))
        #expect(TripFlight(stops: [], home: nil).lineTone(at: 0) == nil)
    }

    @Test("A photo's tone is the hue its vivid parts lean to; a grey, dark or evenly mixed photo has none")
    func aPhotosTone() throws {
        func photo(_ parts: [([UInt8], Int)]) -> [UInt8] { parts.flatMap { pixel, count in Array(repeating: pixel + [255], count: count).flatMap { $0 } } }
        let orange: [UInt8] = [255, 128, 0], sky: [UInt8] = [0, 128, 255], grey: [UInt8] = [128, 128, 128]
        let hue = try #require(FilmTone.hue(rgba: photo([(orange, 100)])))
        #expect(abs(hue - 30.1 / 360) < 0.002)
        // Grey parts do not count: the photo keeps the tone of its coloured ones, unless they are a mere speck.
        #expect(abs((FilmTone.hue(rgba: photo([(grey, 90), (orange, 10)])) ?? 0) - hue) < 1e-9)
        #expect(FilmTone.hue(rgba: photo([(grey, 199), (orange, 1)])) == nil)
        #expect(FilmTone.hue(rgba: photo([([25, 12, 0], 100)])) == nil)
        // Blue sky over orange roofs in equal parts cancel out; more roofs than sky lean to them.
        #expect(FilmTone.hue(rgba: photo([(orange, 50), (sky, 50)])) == nil)
        #expect(abs((FilmTone.hue(rgba: photo([(orange, 70), (sky, 30)])) ?? 0) - hue) < 0.002)
        // Around red the hue is the circle's mean, not the middle of the numbers.
        let red = try #require(FilmTone.hue(rgba: photo([([255, 0, 40], 50), ([255, 40, 0], 50)])))
        #expect(min(red, 1 - red) < 0.002)
        #expect(FilmTone.hue(rgba: []) == nil)
    }
}

/// Fable's version 2 „Reisemagazin“, its finale: „die Fotos springen auf, lösen sich und reihen sich über dem Abspann
/// „9 Tage · 6 Orte · 312 Fotos · 1.240 km“; das Schlussfoto liegt hell dahinter“.
@Suite("Trip flight: the magazine's finale")
struct TripFlightLineupTests {
    static let tuscany = TripFlightCruiseTests.tuscany

    static func film(_ stops: [TripFlight.Stop] = tuscany, lineup: Bool = true, calm: Bool = false, titles: Double? = 560) -> TripFlight {
        TripFlight(stops: stops, home: nil, calm: calm, bloom: .twoBeats, opening: .midst, ending: .lightRun, titles: titles, lineupPhotos: lineup)
    }

    @Test("Once the last photo settled on its stem, the photos leave one after the other; the last photo comes up behind")
    func thePhotosLeaveTheirStems() throws {
        let flight = Self.film()
        let start = try #require(flight.lineupStart)
        let lastPop = try #require(flight.pops.max())
        #expect(abs(start - (lastPop + TripFlight.lineupSettle)) < 1e-9)
        for index in flight.stops.indices {
            let leaves = start + Double(flight.lineupTurns[index]) * TripFlight.lineupStagger
            #expect(flight.frame(at: leaves - 0.01).lineup[index] == 0, "stop \(index)")
            #expect(flight.frame(at: leaves + TripFlight.lineupMove).lineup[index] == 1, "stop \(index)")
            var last = 0.0
            for t in stride(from: leaves, through: leaves + TripFlight.lineupMove, by: 0.05) {
                let share = flight.frame(at: t).lineup[index]
                #expect(share >= last, "stop \(index) goes back at \(t)")
                last = share
            }
        }
        #expect(flight.frame(at: start).finalPhoto == 0 && flight.frame(at: start + TripFlight.finalPhotoFade).finalPhoto == 1)
        // All of it before the film ends, and before that never.
        #expect(flight.lineupPlaces.sorted() == Array(flight.stops.indices) && flight.lineupTurns.sorted() == Array(flight.stops.indices))
        let lastLeaves = start + Double(flight.stops.count - 1) * TripFlight.lineupStagger + TripFlight.lineupMove
        #expect(lastLeaves < flight.duration && flight.frame(at: flight.duration).lineup.allSatisfy { $0 == 1 })
        #expect(flight.frame(at: lastPop).lineup.allSatisfy { $0 == 0 })
        // Only where asked for, never in the calm version.
        #expect(Self.film(lineup: false).frame(at: flight.duration).lineup.isEmpty && Self.film(lineup: false).lineupStart == nil)
        #expect(!Self.film(calm: true).lineupPhotos && Self.film(calm: true).frame(at: flight.duration).finalPhoto == 0)
    }

    @Test("Six photos stand in one row above the closing titles, in their places from the left, evenly apart, inside the screen")
    func oneRowAboveTheTitles() throws {
        let flight = Self.film()
        let slots = flight.stops.indices.sorted { flight.lineupPlaces[$0] < flight.lineupPlaces[$1] }.map { flight.lineupSlot($0) }
        let side = try #require(slots.first?.side)
        #expect(side > 44 && side <= TripFlight.lineupSide)
        for (index, slot) in slots.enumerated() {
            #expect(slot.side == side && abs(slot.y - (560 - TripFlight.lineupAbove - side / 2)) < 1e-9, "slot \(index)")
            #expect(slot.x - side / 2 >= TripFlight.lineupMargin - 1e-9 && slot.x + side / 2 <= flight.lens.width - TripFlight.lineupMargin + 1e-9)
            if index > 0 { #expect(abs(slot.x - slots[index - 1].x - (side + TripFlight.lineupGap)) < 1e-9) }
        }
        let left = try #require(slots.first), right = try #require(slots.last)
        #expect(abs((left.x - side / 2) - (flight.lens.width - right.x - side / 2)) < 1e-9, "centred")
        // Without a measured band of titles: where Build 58's trip ends.
        let unmeasured = Self.film(titles: nil).lineupSlot(0)
        #expect(abs(unmeasured.y + unmeasured.side / 2 + TripFlight.lineupAbove - flight.lens.height * TripFlight.finaleBand.bottom) < 1e-9)
    }

    @Test("Fourteen photos stand in two rows of seven, the first seven places above, none over another")
    func twoRowsForManyPlaces() throws {
        let stops = (0..<14).map { TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43 + Double($0) * 0.05, longitude: 11 + Double($0) * 0.04)) }
        let flight = Self.film(stops)
        let slots = stops.indices.sorted { flight.lineupPlaces[$0] < flight.lineupPlaces[$1] }.map { flight.lineupSlot($0) }
        let upper = slots[0].y, lower = slots[13].y
        #expect(slots[0..<7].allSatisfy { $0.y == upper } && slots[7...].allSatisfy { $0.y == lower } && upper < lower)
        #expect(abs(lower - upper - (slots[0].side + TripFlight.lineupGap)) < 1e-9)
        for (index, a) in slots.enumerated() {
            for b in slots[(index + 1)...] { #expect(hypot(a.x - b.x, a.y - b.y) >= a.side + TripFlight.lineupGap - 1e-9) }
            #expect(a.x - a.side / 2 >= TripFlight.lineupMargin - 1e-9 && a.x + a.side / 2 <= flight.lens.width - TripFlight.lineupMargin + 1e-9)
        }
    }

    @Test("The closing titles' numbers end with the way in kilometres where nothing else takes the fourth place")
    func theWayInTheTitles() {
        #expect(FilmFacts(days: 9, places: 6, photos: 312, kilometers: 123).shown == [.days, .places, .photos, .kilometers])
        #expect(FilmFacts(days: 9, places: 6, photos: 312, kilometers: 123).value(.kilometers) == 123)
        #expect(FilmFacts(days: 9, places: 6, photos: 312, highest: 2_500, kilometers: 123).shown == [.days, .places, .photos, .highest])
        #expect(FilmFacts(days: 9, places: 6, photos: 312, countries: 2, kilometers: 123).shown == [.days, .places, .photos, .countries])
        #expect(FilmFacts(days: 9, places: 6, photos: 312).shown == [.days, .places, .photos])
    }
}

/// Fable's version 2 „Reisemagazin“, Ort 1: „Lichtring, das Foto steht erst ganz auf seinem Farbton, dann füllt es das
/// Bild“ (T1d: „Das Foto steht zuerst ungeschnitten über seinem eigenen weichen Farbton …, dann schiebt es sich zum
/// bildfüllenden Ausschnitt. Ein Querformat-Foto sieht man so einmal ganz.“).
@Suite("Trip flight: the first photo whole, then filling")
struct TripFlightWholeFirstTests {
    static let tuscany = TripFlightCruiseTests.tuscany

    static func film(wholeFirst: Int? = 0, calm: Bool = false, pairs: [Int: PhotoPair] = [:]) -> TripFlight {
        TripFlight(stops: tuscany, home: nil, calm: calm, bloom: .twoBeats, pairs: pairs, opening: .midst, ending: .lightRun,
                   wholeFirst: wholeFirst)
    }

    @Test("The first photo grows into its whole shape, stands there, then pushes on to fill the screen; its time comes on top")
    func theFirstPhotoStandsWholeThenFills() throws {
        let flight = Self.film(), plain = Self.film(wholeFirst: nil)
        let visit = flight.visits[0], before = plain.visits[0]
        let filling = try #require(visit.filling)
        #expect(abs(filling.lowerBound - (visit.full + TripFlight.wholeStands)) < 1e-9)
        #expect(abs(filling.upperBound - filling.lowerBound - TripFlight.wholePush) < 1e-9)
        // It blooms like every photo (light ring, two beats), and fills the screen as long as before, after the whole.
        #expect(visit.open == before.open && visit.growing == before.growing && visit.full == before.full)
        #expect(abs((visit.fall - filling.upperBound) - (before.fall - before.full)) < 1e-9)
        // Every other stop as before; the film that much longer.
        #expect(flight.visits.dropFirst().allSatisfy { $0.filling == nil })
        #expect(abs(flight.duration - plain.duration - TripFlight.wholeStands - TripFlight.wholePush) < 0.05)
        // Whole while it grows and stands, then filling, never back.
        for t in stride(from: visit.open, through: filling.lowerBound, by: 0.1) {
            #expect(try #require(flight.frame(at: t).photo).whole == 1, "whole at \(t)")
        }
        var last = 1.0
        for t in stride(from: filling.lowerBound, through: filling.upperBound + 0.2, by: 0.05) {
            let whole = try #require(flight.frame(at: t).photo).whole
            #expect(whole <= last, "back to whole at \(t)")
            last = whole
        }
        #expect(last == 0)
        let standing = try #require(flight.frame(at: visit.full + 0.5).photo)
        #expect(standing.growth == 1 && standing.whole == 1)
        // No name while it stands whole; it comes as the photo fills the screen, as at every stop.
        #expect(standing.caption == 0 && flight.frame(at: filling.lowerBound).photo?.caption == 0)
        #expect(try #require(flight.frame(at: filling.upperBound + TripFlight.captionFade).photo).caption > 0.99)
        // It comes slowly closer only once it fills the screen.
        #expect(standing.scale == 1)
        #expect(try #require(flight.frame(at: visit.shrink - 0.01).photo).scale > 1.05)
        // Going back into its place, it is every other photo.
        let shrinking = try #require(flight.frame(at: visit.shrink + 0.2).photo)
        #expect(shrinking.whole == 0 && shrinking.growth < 1)
        // Every other stop fills the screen at once.
        for other in flight.visits.indices.dropFirst() {
            #expect(try #require(flight.frame(at: flight.visits[other].full + 0.5).photo).whole == 0, "stop \(other)")
        }
    }

    @Test("Never in the calm version, never at a stop with two photos, never at a stop the trip has not")
    func onlyWhereItCanShowWhole() {
        #expect(Self.film(calm: true).wholeFirst == nil && Self.film(calm: true).visits.allSatisfy { $0.filling == nil })
        let pair = PhotoPair(first: 1.5, second: 1.5)
        #expect(Self.film(pairs: [0: pair]).wholeFirst == nil && Self.film(pairs: [0: pair]).visits.allSatisfy { $0.filling == nil })
        #expect(Self.film(wholeFirst: 9).wholeFirst == nil && Self.film(wholeFirst: -1).wholeFirst == nil)
        #expect(Self.film(wholeFirst: nil).visits.allSatisfy { $0.filling == nil })
    }

    @Test("Whole, a landscape photo stands uncut across the screen in the middle; a tall one clear of the buttons and the logo")
    func theWholePlace() {
        let landscape = FilmPhoto.wholePlace(aspect: 1.5, width: 390, height: 844)
        #expect(abs(landscape.x - FilmPhoto.wholeMargin) < 1e-9 && abs(landscape.width - (390 - 2 * FilmPhoto.wholeMargin)) < 1e-9)
        #expect(abs(landscape.width / landscape.height - 1.5) < 1e-9 && abs(landscape.midY - 422) < 1e-9)
        let tall = FilmPhoto.wholePlace(aspect: 9.0 / 16, width: 390, height: 844)
        #expect(abs(tall.y - FilmPhoto.wholeTop) < 1e-9 && abs(tall.maxY - (844 - FilmPhoto.wholeTop)) < 1e-9 && abs(tall.midX - 195) < 1e-9)
        #expect(abs(tall.width / tall.height - 9.0 / 16) < 1e-9)
        let small = FilmPhoto.wholePlace(aspect: 1.5, width: 375, height: 667)
        #expect(small.x >= FilmPhoto.wholeMargin - 1e-9 && small.y >= FilmPhoto.wholeTop - 1e-9 && small.maxX <= 375 - FilmPhoto.wholeMargin + 1e-9)
    }

    @Test("Its frame: from its round marker into its whole place, lifted on the way like every photo; filling, every photo's frame")
    func theWholeFrame() {
        let origin = (x: 180.0, y: 430.0), side = 34.0, width = 390.0, height = 844.0
        // At `whole` 0 it is exactly the frame of every other photo, at every growth and lift.
        for growth in stride(from: 0.0, through: 1.0, by: 0.1) {
            for lift in [0.0, 0.5, 1.0] {
                let old = FilmPhoto.frame(growth: growth, lift: lift, origin: origin, side: side, width: width, height: height)
                let new = FilmPhoto.frame(growth: growth, lift: lift, whole: 0, aspect: 1.5, origin: origin, side: side, width: width, height: height)
                #expect(abs(old.x - new.x) < 1e-9 && abs(old.y - new.y) < 1e-9 && abs(old.width - new.width) < 1e-9
                        && abs(old.height - new.height) < 1e-9, "growth \(growth), lift \(lift)")
            }
        }
        // At its place it is the round marker; grown, its whole place; half pushed, half way to the screen.
        let marker = FilmPhoto.frame(growth: 0, lift: 0, whole: 1, aspect: 1.5, origin: origin, side: side, width: width, height: height)
        #expect(abs(marker.midX - origin.x) < 1e-9 && abs(marker.midY - origin.y) < 1e-9 && marker.width == side && marker.height == side)
        let grown = FilmPhoto.frame(growth: 1, lift: 0, whole: 1, aspect: 1.5, origin: origin, side: side, width: width, height: height)
        let place = FilmPhoto.wholePlace(aspect: 1.5, width: width, height: height)
        #expect(abs(grown.x - place.x) < 1e-9 && abs(grown.y - place.y) < 1e-9 && abs(grown.width - place.width) < 1e-9
                && abs(grown.height - place.height) < 1e-9)
        let half = FilmPhoto.frame(growth: 1, lift: 0, whole: 0.5, aspect: 1.5, origin: origin, side: side, width: width, height: height)
        #expect(abs(half.width - (grown.width + width) / 2) < 1e-9 && abs(half.height - (grown.height + height) / 2) < 1e-9)
        // Lifted as two beats' small card, its lower edge stands just above the round marker.
        let card = FilmPhoto.frame(growth: PhotoBloom.cardGrowth, lift: 1, whole: 1, aspect: 1.5, origin: origin, side: side, width: width,
                                   height: height)
        let unlifted = FilmPhoto.frame(growth: PhotoBloom.cardGrowth, lift: 0, whole: 1, aspect: 1.5, origin: origin, side: side,
                                       width: width, height: height)
        #expect(abs(card.maxY - (unlifted.midY - side / 2 - FilmPhoto.liftGap)) < 1e-9 && card.height == unlifted.height)
        #expect(card.maxY < origin.y - side / 2)
    }
}
