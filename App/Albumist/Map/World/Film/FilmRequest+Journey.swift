import Foundation
import AlbumistCore
import AlbumistMap

extension FilmRequest {
    /// The new film of `trip` (E30-42, behind Fuchs' hidden switch, `FilmSwitchStore`): the film review's combined film of
    /// 4.12.2026 („Gesamtfilm“, as the Mac proof's `testGesamtfilm` plays it) from the trip's own data (`FilmJourney`,
    /// `FilmDirection`): which places land, which the camera passes with a postcard and which lie only on the line, the
    /// high point only with a clear lead, two photos only where both are good, each personal line only where it is true.
    /// `photos` with each photo's look (`WorldMapData.lookedPhotos`), only in the iPhone's memory; `map` the map it plays
    /// on. It plays through the same gate as every film (`free`, `FilmStart`).
    init(journey trip: MapTrip, photos: TripPhotos, map: FilmMapLook, free: FreeFilm?) {
        let journey = FilmJourney(geometry: trip.geometry, photos: photos, choices: FilmPictures.choices)
        let direction = journey.direction, stations = journey.stations
        self.free = free
        tripID = trip.id
        title = trip.title
        when = WorldMapText.when(trip.geometry)
        facts = FilmFacts(trip: trip, places: direction.placeCount, busiestDay: direction.busiestDay)
        stops = TripFlight.stops(of: stations, geometry: trip.geometry)
        home = trip.home?.coordinate
        captions = FilmTexts.captions(trip, stations: stations)
        days = stations.map { $0.dayNumber(in: trip.geometry) }
        self.photos = journey.best
        pairs = journey.pairs
        seconds = journey.seconds
        edition = .journey
        mapLook = map
        // The combined film's look, the same for every trip (`FilmDirection.bloom` and the others).
        bloom = FilmDirection.bloom
        opening = FilmDirection.opening
        ending = FilmDirection.ending
        beginning = FilmDirection.beginning
        legLines = true
        lineTones = true
        lineupPhotos = true
        ride = true
        combined = true
        // What the trip itself says.
        passing = direction.passing
        highlight = direction.highlight
        busiestStop = direction.busiestStop
        mostPhotos = direction.mostPhotos
        directed = true
        vias = journey.vias(geometry: trip.geometry)
    }
}
