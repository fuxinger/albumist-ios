import Foundation
import AlbumistCore
import AlbumistMap

extension FilmRequest {
    /// The new film of `trip` (`E30-42`, `E30-94`), assembled into a single `FilmProfile.journey` value (`A9`).
    init(journey trip: MapTrip, photos: TripPhotos, map: FilmMapLook, free: FreeFilm?, homes: [GeoCoordinate]?,
         book: TravelBookSource? = nil) {
        let journey = FilmJourney(geometry: trip.geometry, photos: photos, choices: FilmPictures.choices)
        let direction = journey.direction, stations = journey.stations
        self.init(
            tripID: trip.id,
            title: trip.title,
            when: WorldMapText.when(trip.geometry),
            facts: FilmFacts(trip: trip, places: direction.placeCount, busiestDay: direction.busiestDay),
            stops: TripFlight.stops(of: stations, geometry: trip.geometry, leadCoordinates: journey.leadCoordinates,
                                   sights: journey.sights),
            home: trip.home?.coordinate,
            captions: FilmTexts.captions(trip, stations: stations),
            days: stations.map { $0.dayNumber(in: trip.geometry) },
            photos: journey.best,
            free: free,
            profile: .journey(FilmJourneyProfile.directed(from: journey, geometry: trip.geometry, map: map, photos: photos))
        )
        self.homes = homes
        self.book = book
        sound = FilmSoundSource(journey: journey, stops: stops, photos: photos)
    }
}
