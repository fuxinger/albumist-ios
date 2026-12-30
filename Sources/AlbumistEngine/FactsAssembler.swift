import Foundation
import AlbumistCore

/// Result of the text stage for one asset (stored as analysis result kind "text").
public struct TextResult: Hashable, Sendable, Codable {
    public var text: TextAnalysis?
    public var document: DocumentInfo?
    public var screenshotCategories: [String]
    /// The original is only in iCloud and downloading was not allowed: read later.
    public var waitingForOriginal: Bool
    /// Reads that gave no final result yet (only the small preview could be read, or the
    /// image could not be read at all). Retried a few times, spaced out. `nil` = final.
    public var retries: Int?
    public var lastAttempt: Date?
    /// The last read failed because the original is only in iCloud and did not come. False: at last it came, and cannot be read. `nil`: it
    /// was never missing, or an older build tried.
    public var failedInCloud: Bool?
    /// The messenger words (`MessengerClassifier.uiTermsFound`) of a text withheld for a secret
    /// (`TextMinimizer.namesSecret`, security review S-10): the screenshot still counts as the
    /// messenger's, as it did while its text was stored. Only the app's own words, nothing of the chat.
    public var messengerTerms: [String]?
    /// Whether nothing at all stood on the photo, no text and no code (E30-149). An empty `text` alone does not say it: nothing of an
    /// ID or a password is stored either, and covers and the film leave both out (`PreviewRank`). False too when a second look could
    /// not tell. `nil`: read before this was kept, and not looked at again yet (`AnalysisPipeline.needsSecondLook`), or only the small
    /// preview was read. An older build said true of such a preview as well, so it counts only with `readsOriginal` (`showsNothing`).
    public var nothingOnIt: Bool?

    /// The text is that of the original. The small preview of a photo that is only in iCloud does not say what else stands there (Z595).
    var readsOriginal: Bool { text?.source == .original }
    /// Nothing at all stood on the photo, and the original says so.
    var showsNothing: Bool { readsOriginal && nothingOnIt == true }

    public init(text: TextAnalysis? = nil, document: DocumentInfo? = nil, screenshotCategories: [String] = [], waitingForOriginal: Bool = false,
                retries: Int? = nil, lastAttempt: Date? = nil) {
        self.text = text
        self.document = document
        self.screenshotCategories = screenshotCategories
        self.waitingForOriginal = waitingForOriginal
        self.retries = retries
        self.lastAttempt = lastAttempt
    }

    /// Up to this many reads without a final result; then the result stays as it is, unless its original was missing (`comesLast`).
    public static let maxRetries = 3
    /// Time between two of those reads.
    public static let retrySpacing: TimeInterval = 3600

    /// Results from older versions: a preview read or an unreadable image count as one try.
    private var tries: Int { retries ?? ((text == nil || text?.source == .localPreview) ? 1 : 0) }

    /// About two weeks of one read a day; then once a week (`ContentAnalysis.givenUpRetrySpacing`).
    static let maxDailyRetries = 14

    /// Tried as often as others, and its original was missing: a Wi-Fi without internet on three evenings, and the ticket was missing in
    /// the search and the albums for good (BEFUNDE Z788). It is still asked for, after all others and only a few a day.
    var comesLast: Bool { !waitingForOriginal && tries >= Self.maxRetries && (text?.source == .localPreview || failedInCloud != nil) }

    /// One of them that is asked for every day, and that the app says is read later. An original that came and cannot be read is not, nor
    /// one that never came in two weeks: like a photo given up (`ContentAnalysis.isGivenUp`) it kept "Den Rest holt Albumist später nach" there for good.
    var isLate: Bool { comesLast && failedInCloud != false && tries < Self.maxDailyRetries }

    /// Its original is only in iCloud and is asked for again soon: the sheet "Analyse" says that it is read later.
    var isReadLater: Bool {
        waitingForOriginal || isLate || tries < Self.maxRetries && (failedInCloud ?? (text?.source == .localPreview))
    }

    /// After one more read without a result. `isMissing`: its original did not come.
    func failedAgain(isMissing: Bool, at now: Date) -> TextResult {
        var result = self
        result.failedInCloud = isMissing ? true : failedInCloud != nil || text?.source == .localPreview ? false : nil
        (result.waitingForOriginal, result.retries, result.lastAttempt) = (false, (retries ?? 0) + 1, now)
        return result
    }

    /// Whether the text stage should read this photo again.
    public func shouldRetry(networkAllowed: Bool, now: Date) -> Bool {
        if waitingForOriginal { return networkAllowed }
        let comesLast = comesLast
        guard tries > 0, tries < Self.maxRetries || comesLast else { return false }
        let spacing = comesLast ? isLate ? ContentAnalysis.inCloudRetrySpacing : ContentAnalysis.givenUpRetrySpacing : Self.retrySpacing
        if let lastAttempt, now.timeIntervalSince(lastAttempt) < spacing { return false }
        // A preview read gets better only from the original, which may need the network.
        return comesLast || text?.source == .localPreview ? networkAllowed : true
    }
}

/// Scope of a trial run ("Albumist arbeitet mit", one year): the first organization covers
/// only one year or one album, so the user can check the result calmly before organizing
/// everything.
public enum OrganizationScope: Hashable, Sendable, Codable {
    case all
    case year(Int)
    case album(CollectionID)

