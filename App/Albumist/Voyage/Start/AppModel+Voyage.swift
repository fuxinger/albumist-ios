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

    /// What the first opening tells with (`VoyageTale`): good photos of all trips, never screens, papers, what the person took out of a trip or
    /// whose preview is hidden. `last`: the photo the start page shows for the newest trip. It looks at every photo of the trips, off the main thread.
    func voyageTale(_ trips: [AlbumProposal], last: AssetID) async -> VoyageTale? {
        let removed = removedFromProposals, open = trips.map { previewHidden(for: $0) ? [] : $0.assetIDs.subtracting(removed[$0.id] ?? []) }
        return await Self.voyageTale(open, last: last, facts: factsByID)
    }

    @concurrent
    nonisolated private static func voyageTale(_ trips: [Set<AssetID>], last: AssetID, facts: FactsByID) async -> VoyageTale? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        func photo(_ id: AssetID, _ trip: Int, _ worth: Double) -> VoyageTale.Photo? {
            guard let fact = facts[id], let taken = fact.wallClock(or: .current) else { return nil }
            // One does not come back to where one lives or often is.
            let isUsual = fact.atHome || fact.frequentPlaceID != nil, place = fact.asset.location.flatMap { $0.isPlausible && !isUsual ? $0 : nil }
            return VoyageTale.Photo(id: id.rawValue, trip: trip, day: LocalTime.day(taken), spot: place.map { SIMD2($0.latitude, $0.longitude) }, worth: worth,
                                    month: calendar.component(.month, from: taken), year: calendar.component(.year, from: taken))
        }
        var good: [VoyageTale.Photo] = []
        for (number, ids) in trips.enumerated() {
            guard !Task.isCancelled else { return nil }
            for id in ids {
                guard let fact = facts[id], fact.asset.kind == .image, PreviewRank(fact) == .photo, let beauty = fact.aestheticsScore,
                      beauty > PreviewPicker.poorScore, min(fact.asset.pixelWidth, fact.asset.pixelHeight) >= 1_000 else { continue }
                photo(id, number, min(beauty + (fact.asset.isFavorite ? 0.25 : 0), 1)).map { good.append($0) }
            }
        }
        return VoyageTale(from: good, last: photo(last, trips.count - 1, 1))
    }

    /// The search on the thread (`VoyageSearch`), and the trips it found something in, worked out before any of it is shown: so the photos do not
    /// move down once more as their trips come.
    func voyageSearch(_ found: SearchResult, for text: String, in input: SearchInput) async -> SearchResult {
        let made = await voyageSearch(found, for: text), hits = await voyageHits(made.found)
        guard !Task.isCancelled else { return made.found }
        (input.ask, input.hits) = (made.ask, hits)
        input.finds = made.found.ids.isEmpty ? nil : made.found.ids.hashValue
        return made.found
    }

    /// A word that is none yet is searched as the library knows it, and of all it can become the first one is taken that leads to a trip: „Ba“ is
    /// Barcelona, not the trees at home.
    private func voyageSearch(_ found: SearchResult, for text: String) async -> (found: SearchResult, ask: VoyageAsk?) {
        let asks = VoyageAsk.all(found, beside: await searchSuggestions(for: text, limit: 40), for: text)
        guard let first = asks.first else { return (found, nil) }
        let trips = voyageTrips.map(\.assetIDs)
        // A whole sentence is asked once: the search may take the iPhone's own language model for it (`search`).
        for ask in asks.prefix(text.split(whereSeparator: \.isWhitespace).count < 3 ? 8 : 1) {
            let found = await search(ask.whole)
            guard !Task.isCancelled else { break }
            if await Self.leads(found.ids, to: trips) { return (found, ask) }
        }
        return (await search(first.whole), first)
    }

    @concurrent
    nonisolated private static func leads(_ found: [AssetID], to trips: [Set<AssetID>]) async -> Bool {
        found.contains { photo in trips.contains { $0.contains(photo) } }
    }

    /// The trips in which a search found something (`VoyageOrder.found`), worked out off the main thread.
    private func voyageHits(_ found: SearchResult) async -> [VoyageHit] {
        guard !found.ids.isEmpty else { return [] }
        let removed = removedFromProposals, all = voyageTrips
        let trips = all.map { VoyageOrder.Trip(id: $0.id, photos: $0.assetIDs.subtracting(removed[$0.id] ?? []), covers: voyagePhotos(of: $0)) }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return await Self.voyageHits(found.top + found.ids, trips, facts: factsByID).compactMap { hit in
            byID[hit.id].map { VoyageHit(trip: $0, photo: hit.photo) }
        }
    }

    @concurrent
    nonisolated private static func voyageHits(_ hits: [AssetID], _ trips: [VoyageOrder.Trip<AlbumistID, AssetID>],
                                               facts: FactsByID) async -> [(id: AlbumistID, photo: AssetID?)] {
        var seen = Set<AssetID>()
        return VoyageOrder.found(hits.filter { seen.insert($0).inserted }, in: trips) { id in
            guard let fact = facts[id] else { return nil }
            let rank = PreviewRank(fact)
            return rank == .sensitive ? nil : (fact.aestheticsScore ?? 0) + (fact.asset.isFavorite ? 0.25 : 0) - 4 * Double(rank.rawValue)
        }
    }

    /// Where each of the trips was, as today's globe on the start page has it (`StartGlobe`): the trip's own place, or the middle of its country as
    /// long as the map with the places is not made.
    func voyageStops(of trips: [AlbumProposal]) -> [VoyageEarth.Stop] {
        let summary = travel.map?.summary
        let countries = Dictionary(travelCount.trips.map { ($0.id, $0.mainCountry) }, uniquingKeysWith: { first, _ in first })
        return trips.map { trip in
            let own = summary?.trip(trip.id)?.geometry.destination
            let country = countries[trip.id].flatMap { $0 }.flatMap { PassportGeography.shared.middle(of: $0) }
            return VoyageEarth.Stop(trip: trip.id, place: own.flatMap { $0.isPlausible ? $0 : nil } ?? country)
        }
    }

    /// The open suggestions that are no trips: the number today's start page has in „Weitere Alben“ (`StartPage.MoreAlbums.openCount`).
    var voyageOpenAlbums: Int {
        StartPage.openCount(proposals: proposals.filter { $0.kind.area != .trips }, open: startOpenIDs, areas: startAreas)
    }

    /// The albums Albumist made or added to: the number the album page has over them („Alle 12“).
    var voyageOwnAlbums: Int { AlbumTabSections(inventory: inventory, managed: managedAlbums, history: history, undone: undonePlans).albumistAlbums.count }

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
