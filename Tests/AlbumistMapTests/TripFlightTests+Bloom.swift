import Foundation
import Testing
@testable import AlbumistCore
@testable import AlbumistMap

/// Fable's idea 4, „Das Foto blüht in zwei Takten auf“ (Fuchs 3.12.2026: „Gleich Idee 4 bauen“; after Build 58 the
/// photos should grow slower): three versions for Fuchs to pick from (Fable: „1,0 s; 1,6 s; zwei Takte“), each checked
/// frame by frame like Build 58's growth.
extension TripFlightTests {
    static let blooms: [PhotoBloom] = [.build58, .grows(seconds: 1.0), .grows(seconds: 1.6), .twoBeats]

    static func film(_ km: Double, bloom: PhotoBloom) -> TripFlight {
        TripFlight(stops: stops(km, count: 3), home: km <= 300 ? home : nil, bloom: bloom, edition: .journey)
    }

    @Test("Build 58's photo is unchanged; 1.0 s and 1.6 s grow in one go in that time, without lifting")
    func bloomsInOneGo() throws {
        let old = Self.film(30, edition: .journey), same = Self.film(30, bloom: .build58)
        #expect(old.visits == same.visits && old.duration == same.duration)
        for seconds in [1.0, 1.6] {
            let flight = Self.film(30, bloom: .grows(seconds: seconds))
            for visit in flight.visits {
                #expect(abs(visit.open - visit.arrival - 0.15) < 1e-9)
                #expect(abs(visit.full - visit.open - seconds) < 1e-9)
                #expect(visit.standing == visit.open && visit.growing == visit.open)
                var before = -1.0
                for t in stride(from: visit.open, through: visit.full, by: 1.0 / 60) {
                    let photo = try #require(flight.frame(at: t).photo)
                    #expect(photo.lift == 0)
                    #expect(photo.growth >= before, "the photo shrinks at \(t) s")
                    before = photo.growth
                }
                #expect(try #require(flight.frame(at: visit.full).photo).growth == 1)
            }
        }
    }

