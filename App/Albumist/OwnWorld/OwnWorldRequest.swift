#if ALBUMIST_OWNER
import Foundation
import UIKit
import AlbumistCore
import AlbumistMap

extension FilmRequest {
    /// The invented trip to Bora Bora (`OwnWorldSample`) as today's film, with all that a real trip's has (`FilmRequest.init(journey:)`).
    /// `photos`: per stop, the best first. A stop without one shows its map; without any the film has no album.
    static func ownSample(_ photos: [[UIImage]]) -> FilmRequest {
        let places = OwnWorldSample.places, direction = OwnWorldSample.direction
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
        var request = FilmRequest(
            tripID: tripID, title: OwnWorldSample.title, when: OwnWorldSample.when, facts: OwnWorldSample.facts, stops: OwnWorldSample.stops, home: nil,
            captions: places.map { FilmPlayer.Caption(place: $0.name, detail: "Tag \($0.day)") }, days: places.map { $0.day - 1 },
            photos: places.map { _ in [] }, free: nil, profile: .journey(profile)
        )
        request.given = first
        request.givenMontage = Dictionary(uniqueKeysWithValues: photos.enumerated().compactMap { stop, all in
            all.count > 1 ? (stop, Array(all.dropFirst())) : nil
        })
        // Nobody lives there: the roads between the places are asked for like any trip's.
        request.homes = []
        request.sound = FilmSoundSource(trip: FilmSoundTrip(stops: places.map {
            .init(scene: FilmSoundScene(coordinate: $0.stop.coordinate, altitude: $0.stop.height), shown: [], recordings: [])
        }))
        if first.contains(where: { $0 != nil }) { request.book = TravelBookSource(sample: album(photos)) }
        return request
    }

    static let tripID = AlbumistID("own-world-sample")

    /// The album that opens and closes the film, with the same photos.
    private static func album(_ photos: [[UIImage]]) -> TravelBookRequest {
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
        let trip = TravelBookTrip(id: tripID, title: OwnWorldSample.title, start: start, end: start.addingTimeInterval(4 * 86_400), photos: ids, looks: looks)
        return TravelBookRequest(trip: trip, others: [], when: OwnWorldSample.when, place: OwnWorldSample.stops.first?.coordinate,
                                 given: .init(photos: pictures, stops: photos.indices.map { AssetID("own-world-\($0)-0") }))
    }
}
#endif
