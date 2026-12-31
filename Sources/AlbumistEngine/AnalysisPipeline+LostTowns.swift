import AlbumistCore

/// Until 31.12.2026 an answer without a town, given overnight for a smaller cell, was saved over the town a photo had from the larger one,
/// and it was never asked again: the photo was missing in its town's album (BEFUNDE Z812). `PlaceResolutionService.Request.townKept` keeps it now.
extension AnalysisPipeline {
    /// Gives the photos that lost their town so the one back that is still stored for the larger cell; nothing is asked of Apple. Once.
    func giveBackLostTowns(cellMeters: Double) async throws {
        guard try await readable({ try await store.value(Bool.self, forKey: Key.lostTownsGivenBack) }) != true else { return }
        let places = try await store.places()
        var answers: [GeoCell: PlaceComponents?] = [:], back: [AssetID: ResolvedPlace] = [:]
        for asset in try await store.allAssets() {
            guard var place = places[asset.id], place.source == .gpsReverseGeocoded, place.components.locality == nil,
                  let size = place.precisionMeters, size < cellMeters, let at = asset.usableLocation else { continue }
            let cell = GeoCell(at, sizeMeters: cellMeters)
            if answers[cell] == nil { answers[cell] = .some(try await store.cachedPlace(cell: cell).map(TownNames.named)) }
            // Of its own country alone: across a border the larger cell's answer is another photo's.
            guard var town = answers[cell] ?? nil, town.locality != nil, town.isoCountryCode == place.components.isoCountryCode,
                  place.components.disputedArea == nil else { continue }
            // Its own country and region, as they are named and keyed here.
            town.country = place.components.country
            if let region = place.components.administrativeArea { town.administrativeArea = region }
            town.administrativeAreaKey = place.components.administrativeAreaKey
            place.components = town
            back[asset.id] = place
        }
        if !back.isEmpty { try await store.setPlaces(back) }
        try await store.setValue(true, forKey: Key.lostTownsGivenBack)
    }
}
