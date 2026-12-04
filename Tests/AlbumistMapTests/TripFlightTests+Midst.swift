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

    @Test("Each flight between two photos has its line, from the photo back in its place to just before the landing")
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
