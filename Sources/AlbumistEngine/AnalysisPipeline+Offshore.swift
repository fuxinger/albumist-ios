import AlbumistCore

extension AnalysisPipeline {
    /// The country off whose coast each photo without a country was taken (`TravelCountInput.offshore`, E30-174), from the map in the app. Only
    /// photos whose last word is that they lie in none (`AssetFacts.countryOutOfReach`): one still waiting for its answer asks nobody yet.
    /// Off the actor, as the count: a run holding it never holds up what the app shows (`derivedLibrary`).
    nonisolated func countriesOffshore(_ facts: [AssetFacts]) -> [AssetID: String] {
        guard let map else { return [:] }
        var found: [AssetID: String] = [:]
        for fact in facts where fact.countryOutOfReach && fact.gpsPlace == nil {
            guard let location = fact.asset.usableLocation else { continue }
            let cell = GeoCell(location, sizeMeters: 1_000)
            let code = offshoreCells.withLock { $0[cell] } ?? map.countryOffshore(cell.center)?.isoCode.uppercased() ?? ""
            offshoreCells.withLock { $0[cell] = code }
            if code.count == 2, code.allSatisfy({ $0.isASCII && $0.isLetter }) { found[fact.id] = code }
        }
        return found
    }
}
