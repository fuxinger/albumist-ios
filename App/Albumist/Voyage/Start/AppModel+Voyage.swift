#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine
import AlbumistMap

/// What the new start page asks of the app (A299). It only reads.
extension AppModel {
    /// The trips from the oldest to the newest: those today's start page shows (`StartPage.trips`).
    var voyageTrips: [AlbumProposal] {
        let open = startOpenIDs, complete = analysedOnce ? startCompleteTrips : []
        let trips = proposals.filter { $0.kind.area == .trips && (open.contains($0.id) || complete.contains($0.id)) }
        let byID = Dictionary(trips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return VoyageOrder.inTime(trips.map { ($0.id, days(of: $0)) }).compactMap { byID[$0] }
    }

    /// The photos a trip's page tries, best first.
    func voyagePhotos(of trip: AlbumProposal) -> [AssetID] {
        guard !previewHidden(for: trip) else { return [] }
        let facts = factsByID
        return VoyageOrder.tries(proposalCoverIDs(for: trip).filter { !$0.rawValue.isEmpty }.map { id in
            let photo = facts[id]?.asset
            return (id, photo.flatMap { $0.pixelHeight > 0 ? Double($0.pixelWidth) / Double($0.pixelHeight) : nil })
        })
    }

    /// Where the trips were, from the oldest to the newest, as today's globe on the start page has them (`StartGlobe`): the trip's own place, or
    /// the middle of its country as long as the map with the places is not made.
    func voyagePlaces(of trips: [AlbumProposal]) -> [GeoCoordinate] {
        let summary = travel.map?.summary
        let countries = Dictionary(travelCount.trips.map { ($0.id, $0.mainCountry) }, uniquingKeysWith: { first, _ in first })
        return trips.compactMap { trip in
            if let place = summary?.trip(trip.id)?.geometry.destination, place.isPlausible { return place }
            return countries[trip.id].flatMap { $0 }.flatMap { PassportGeography.shared.middle(of: $0) }
        }
    }

    /// The open suggestions that are no trips: the number today's start page has in „Weitere Alben“ (`StartPage.MoreAlbums.openCount`).
    var voyageOpenAlbums: Int {
        StartPage.openCount(proposals: proposals.filter { $0.kind.area != .trips }, open: startOpenIDs, areas: startAreas)
    }

    /// What needs the person, as the cards of today's start page have it (`StartTopCards`). `asksForAccess`: the page still says that
    /// Albumist sees only a few photos.
    func voyageNeeds(asksForAccess: Bool) -> Set<VoyageNeed> {
        var needs: Set<VoyageNeed> = []
        if interruptedPlan != nil { needs.insert(.unfinishedAlbums) }
        if restoredFromBackup != nil { needs.insert(.backup) }
        if homeQuestionStep != nil || homeChangeNotice != nil { needs.insert(.home) }
        if recheckedSuggestions > 0 { needs.insert(.rechecked) }
        if access == .limited, asksForAccess { needs.insert(.access) }
        switch analysisCard {
        case .paused?: needs.insert(.paused)
        case .waiting?: needs.insert(.waiting)
        case nil: if analysisEnded { needs.insert(.waiting) }
        default: break
        }
        return needs
    }
}

extension VoyageNeed {
    /// The words in the capsule.
    var words: String {
        switch self {
        case .unfinishedAlbums: "Alben nicht fertig"
        case .backup: "Sicherung ansehen"
        case .home: "Wo wohnst du?"
        case .rechecked: "Vorschläge neu geprüft"
        case .access: "Fotos freigeben"
        case .paused: "Analyse pausiert"
        case .waiting: "Analyse wartet"
        }
    }

    var symbol: String {
        switch self {
        case .unfinishedAlbums: "rectangle.stack.badge.minus"
        case .backup: "arrow.clockwise.circle"
        case .home: "house"
        case .rechecked: "checklist"
        case .access: "photo.badge.plus"
        case .paused: "pause.fill"
        case .waiting: "hourglass"
        }
    }
}
#endif
