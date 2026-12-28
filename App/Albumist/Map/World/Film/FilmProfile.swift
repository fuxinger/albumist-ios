import Foundation
import AlbumistCore
import AlbumistMap

/// Directorial configuration specific to `FilmEdition.journey`, kept separate from Build 73's frozen `.today` path (`A9`).
struct FilmJourneyProfile: Hashable, Sendable {
    var mapLook: FilmMapLook = .satellite
    var bloom: PhotoBloom = .build58
    var pairs: [Int: PhotoPair] = [:]
    var seconds: [Int: AssetID] = [:]
    var coldOpenPhoto: AssetID? = nil
    var coldOpenPhotos: [AssetID] = []
    var fanPhotos: [[AssetID]] = []
    var finalePhotos: [Int: AssetID] = [:]
    var solarAnchors: [FilmSolar.Anchor] = []
    var opening: FilmOpening = .titleCard
    var ending: FilmEnding = .closingTitles
    var legLines = false
    var highlight: Int?
    var lineTones = false
    var lineupPhotos = false
    var wholeFirst: Int?
    var ride = false
    var passing: Set<Int> = []
    var combined = false
    var busiestStop: Int?
    var beginning: FilmBeginning = .photoAndRide
    /// The points the line runs through between two stops, and the trip's places it passes there: only these count and get a dot (nil:
    /// `vias` are these).
    var vias: [[GeoCoordinate]] = []
    var places: [[GeoCoordinate]]?
    /// Where photos were taken on the way of each leg (`FilmJourney.seenOnTheWay`): Apple's map is asked through these, never through
    /// `vias`, the points of the smooth line (Z470).
    var seen: [[GeoCoordinate]] = []
    var mostPhotos: Int?
    var directed = false

    static func directed(
        from journey: FilmJourney,
        geometry: TripGeometry,
        map: FilmMapLook,
        photos: TripPhotos? = nil
    ) -> FilmJourneyProfile {
        let direction = journey.direction
        var made = FilmJourneyProfile(
            mapLook: map,
            bloom: FilmDirection.bloom,
            pairs: journey.pairs,
            seconds: journey.seconds,
            coldOpenPhoto: journey.coldOpenPhoto,
            coldOpenPhotos: journey.coldOpenPhotos,
            fanPhotos: journey.fanPhotos,
            finalePhotos: journey.finalePhotos,
            solarAnchors: journey.solarAnchors(geometry: geometry),
            opening: FilmDirection.opening,
            ending: FilmDirection.ending,
            legLines: true,
            highlight: direction.highlight,
            lineTones: true,
            lineupPhotos: true,
            wholeFirst: nil,
            ride: true,
            passing: direction.passing,
            combined: true,
            busiestStop: direction.busiestStop,
            beginning: FilmDirection.beginning,
            vias: journey.vias(geometry: geometry),
            places: journey.vias(geometry: geometry),
            seen: journey.vias(geometry: geometry),
            mostPhotos: direction.mostPhotos,
            directed: true
        )
        if let photos, !photos.locations.isEmpty {
            made.vias = journey.routeWaypoints(geometry: geometry, photos: photos)
            made.seen = journey.seenOnTheWay(geometry: geometry, photos: photos)
        }
        return made
    }

    /// Where the film of `stops` lands (`FilmProfile.makeFlight` works out the same): between these points it asks for the roads.
    func landings(_ stops: [TripFlight.Stop]) -> FilmLandings {
        FilmLandings(stops, passing: passing, highlight: highlight, pairs: pairs, wholeFirst: wholeFirst, combined: combined)
    }
}

enum FilmProfile: Hashable, Sendable {
    case today
    case journey(FilmJourneyProfile)

    var edition: FilmEdition {
        switch self {
        case .today: .today
        case .journey: .journey
        }
    }

    var journeyPlan: FilmJourneyProfile? {
        if case .journey(let plan) = self { return plan }
        return nil
    }

    func resolved(reduceMotion: Bool) -> FilmProfile {
        reduceMotion ? .today : self
    }

    /// The same film between two albums (A185): one opens it, one closes it.
    func withAlbum() -> FilmProfile {
        guard case .journey(var plan) = self else { return self }
        (plan.opening, plan.ending) = (.album, .album)
        return .journey(plan)
    }

    func makeFlight(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, calm: Bool, titles: Double?,
                    postcardLengths: [Int: Int], accessibilityText: Bool, roads: [[GeoCoordinate]] = []) -> TripFlight {
        switch self {
        case .today:
            return TripFlight(stops: stops, home: home, lens: lens, calm: calm, edition: .today)
        case .journey(let plan):
            return TripFlight(
                stops: stops,
                home: home,
                lens: lens,
                calm: calm,
                bloom: plan.bloom,
                pairs: plan.pairs,
                opening: plan.opening,
                ending: plan.ending,
                titles: titles,
                legLines: plan.legLines,
                highlight: plan.highlight,
                lineupPhotos: plan.lineupPhotos,
                wholeFirst: plan.wholeFirst,
                ride: plan.ride,
                passing: plan.passing,
                postcardLengths: postcardLengths,
                combined: plan.combined,
                longerCaptions: plan.combined && accessibilityText,
                beginning: plan.beginning,
                vias: plan.vias,
                places: plan.places,
                roads: roads,
                edition: .journey
            )
        }
    }
}