    /// A year is the year on the photo's own clock (review P1-15, `LocalTime`): New Year's Eve in
    /// New York belongs to the old year also on an iPhone on German time. `calendar`'s zone counts
    /// only for facts made without zones.
    public func includes(_ facts: AssetFacts, calendar: Calendar) -> Bool {
        switch self {
        case .all: true
        case .year(let y): facts.wallClock(or: calendar.timeZone).map { LocalTime.wallCalendar(calendar).component(.year, from: $0) == y } ?? false
        case .album(let id): facts.albumIDs.contains(id)
        }
    }
}

/// Joins stored analysis results into the per-asset facts the proposal engine, status
/// resolver and search work on. With `homeTimeZone` each photo gets the time zone of its clock
/// (`AssetFacts.timeZone`, `PhotoClocks`, review P1-15): its place's, else its country's there,
/// else, on a trip, the trip's; else that one.
/// `placeZones`: the zones of the places (`LocalTime.placeZones`) where the caller has them.
/// `stop`: asked every 1,000 photos (see the loop).
public enum FactsAssembler {
    public static func assemble(
        assets: [AssetSnapshot],
        places: [AssetID: ResolvedPlace],
        contents: [AssetID: ContentAnalysis],
        texts: [AssetID: TextResult],
        trips: [Trip],
        frequentPlaces: [FrequentPlace],
        groups: [ObservationGroup],
        inventory: CollectionInventory,
        home: Set<AssetID> = [],
        withoutCountry: Set<AssetID> = [],
        homeTimeZone: TimeZone? = nil,
        placeZones: [AssetID: TimeZone]? = nil,
        stoppingWhen stop: () -> Bool = { false }
    ) -> [AssetFacts] {
        var tripOf: [AssetID: AlbumistID] = [:]
        for trip in trips { for id in trip.albumAssetIDs { tripOf[id] = trip.id } }
        var frequentOf: [AssetID: AlbumistID] = [:]
        for place in frequentPlaces { for id in place.assetIDs { frequentOf[id] = place.id } }
        var groupsOf: [AssetID: Set<AlbumistID>] = [:]
        for group in groups where group.isConfirmed { for id in group.assetIDs { groupsOf[id, default: []].insert(group.id) } }
        let membership = inventory.albumMembershipIndex()
        let titles = inventory.collections.mapValues(\.title)
        let messenger = MessengerClassifier()
        let messengerAlbums = Set(titles.lazy.filter { ForwardedMedia.isMessengerAlbum($0.value) }.map(\.key))
        let clocks = homeTimeZone.map { PhotoClocks(places: placeZones ?? LocalTime.placeZones(of: assets, places: places), trips: trips, home: $0) }

        func facts(of asset: AssetSnapshot) -> AssetFacts {
            let (place, content, text) = (places[asset.id], contents[asset.id], texts[asset.id])
            let albums = membership[asset.id] ?? []
            let recognized = text?.text?.text
            // A text withheld for a secret keeps its messenger words for this only (S-10, review).
            let messengerText = text?.messengerTerms.map { ([recognized ?? ""] + $0).joined(separator: "\n") } ?? recognized
            let assessment = messenger.assess(asset: asset, recognizedText: messengerText, albumTitles: albums.compactMap { titles[$0] })
            let categories = content.map { ImageTaxonomy.categories(from: $0.labels.map { ($0.identifier, $0.confidence) }) } ?? [:]
            var facts = AssetFacts(
                asset: asset,
                place: place?.components,
                placeSource: place?.source,
                frequentPlaceID: frequentOf[asset.id],
                tripID: tripOf[asset.id],
                categories: categories,
                textCategories: Set(text?.screenshotCategories ?? []),
                // A photo read for a trace of paper alone is asked for a name, a code or a secret, no more: the "Gleis 5" behind a mountain
                // train made it one of the tickets, and "Hotel Sonne" took it out of the film (Z785).
                document: asset.isScreenshotLike || content?.isDocumentLike != false ? text?.document : nil,
                messenger: assessment.evidence > .unknownOrigin ? assessment : nil,
                groupIDs: groupsOf[asset.id] ?? [],
                albumIDs: Set(albums),
                recognizedText: recognized,
                keywords: content.map { LabelKeywords.keywords(of: $0.labels) } ?? [],
                atHome: home.contains(asset.id),
                looksLikeDocument: content?.isPaper(textRead: text?.readsOriginal == true) ?? false,
                // A failed read says nothing about the picture: it stays unknown. So does a look
                // whose utility check failed: it does not say whether the picture is a document (Z200).
                contentKnown: content.map { $0.failedAttempts == nil && $0.utilityCheckFailed != true } ?? false,
                // Only while it has no place: one found since wins.
                countryOutOfReach: place == nil && withoutCountry.contains(asset.id)
            )
            facts.timeZone = clocks?.zone(of: asset.id)
            facts.aestheticsScore = content?.aestheticsScore.flatMap { $0.isFinite ? $0 : nil }
            facts.nothingToRead = text?.showsNothing == true
            facts.isForwarded = asset.usableLocation == nil && ForwardedMedia.isForwarded(asset, inMessengerAlbum: !messengerAlbums.isDisjoint(with: albums))
            return facts
        }

        var all: [AssetFacts] = []
        all.reserveCapacity(assets.count)
        for (index, asset) in assets.enumerated() {
            // Given up, the facts so far are returned: only for work whose result is dropped
            // then (an analysis run paused meanwhile, review P4-07).
            if index % 1_000 == 0, stop() { return all }
            all.append(facts(of: asset))
        }
        return all
    }
}
