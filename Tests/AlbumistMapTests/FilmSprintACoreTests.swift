import Foundation
import Testing
import AlbumistCore
@testable import AlbumistMap

struct FilmSprintACoreTests {
    private static let tuscanyStops: [TripFlight.Stop] = [
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.7696, longitude: 11.2558)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.4678, longitude: 11.0432)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.3188, longitude: 11.3308)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.4891)),
        TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0922, longitude: 11.7812)),
    ]

    private static func makeFlight(
        stops: [TripFlight.Stop],
        vias: [[GeoCoordinate]] = [],
        edition: FilmEdition
    ) -> TripFlight {
        let isJourney = edition == .journey
        return TripFlight(
            stops: stops,
            home: nil,
            lens: .phone,
            calm: false,
            bloom: isJourney ? .tightBeats : .build58,
            pairs: [:],
            opening: isJourney ? .signature : .titleCard,
            ending: isJourney ? .lightRun : .closingTitles,
            titles: nil,
            legLines: isJourney,
            highlight: nil,
            lineupPhotos: isJourney,
            wholeFirst: nil,
            ride: isJourney,
            passing: [],
            postcardLengths: [:],
            combined: isJourney,
            longerCaptions: false,
            beginning: .photoAndRide,
            vias: vias,
            edition: edition
        )
    }

    private static func riseFlight(in flight: TripFlight) -> FilmFlight? {
        for timed in flight.shots {
            if case .flight(let segment) = timed.shot, segment.role == .rise {
                return segment
            }
        }
        return nil
    }

    // MARK: - A4 (.rise Preload & .today Parity)

    @Test
    func todayRisePreloadKeepsExactMainOrderAndStep() throws {
        let today = Self.makeFlight(stops: Self.tuscanyStops, edition: .today)
        let rise = try #require(Self.riseFlight(in: today))
        let window = try #require(today.preloads.last)

        let defaultViews = TripFlight.preloadViews(rise)
        #expect(window.views == defaultViews)
        #expect(window.views.count <= TripFlight.preloadMostViews)

        let startCamera = rise.camera(at: rise.start)
        let endCamera = rise.camera(at: rise.end)
        #expect(window.views.first == startCamera)
        #expect(window.views.last == startCamera)
        #expect(window.views.count >= 3)
        #expect(window.views[1] == endCamera)
    }

    @Test
    func journeyRisePreloadDescendsMonotonicallyFromOverviewToReveal() throws {
        let journey = Self.makeFlight(stops: Self.tuscanyStops, edition: .journey)
        let rise = try #require(Self.riseFlight(in: journey))
        let window = try #require(journey.preloads.last)

        let startCamera = rise.camera(at: rise.start)
        let endCamera = rise.camera(at: rise.end)

        #expect(window.views.first == endCamera)
        #expect(window.views.last == startCamera)
        #expect(window.views.count <= TripFlight.risePreloadMostViews)
        #expect(window.views.count > TripFlight.preloadViews(rise, edition: .today).count - 1)

        // Strict monotone descent in altitude (`end -> intermediate heights -> 0`), hitting every raster octave.
        for (higher, lower) in zip(window.views, window.views.dropFirst()) {
            #expect(higher.distance > lower.distance)
            #expect(higher.distance / lower.distance <= 2.2)
        }

        // Non-rise legs in `.journey` keep the standard leg preload behavior.
        let firstLeg = try #require(journey.shots.compactMap { timed -> FilmFlight? in
            if case .flight(let segment) = timed.shot, segment.role == .leg { return segment }
            return nil
        }.first)
        let legViews = TripFlight.preloadViews(firstLeg, edition: .journey)
        #expect(legViews.count <= TripFlight.preloadMostViews)
        #expect(legViews.first == firstLeg.camera(at: firstLeg.start))
        #expect(legViews.last == firstLeg.camera(at: firstLeg.start))
    }

    @Test
    func journeyRisePreloadCapsContinentalRiseAtTwelveViews() throws {
        let continentalStops: [TripFlight.Stop] = [
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 37.9838, longitude: 23.7275)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 48.1351, longitude: 11.5820)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 59.3293, longitude: 18.0686)),
        ]
        let journey = Self.makeFlight(stops: continentalStops, edition: .journey)
        let rise = try #require(Self.riseFlight(in: journey))
        let window = try #require(journey.preloads.last)

        #expect(window.views.count <= TripFlight.risePreloadMostViews)
        #expect(window.views.first == rise.camera(at: rise.end))
        #expect(window.views.last == rise.camera(at: rise.start))
        for (higher, lower) in zip(window.views, window.views.dropFirst()) {
            #expect(higher.distance > lower.distance)
        }
    }

    // MARK: - A8b (Longest Contiguous Free Window in legLineStart)

    @Test
    func lateMarkerCrossingDoesNotDestroyEarlierFreeLegLineWindow() throws {
        let origin = GeoCoordinate(latitude: 43.0640, longitude: 11.7230)
        let target = GeoCoordinate(latitude: 43.0922, longitude: 11.7812)
        let stops = [TripFlight.Stop(coordinate: origin), TripFlight.Stop(coordinate: target)]
        let visits = [
            TripFlight.Visit(dot: 0, arrival: 4, open: 4.5, standing: 5, growing: 5.5, full: 6, shrink: 9.5,
                             closed: 10.0, dark: 5.8, light: 9.7, pair: nil, slide: 9.5, slid: 9.5, fall: 9.5, filling: nil),
            TripFlight.Visit(dot: 9.5, arrival: 19.9, open: 20.4, standing: 20.9, growing: 21.4, full: 21.9, shrink: 25.4,
                             closed: 25.9, dark: 21.7, light: 25.6, pair: nil, slide: 25.4, slid: 25.4, fall: 25.4, filling: nil),
        ]

        // Camera looking north (heading 0, pitch 33°, distance 16 km):
        // - When `center` is 5.6 km north of `origin`, `origin` projects right into `legLineBand` (`y ≈ 794 pt` on `.phone`).
        // - When `center` is 25 km north of `origin`, `origin` projects well below the screen (`y > 1200 pt`, free).
        // The lens's projection moved with v6 (5.6 km no longer reaches the band): the crossing camera is the first one,
        // from 1 km on, whose view puts `origin` into the band, so the windows below stay what they test.
        func camera(north meters: Double) -> FilmCamera {
            FilmCamera(center: GeoCoordinate(latitude: origin.latitude + meters / 111_195.0, longitude: origin.longitude),
                       distance: 16_000, pitch: 33, heading: 0)
        }
        let crossingMeters = try #require(stride(from: 1_000.0, through: 20_000, by: 100).first {
            TripFlight.legLineCrossed(leaving: 0, stops: stops, lens: .phone, camera: camera(north: $0))
        })
        let crossingCam = camera(north: crossingMeters)
        let clearCam = camera(north: 25_000)

        #expect(TripFlight.legLineCrossed(leaving: 0, stops: stops, lens: .phone, camera: crossingCam))
        #expect(!TripFlight.legLineCrossed(leaving: 0, stops: stops, lens: .phone, camera: clearCam))

        // Flight window is `[10.0, 17.5]` (`lead = 2.4`):
        // - `10.0 ..< 10.5`: departure crossing
        // - `10.5 ..< 15.1`: 4.6 s completely free window
        // - `15.1 ..< 15.8`: late U-turn re-crossing
        // - `15.8 ..< 17.5`: 1.7 s tail (shorter than `legLineShortest = 2.0 s`)
        let cameraAt: (Double) -> FilmCamera = { t in
            if t < 10.5 || (t >= 15.1 && t < 15.8) {
                return crossingCam
            }
            return clearCam
        }

        let window = try #require(
            TripFlight.legLineWindow(leaving: 0, stops: stops, visits: visits, lens: .phone, lead: 2.4, camera: cameraAt)
        )
        let start = try #require(
            TripFlight.legLineStart(leaving: 0, stops: stops, visits: visits, lens: .phone, lead: 2.4, camera: cameraAt)
        )

        #expect(start == window.lowerBound)
        #expect(abs(window.lowerBound - 10.5) < 0.05)
        #expect(abs(window.upperBound - 15.1) < 0.05)
        #expect(window.upperBound - window.lowerBound >= TripFlight.legLineShortest)

        // When two valid windows exist, the longer one wins; when none reaches `legLineShortest`, `nil` is returned.
        let longerSecondWindow: (Double) -> FilmCamera = { t in
            if t < 10.3 || (t >= 12.6 && t < 13.2) {
                return crossingCam
            }
            return clearCam
        }
        let second = try #require(
            TripFlight.legLineWindow(leaving: 0, stops: stops, visits: visits, lens: .phone, lead: 2.4, camera: longerSecondWindow)
        )
        #expect(abs(second.lowerBound - 13.2) < 0.05)
        #expect(abs(second.upperBound - 17.5) < 0.05)

        let fragmented: (Double) -> FilmCamera = { t in
            let local = (t - 10.0).truncatingRemainder(dividingBy: 1.8)
            return local < 0.2 ? crossingCam : clearCam
        }
        #expect(TripFlight.legLineStart(leaving: 0, stops: stops, visits: visits, lens: .phone, lead: 2.4, camera: fragmented) == nil)
    }

    @Test
    func cortonaUTurnViaLegShowsLineAndNeverCrossesVisitedMarker() throws {
        // Models the 9th leg of the 30-stop Tuscany trip: Montalcino -> Monticchiello -> (via Cortona) -> Montepulciano.
        let stops: [TripFlight.Stop] = [
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0583, longitude: 11.4891)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0640, longitude: 11.7230)),
            TripFlight.Stop(coordinate: GeoCoordinate(latitude: 43.0922, longitude: 11.7812)),
        ]
        let cortona = GeoCoordinate(latitude: 43.2750, longitude: 11.9850)
        let flight = Self.makeFlight(stops: stops, vias: [[], [cortona]], edition: .journey)

        #expect(flight.legLineStarts.count >= 2)
        let uturnStart = try #require(flight.legLineStarts[1])

        let departureEnd = flight.visits[1].closed
        let arrival = flight.visits[2].arrival
        #expect(uturnStart >= departureEnd)
        #expect(uturnStart < arrival)

        var peakOpacity = 0.0
        var t = departureEnd
        while t < arrival {
            if let line = flight.legLine(at: t), line.from == 1 {
                peakOpacity = max(peakOpacity, line.opacity)
                // While the flight line is visible on screen, no visited stop's round marker may lie in `legLineBand`.
                #expect(!TripFlight.legLineCrossed(leaving: 1, stops: flight.stops, lens: flight.lens, camera: flight.camera(at: t)))
            }
            t += 1.0 / 30
        }
        #expect(peakOpacity > 0.95)
    }
}
