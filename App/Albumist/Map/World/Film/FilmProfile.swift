import Foundation
import AlbumistCore
import AlbumistMap

/// Directorial configuration specific to `FilmEdition.journey`, kept separate from Build 73's frozen `.today` path (`A9`).
struct FilmJourneyProfile: Hashable, Sendable {
    var mapLook: FilmMapLook = .satellite
    var bloom: PhotoBloom = .build58
    var pairs: [Int: PhotoPair] = [:]
    var seconds: [Int: AssetID] = [:]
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
    var vias: [[GeoCoordinate]] = []
    var mostPhotos: Int?
    var directed = false

    static func directed(from journey: FilmJourney, geometry: TripGeometry, map: FilmMapLook) -> FilmJourneyProfile {
        let direction = journey.direction
        return FilmJourneyProfile(
            mapLook: map,
            bloom: FilmDirection.bloom,
            pairs: journey.pairs,
            seconds: journey.seconds,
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
            mostPhotos: direction.mostPhotos,
            directed: true
        )
    }
}

/// Type-safe boundary between Build 73's standard film (`.today`) and the directed journey film (`.journey`).
/// Ensures `.today` (and Reduce Motion) never inherits any `.journey` experiment or directorial option (`E30-42`, `A9`).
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

    func makeFlight(stops: [TripFlight.Stop], home: GeoCoordinate?, lens: FilmLens, calm: Bool, titles: Double?,
                    postcardLengths: [Int: Int], accessibilityText: Bool) -> TripFlight {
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
                edition: .journey
            )
        }
    }
}
