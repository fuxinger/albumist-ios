#if ALBUMIST_OWNER
import Foundation
import UIKit
import AlbumistCore
import AlbumistMap

extension FilmRequest {
    /// An invented trip (`OwnWorldTrip`) as today's film, with all that a real trip's has (`FilmRequest.init(journey:)`).
    /// `photos`: per stop, the best first. A stop without one shows its map; without any the film has no album. `page`: the closing album's
    /// double page as the landscape has it from above (`OwnWorldFiles.page`).
    static func ownSample(_ trip: OwnWorldTrip, title: String, photos: [[UIImage]], page: TravelBookRequest.OwnPage? = nil) -> FilmRequest {
        let places = trip.places, stops = trip.stops, direction = trip.direction
        let first = places.indices.map { photos.indices.contains($0) ? photos[$0].first : nil }
        var profile = FilmJourneyProfile()
        profile.bloom = FilmDirection.bloom
        profile.opening = FilmDirection.opening
        profile.ending = FilmDirection.ending
        profile.legLines = true
        profile.highlight = direction.highlight
        profile.lineTones = true
        profile.lineupPhotos = true
        profile.ride = true
        profile.passing = direction.passing
        profile.combined = true
        profile.busiestStop = direction.busiestStop
        profile.beginning = FilmDirection.beginning
        profile.mostPhotos = direction.mostPhotos
        profile.directed = true
        // What a road passes is no place of the trip.
        (profile.vias, profile.places) = (trip.vias, trip.vias.map { _ in [] })
        var request = FilmRequest(
            tripID: tripID, title: title, when: trip.when, facts: trip.facts, stops: trip.stops, home: nil,
            captions: places.indices.map { FilmPlayer.Caption(place: places[$0].name, detail: "Tag \($0 + 1)") }, days: Array(places.indices),
            photos: places.map { _ in [] }, free: nil, profile: .journey(profile)
        )
        request.given = first
        request.givenMontage = Dictionary(uniqueKeysWithValues: photos.enumerated().compactMap { stop, all in
            all.count > 1 ? (stop, Array(all.dropFirst())) : nil
        })
        // Nobody lives there: where the landscape brings no roads they are asked for like any trip's.
        request.homes = []
        request.ownRoads = trip.roads
        request.sound = FilmSoundSource(trip: FilmSoundTrip(places: stops))
        if first.contains(where: { $0 != nil }) {
            var album = album(trip, title: title, photos: photos)
            album.ownPage = page
            request.book = TravelBookSource(sample: album)
        }
        return request
    }

    static let tripID = AlbumistID("own-world-sample")

    /// The album that opens and closes the film, with the same photos.
    private static func album(_ sample: OwnWorldTrip, title: String, photos: [[UIImage]]) -> TravelBookRequest {
        let start = Calendar.current.date(from: DateComponents(year: 2026, month: 5, day: 4, hour: 10)) ?? .now
        var pictures: [AssetID: UIImage] = [:], looks: [AssetID: PhotoPair.Look] = [:], ids: [AssetID] = []
        for (stop, all) in photos.enumerated() {
            for (index, picture) in all.enumerated() {
                let id = AssetID("own-world-\(stop)-\(index)")
                ids.append(id)
                pictures[id] = picture
                looks[id] = PhotoPair.Look(taken: start.addingTimeInterval(Double(stop) * 86_400 + Double(index) * 5_400), keywords: [],
                                           aspect: Double(picture.size.width / max(picture.size.height, 1)), beauty: 0.5)
            }
        }
        let trip = TravelBookTrip(id: tripID, title: title, start: start, end: start.addingTimeInterval(Double(sample.places.count) * 86_400),
                                  photos: ids, looks: looks)
        return TravelBookRequest(trip: trip, others: [], when: sample.when, place: sample.stops.first?.coordinate,
                                 given: .init(photos: pictures, stops: photos.indices.map { AssetID("own-world-\($0)-0") }))
    }
}
#endif