    @Test("Two beats: 0.2 to 0.8 s it lifts as a small card, to 1.3 s it stands above its place, to 2.6 s it grows on")
    func bloomsInTwoBeats() throws {
        let flight = Self.film(30, bloom: .twoBeats)
        let card = PhotoBloom.cardGrowth
        for visit in flight.visits {
            #expect(abs(visit.open - visit.arrival - 0.2) < 1e-9)
            #expect(abs(visit.standing - visit.arrival - 0.8) < 1e-9)
            #expect(abs(visit.growing - visit.arrival - 1.3) < 1e-9)
            #expect(abs(visit.full - visit.arrival - 2.6) < 1e-9)
            #expect(abs(visit.shrink - visit.full - 4.5) < 1e-9)
            // It stands still as the small card, lifted.
            for t in stride(from: visit.standing, to: visit.growing, by: 1.0 / 60) {
                let photo = try #require(flight.frame(at: t).photo)
                #expect(abs(photo.growth - card) < 1e-9 && photo.lift == 1, "the card moves at \(t) s")
            }
            // It only ever grows, lifts first and comes down into the whole screen as it grows on.
            var growth = -1.0, lift = 0.0
            for t in stride(from: visit.open, through: visit.full, by: 1.0 / 60) {
                let photo = try #require(flight.frame(at: t).photo)
                #expect(photo.growth >= growth - 1e-12, "the photo shrinks at \(t) s")
                if t <= visit.standing { #expect(photo.lift >= lift - 1e-12, "the card sinks while it lifts at \(t) s") }
                if t >= visit.growing { #expect(photo.lift <= lift + 1e-12, "the card rises while it grows on at \(t) s") }
                growth = photo.growth
                lift = photo.lift
            }
            let full = try #require(flight.frame(at: visit.full).photo)
            #expect(full.growth == 1 && full.lift == 0)
            #expect(try #require(flight.frame(at: visit.shrink + 0.4).photo).lift == 0)
        }
    }

    @Test("Each bloom's photo covers Apple's logo only while the map is dark, measured on the photo's frame (M5)")
    func bloomsKeepTheLogo() {
        for bloom in Self.blooms {
            let flight = Self.film(30, bloom: bloom)
            let frames = Self.frames(flight)
            for (width, height) in [(390.0, 844.0), (375.0, 667.0), (440.0, 956.0)] {
                let middle = (x: width / 2, y: height / 2)
                // The logo band: 34 points of safe area and Apple's logo and legal link over it; the photo's shadow 6.
                let band = height - 34 - 28 - 6
                var covered = 0
                for (t, frame) in frames {
                    guard let photo = frame.photo else { continue }
                    let rect = FilmPhoto.frame(growth: photo.growth, lift: photo.lift,
                                               stage: FilmPhotoStage(origin: middle, side: 34, width: width, height: height))
                    #expect(rect.y >= -1e-9 || frame.mapDim >= 0.999, "the photo leaves the top while the map shows, \(bloom), \(t) s")
                    if rect.y + rect.height >= band {
                        covered += 1
                        #expect(frame.mapDim >= 0.999, "map shows under the photo at the logo, \(bloom), \(width) pt, \(t) s")
                    }
                    if photo.growth >= TripFlight.growthAtLogo { #expect(frame.mapDim >= 0.999, "\(bloom) at \(t) s") }
                }
                #expect(covered > 3 * 60 * 4)
            }
        }
    }

    @Test("The small card, a quarter of the screen wide, stands above its place, below the pause button, just above the marker")
    func cardStandsAboveItsPlace() {
        for (width, height) in [(390.0, 844.0), (375.0, 667.0), (440.0, 956.0)] {
            let middle = (x: width / 2, y: height / 2)
            let stage = FilmPhotoStage(origin: middle, side: 34, width: width, height: height)
            let card = FilmPhoto.frame(growth: PhotoBloom.cardGrowth, lift: 1, stage: stage)
            #expect(abs(card.y + card.height - (middle.y - 17 - FilmPhoto.liftGap)) < 1e-9)
            #expect(card.y > 100, "the card reaches the buttons at \(width) pt")
            #expect(abs(card.width / width - 0.25) < 0.02, "not a quarter of the screen's width at \(width) pt")
            // Unlifted at the whole screen: the screen.
            let full = FilmPhoto.frame(growth: 1, lift: 0, stage: stage)
            #expect(full == PhotoPair.Rect(x: 0, y: 0, width: width, height: height))
        }
    }

    @Test("The name shows only once the photo has grown big, in every bloom")
    func captionWaitsForTheBigPhoto() throws {
        for bloom in Self.blooms {
            let flight = Self.film(30, bloom: bloom)
            for (t, frame) in Self.frames(flight) {
                // More than a trace of it (Build 58's name starts at half growth, nearly unseen).
                guard let photo = frame.photo, photo.caption > 0.1 else { continue }
                #expect(photo.growth > 0.75 || t >= flight.visits[photo.stop].shrink, "\(bloom): the name over a small photo at \(t) s")
            }
            for visit in flight.visits {
                #expect(try #require(flight.frame(at: visit.full + 0.3).photo).caption > 0.9)
            }
        }
    }

    @Test("In two beats the dot stays under the card until the map is dark; else it goes as the photo opens")
    func dotStaysUnderTheCard() {
        for bloom in Self.blooms {
            let flight = Self.film(30, bloom: bloom)
            for (index, visit) in flight.visits.enumerated() {
                let lifted = flight.frame(at: (visit.standing + visit.growing) / 2).markers[index]
                if bloom == .twoBeats {
                    #expect(lifted == FilmMarker(kind: .dot, opacity: 1))
                    #expect(flight.frame(at: visit.dark).markers[index].opacity == 0)
                } else {
                    #expect(flight.frame(at: visit.open).markers[index].opacity == 0)
                }
            }
        }
    }

    @Test("Each bloom keeps the film's rules: the camera jumps only in the dark, the map shows again on a still camera")
    func bloomsKeepTheFilm() {
        for bloom in Self.blooms.dropFirst() {
            for km in [2.0, 30, 300] {
                let flight = Self.film(km, bloom: bloom)
                let frames = Self.frames(flight)
                for (a, b) in zip(frames, frames.dropFirst()) where Self.mapShows(a.frame) && Self.mapShows(b.frame) {
                    let view = b.frame.camera.distance * FilmLens.extentPerDistance
                    #expect(GeoMath.distance(a.frame.camera.center, b.frame.camera.center) < 0.05 * view, "\(bloom) jumps at \(b.t) s")
                }
                #expect(flight.reveals == [0] + flight.visits.map(\.shrink))
                for reveal in flight.reveals {
                    #expect(flight.camera(at: reveal - 0.5) == flight.camera(at: reveal - 0.001))
                }
                // The hidden map visits the next flight only while the photo darkens it.
                for (visit, preload) in zip(flight.visits, flight.preloads.dropFirst()) {
                    #expect(preload.start == visit.dark && preload.reveal == visit.shrink)
                    #expect(visit.shrink - visit.dark > 4, "too little time to draw the next flight, \(bloom)")
                }
            }
        }
    }

    @Test("Two beats make the film 1.85 s longer a stop, 1.0 s 0.4 s and 1.6 s 1.0 s; the calm version fades as before")
    func bloomsLengthenTheFilm() {
        let old = Self.film(30, edition: .journey)
        for (bloom, more) in [(PhotoBloom.grows(seconds: 1.0), 0.4), (.grows(seconds: 1.6), 1.0), (.twoBeats, 1.85)] {
            let flight = Self.film(30, bloom: bloom)
            #expect(abs(flight.duration - old.duration - 3 * more) < 1e-6, "\(bloom)")
            let calm = TripFlight(stops: Self.stops(30, count: 3), home: Self.home, calm: true, bloom: bloom, edition: .journey)
            let calmOld = TripFlight(stops: Self.stops(30, count: 3), home: Self.home, calm: true, edition: .journey)
            #expect(calm.visits == calmOld.visits && calm.duration == calmOld.duration)
        }
    }
}
