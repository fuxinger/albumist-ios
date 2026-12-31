import Foundation
import AlbumistCore

/// What the film's sound needs to know of the trip: what each stop's photos show, and which videos and Live Photos were taken there. Made on
/// the iPhone when a film starts, never stored and never sent.
public struct FilmSoundTrip: Hashable, Sendable {
    public struct Stop: Hashable, Sendable {
        public var scene: FilmSoundScene
        /// The photos the film shows there, best first.
        public var shown: [AssetID]
        /// Videos and Live Photos from there, the likeliest first; how long each is the photo library tells later.
        public var recordings: [FilmOwnSound.Candidate]
    }

    public var stops: [Stop]

    /// So many of a stop's recordings are looked up at most: a long stay has hundreds of Live Photos.
    static let mostLookedUp = 24

    public init(stops: [Stop]) { self.stops = stops }

    /// A trip nobody took, of which only the places are known.
    public init(places: [TripFlight.Stop]) {
        stops = places.map {
            Stop(scene: FilmSoundScene(coordinate: $0.coordinate, altitude: $0.height == 0 ? nil : $0.height, taken: nil, looks: []), shown: [],
                 recordings: [])
        }
    }

    public init(journey: FilmJourney, stops: [TripFlight.Stop], photos: TripPhotos) {
        let taken = photos.taken(ofStations: journey.stations.map(\.placeIndices))
        self.stops = stops.enumerated().map { index, stop in
            let shown = journey.best.indices.contains(index) ? journey.best[index] : [], there = taken.indices.contains(index) ? taken[index] : []
            let date = shown.lazy.compactMap { photos.looks[$0]?.taken }.first
            // Each photo once: one beach photo the film shows counted twice, and a town sounded like the sea (Z822).
            let isShown = Set(shown)
            let scene = FilmSoundScene(coordinate: stop.coordinate, altitude: stop.height == 0 ? nil : stop.height, taken: date,
                                       looks: (shown + there.prefix(400).filter { !isShown.contains($0) }).map { photos.looks[$0] })
            let moving = Set(there + shown).filter { photos.looks[$0]?.moves == true }
            let found = moving.map {
                FilmOwnSound.Candidate(id: $0, coordinate: photos.locations[$0], taken: photos.looks[$0]?.taken, seconds: 3, isLivePhoto: false)
            }
            let near = FilmOwnSound.order(found, at: stop.landing, taken: date, shown: shown, most: Self.mostLookedUp)
            let byID = Dictionary(found.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            return Stop(scene: scene, shown: shown, recordings: near.compactMap { byID[$0] })
        }
    }

    /// What the photos of each of the album's pages call to mind, in the order the pages are seen: the first right one, the back of its leaf,
    /// and so on; nil where nobody knows where they were taken.
    public static func scenes(of pages: TravelBookPages, trips: [TravelBookTrip]) -> [FilmSoundScene?] {
        let byID = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        func scene(_ page: TravelBookPage) -> FilmSoundScene? {
            guard let trip = byID[page.trip] else { return nil }
            let photos = page.prints.map(\.photo)
            guard let place = photos.lazy.compactMap({ trip.places[$0] }).first else { return nil }
            return FilmSoundScene(coordinate: place, taken: photos.lazy.compactMap { trip.looks[$0]?.taken }.first, looks: photos.map { trip.looks[$0] })
        }
        return pages.right.indices.flatMap { index in [scene(pages.right[index]), pages.left.indices.contains(index) ? scene(pages.left[index]) : nil] }
    }
}
