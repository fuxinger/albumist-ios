import AlbumistCore

/// Photos at a border that have their place from one answer for a whole cell of 5 km, or of 1 km since a night: it was given for one
/// photo, which can lie in the other country (BEFUNDE Z630). They are asked for once more, in the small cells new photos get there
/// (`PlaceRaster`), and keep their place until then.
extension AnalysisPipeline {
    /// The small cells still to ask for. Found once, over the whole library, and then kept until they have their answer: a look at
    /// the map for each photo is too much work for each run. `checked`: how many photos with a town it has looked at, of how many
    /// photos with a location, for the card.
    func borderCellsToAsk(_ places: [AssetID: ResolvedPlace], raster: inout PlaceRaster,
                          checked: (MapPass) -> Void = { _ in }) async throws -> Set<GeoCell> {
        if let noted = try await readable({ try await store.value(Set<GeoCell>.self, forKey: Key.borderCells) }) {
            return settings.privacy.allowOnlineGeocoding ? noted : []
        }
        var cells = Set<GeoCell>()
        let assets = try await store.allAssets()
        var pass = MapPass(checked: 0, of: assets.count { $0.usableLocation != nil })
        for (index, asset) in assets.enumerated() {
            // 50,000 photos take seconds: a Pause ends the look at once, and the next run begins it anew.
            if index % 200 == 199 {
                if pass.checked > 0 { checked(pass) }
                await Task.yield()
                if activeControl?.isPaused == true || Task.isCancelled { return [] }
            }
            guard let at = asset.usableLocation, let size = places[asset.id]?.precisionMeters else { continue }
            pass.checked += 1
            guard size > raster.borderCellMeters, raster.isAtABorder(at) else { continue }
            cells.insert(GeoCell(at, sizeMeters: raster.borderCellMeters))
        }
        checked(pass)
        try await store.setValue(cells, forKey: Key.borderCells)
        try await store.removeValue(forKey: Key.earlierBorderCells)
        return settings.privacy.allowOnlineGeocoding ? cells : []
    }

    /// The raster's cell of a place if it is one of `cells`. The map is asked only where its size decides: for every photo of 50,000
    /// that takes seconds (Z695).
    static func cell(_ at: GeoCoordinate, among cells: Set<GeoCell>, raster: inout PlaceRaster) -> GeoCell? {
        guard cells.contains(GeoCell(at, sizeMeters: raster.cellMeters)) || cells.contains(GeoCell(at, sizeMeters: raster.borderCellMeters)) else { return nil }
        let cell = raster.cell(at)
        return cells.contains(cell) ? cell : nil
    }

    /// Stores photos as a whole read found them, up to its end or to a Pause (Z673). Some that were out of view during that look came
    /// back: it is done once more.
    /// - Returns: the new and the changed ones.
    func keep(_ assets: [AssetSnapshot]) async throws -> Set<AssetID> {
        let outOfView = try await store.outOfViewCount()
        let changed = try await store.upsertAssets(assets)
        if outOfView > 0, try await store.outOfViewCount() < outOfView { try await store.removeValue(forKey: Key.borderCells) }
        return changed
    }

    func isPlacedTooCoarsely(_ asset: AssetSnapshot, _ place: ResolvedPlace?, in borders: Set<GeoCell>) -> Bool {
        guard let at = asset.usableLocation, let size = place?.precisionMeters, let border = borders.first?.sizeMeters else { return false }
        return size > border && borders.contains(GeoCell(at, sizeMeters: border))
    }

    /// Keeps the cells without an answer for a later run: offline, refused, paused, the run's limit, or in years a trial leaves out.
    func noteBorders(_ borders: Set<GeoCell>, after outcome: PlaceResolutionService.Outcome) async throws {
        guard !borders.isEmpty else { return }
        var left = borders.subtracting(outcome.asked)
        // Asked for by a newer photo there: all of the cell took the answer.
        if outcome.reachedAll { for cell in left where try await store.cachedPlace(cell: cell) != nil { left.remove(cell) } }
        if left != borders { try await store.setValue(left, forKey: Key.borderCells) }
    }
}
