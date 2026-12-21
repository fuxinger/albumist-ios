import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

struct FilmSprintBMapTests {
    private static let tuscanyTenStops: [TripFlight.Stop] = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4678, longitude: 11.0432)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4690, longitude: 11.2870)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.2345, longitude: 11.5610)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.4891)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0580, longitude: 11.6040)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0768, longitude: 11.6789)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0640, longitude: 11.7230)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0922, longitude: 11.7812)),
    ]

    @Test
    func solarPositionMatchesAstronomicalBenchmarksAndInterpolatesTimeline() {
        let florence = GeoCoordinate(latitude: 43.7696, longitude: 11.2558)
        let siena = GeoCoordinate(latitude: 43.3188, longitude: 11.3308)
        let lisbon = GeoCoordinate(latitude: 38.7110, longitude: -9.1360)

        let noon = FilmSolar.position(at: florence, taken: Date(timeIntervalSince1970: 1_757_934_600))
        #expect(noon.elevation > 47 && noon.elevation < 51)
        #expect(abs(noon.azimuth - 180) < 3)
        #expect(noon.phase == .daylight)
        #expect(noon.warmth < 0.05)

        let golden = FilmSolar.position(at: siena, taken: Date(timeIntervalSince1970: 1_757_956_200))
        #expect(golden.elevation > 0.5 && golden.elevation < 5.0)
        #expect(abs(golden.azimuth - 272) < 5)
        #expect(golden.phase == .goldenHour)
        // Ada v3's warmth is full from 6° on; at this sample (about 2°) it is about 0.65.
        #expect(golden.warmth > 0.6, "\(golden.warmth)")

        let blue = FilmSolar.position(at: lisbon, taken: Date(timeIntervalSince1970: 1_558_210_200))
        #expect(blue.elevation < -2 && blue.elevation > -8)
        #expect(blue.phase == .blueHour)
        #expect(blue.twilight > 0.4)

        let timeline = FilmSolarTimeline(anchors: [
            FilmSolar.Anchor(coordinate: florence, taken: Date(timeIntervalSince1970: 1_757_934_600)),
            FilmSolar.Anchor(coordinate: siena, taken: nil),
            FilmSolar.Anchor(coordinate: siena, taken: Date(timeIntervalSince1970: 1_757_956_200)),
        ])
        #expect(timeline.hasRealTimestamps)
        #expect(timeline.stops[1].elevation > golden.elevation)
        #expect(timeline.stops[1].elevation < noon.elevation)
    }

    @Test
    func coldOpenPhotoDecouplesFromFirstLandingAndPreservesPairs() {
        let a0 = AssetID("florence-primary")
        let a1 = AssetID("florence-pair-second")
        let a2 = AssetID("florence-cold-open")
        let v0 = AssetID("lucca-via-hero")
        let b0 = AssetID("siena-primary")

        let good = PhotoPair.Look(taken: nil, keywords: ["city"], aspect: 1.5, favorite: false, beauty: 0.45)
        let weak = PhotoPair.Look(taken: nil, keywords: ["blur"], aspect: 1.5, favorite: false, beauty: -0.35)

        let chosenFromStop0 = FilmJourney.chooseColdOpenPhoto(
            stops: [0, 2],
            seconds: [0: 1],
            shown: [[a0, a1, a2], [v0], [b0]],
            looks: [[good, good, good], [good], [good]]
        )
        #expect(chosenFromStop0 == a2)

        let chosenFromVia = FilmJourney.chooseColdOpenPhoto(
            stops: [0, 2],
            seconds: [0: 1],
            shown: [[a0, a1, a2], [v0], [b0]],
            looks: [[good, good, weak], [good], [good]]
        )
        #expect(chosenFromVia == v0)

        let noneLeft = FilmJourney.chooseColdOpenPhoto(
            stops: [0],
            seconds: [:],
            shown: [[a0]],
            looks: [[good]]
        )
        #expect(noneLeft == nil)
    }

    @Test
    func highlightStopDivesTo1450mAt52DegreesAndOrbits18DegreesAfterPostcard() {
        let vias: [[GeoCoordinate]] = [
            [
                GeoCoordinate(latitude: 43.8800, longitude: 11.1000),
                GeoCoordinate(latitude: 43.8429, longitude: 10.5027),
                GeoCoordinate(latitude: 43.7228, longitude: 10.4017),
                GeoCoordinate(latitude: 43.5500, longitude: 10.8500),
            ],
            [], [], [], [], [], [], [],
            [GeoCoordinate(latitude: 43.2750, longitude: 11.9850)],
        ]
        let postcardLengths = [2: 27, 4: 14, 6: 25, 8: 19]
        let flight = TripFlight(
            stops: Self.tuscanyTenStops,
            home: nil,
            lens: .phone,
            calm: false,
            bloom: .tightBeats,
            pairs: [:],
            opening: .signature,
            ending: .lightRun,
            titles: nil,
            legLines: true,
            highlight: 3,
            lineupPhotos: true,
            wholeFirst: nil,
            ride: true,
            passing: [2, 4, 6, 8],
            postcardLengths: postcardLengths,
            combined: true,
            longerCaptions: false,
            beginning: .photoAndRide,
            vias: vias,
            edition: .journey
        )

        let sienaVisit = flight.visits[3]
        let arrivalCam = flight.camera(at: sienaVisit.arrival)
        #expect(abs(arrivalCam.distance - TripFlight.highlightLandingDistance) < 25)
        #expect(abs(arrivalCam.pitch - TripFlight.highlightLandingPitch) < 1.5)

        let fullCam = flight.camera(at: sienaVisit.full)
        let swept = abs(FilmCamera.turn(from: arrivalCam.heading, to: fullCam.heading))
        #expect(swept > 12.0)

        let regularCam = flight.camera(at: flight.visits[1].arrival)
        #expect(regularCam.distance > 1_900)
        #expect(regularCam.pitch < 36)

        var t = flight.start
        var outside = 0
        while t <= flight.duration {
            let frame = flight.frame(at: t)
            #expect(frame.camera.pitch <= FilmLens.maximumPitch(at: frame.camera.distance) + 1e-6)
            if let card = frame.postcard {
                let projected = flight.lens.project(flight.stops[card.stop].coordinate, camera: frame.camera)
                #expect(projected != nil)
                if let projected {
                    // Z317 (19.12.2026, known): on this trip a side place's postcard still shows for about half a second
                    // after its place left the screen's edge; counted here until the camera keeps it in view.
                    let inside = projected.x >= -20 && projected.x <= flight.lens.width + 20
                        && projected.y >= -20 && projected.y <= flight.lens.height + 20
                    if !inside { outside += 1 }
                }
            }
            t += 1.0 / 30
        }
        // Z317: 22 frames (about 0.7 s at 30 frames a second) on 19.12.2026; more is a new fault.
        #expect(outside <= 22, "\(outside) frames with a postcard whose place is off the screen")
        withKnownIssue("Z317: a side place's postcard shows briefly after its place left the screen") {
            #expect(outside == 0, "\(outside) frames")
        }

        #expect(flight.duration > 78 && flight.duration < 135)
    }

    @Test
    func editorialFinaleSelectsChronologicalPrintsAndCullsClusteredStems() {
        let smallScreen = FilmLens(width: 375, height: 667)
        let flight = TripFlight(
            stops: Self.tuscanyTenStops,
            home: nil,
            lens: smallScreen,
            calm: false,
            bloom: .tightBeats,
            pairs: [:],
            opening: .signature,
            ending: .lightRun,
            titles: 430,
            legLines: true,
            highlight: 3,
            lineupPhotos: true,
            wholeFirst: nil,
            ride: true,
            passing: [2, 4, 6, 8],
            postcardLengths: [:],
            combined: true,
            longerCaptions: false,
            beginning: .photoAndRide,
            vias: [],
            edition: .journey
        )

        let editorial = flight.editorialFinale
        #expect(editorial.keepsMapVisible)
        #expect(editorial.selectedStops.count == FilmEditorialFinale.maxPrints)
        #expect(editorial.selectedStops == editorial.selectedStops.sorted())
        #expect(editorial.selectedStops.first == 0)
        #expect(editorial.selectedStops.last == 9)
        #expect(editorial.selectedStops.contains(3))
        for stop in editorial.selectedStops {
            #expect(!flight.passing.contains(stop))
        }

        for (index, slot) in editorial.prints.enumerated() {
            #expect(slot.width < slot.height)
            #expect(slot.x - slot.width / 2 >= FilmEditorialFinale.margin - 1e-6)
            #expect(slot.x + slot.width / 2 <= smallScreen.width - FilmEditorialFinale.margin + 1e-6)
            if index > 0 {
                let previous = editorial.prints[index - 1]
                #expect(slot.x - slot.width / 2 >= previous.x + previous.width / 2 + FilmEditorialFinale.gap - 1e-6)
            }
        }

        let endCam = flight.camera(at: flight.duration)
        let stemList = Array(editorial.mapStemStops)
        #expect(stemList.count <= FilmEditorialFinale.maxMapStems)
        for i in stemList.indices {
            for j in stemList.indices where j > i {
                if let p1 = smallScreen.project(flight.stops[stemList[i]].coordinate, camera: endCam),
                   let p2 = smallScreen.project(flight.stops[stemList[j]].coordinate, camera: endCam) {
                    #expect(hypot(p1.x - p2.x, p1.y - p2.y) >= FilmEditorialFinale.minStemSeparation - 1e-6)
                }
            }
        }
    }
}
