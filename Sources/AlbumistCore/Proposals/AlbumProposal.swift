import Foundation

/// What kind of album a proposal describes. The kind decides how existing albums are
/// compared (a country collection is not a trip album – prompt §5.2).
public enum ProposalKind: Hashable, Sendable, Codable {
    case trip
    case placeCollection(PlaceLevel)
    case frequentPlace
    case chronology(ChronologyGranularity)
    case customPeriod
    case imageCategory(String)
    case screenshotCategory(String)
    case documentCategory(String)
    case messenger(String)
    case mediaType(String)
    case personOrPet
    case personalCategory
    case rule

    public var area: OrganizationArea {
        switch self {
        case .trip: .trips
        case .placeCollection: .places
        case .frequentPlace: .frequentPlaces
        case .chronology, .customPeriod: .chronology
        case .imageCategory, .personalCategory: .imageCategories
        case .screenshotCategory: .screenshots
        case .documentCategory: .documents
        case .messenger: .messenger
        case .mediaType: .mediaTypes
        case .personOrPet: .peopleAndPets
        case .rule: .imageCategories
        }
    }

    /// Kinds that describe one bounded event rather than a long-running collection.
    public var isEventLike: Bool {
        switch self {
        case .trip, .customPeriod: true
        default: false
        }
    }

    /// Stable string used in identities and grouping of sibling proposals.
    public var familyKey: String {
        switch self {
        case .trip: "trip"
        case .placeCollection(let l): "place.\(l.rawValue)"
        case .frequentPlace: "frequent"
        case .chronology(let g): "chrono.\(g.rawValue)"
        case .customPeriod: "period"
        case .imageCategory: "category"
        case .screenshotCategory: "screenshot"
        case .documentCategory: "document"
        case .messenger: "messenger"
        case .mediaType: "mediatype"
        case .personOrPet: "person"
        case .personalCategory: "personal"
        case .rule: "rule"
        }
    }
}

/// Human-readable reason for a proposal. Rendered by the app in the user's language.
public enum ProposalReason: Hashable, Sendable, Codable {
    /// "286 Aufnahmen zwischen dem 12. und 19. Mai in Rom"
    case photosInPlaceDuringPeriod(count: Int, place: String, start: Date, end: Date)
    case photosInPlace(count: Int, place: String)
    case photosInPeriod(count: Int, start: Date, end: Date)
    case recurringPlace(count: Int, days: Int)
    case recognizedContent(count: Int, label: String)
    case recognizedText(count: Int, label: String)
    case mediaType(count: Int, label: String)
    case confirmedGroup(count: Int, name: String)
    case ruleMatched(count: Int, rule: String)
    case inferredWithoutLocation(count: Int)
    /// "Krim": a disputed area, in no country's album (decision Fuchs 18.11.2026).
    case disputedArea(place: String)
}

/// One concrete album Albumist could create or extend (prompt §7, Schritt 6).
public struct AlbumProposal: Hashable, Sendable, Codable, Identifiable {
    public var id: AlbumistID
    public var kind: ProposalKind
    public var title: String
    /// Folder path below the Albumist root, e.g. ["Länder", "Italien"].
    public var folderPath: [String]
    /// Members backed by strong evidence.
    public var assetIDs: Set<AssetID>
    /// Members suggested with weaker evidence; never applied without confirmation.
    public var optionalAssetIDs: Set<AssetID>
    /// What would be in `optionalAssetIDs` but came through a messenger (`ForwardedMedia`, E30-117), or the user ignores or excluded
    /// it: not offered and not counted anywhere, only known. In an album of the user's it is no photo of something else
    /// (`AlbumMatcher`): else the album of the trip with the pictures the others sent would be no album of the trip any more, and
    /// Albumist would suggest a second one. Nil: none, or stored before 23.12.2026.
    public var unofferedAssetIDs: Set<AssetID>?
    public var reliability: Reliability
    public var reasons: [ProposalReason]
    public var dateRange: DateInterval?
    public var placeKeys: [PlaceKey]
    /// Asset used as cover in previews.
    public var coverAssetID: AssetID?
    /// Personal or sensitive content: never automatic, extra care in export (§4.8, §8).
    public var isSensitive: Bool
    /// Personal places and groups must be named by the user before an album is created (§4.3, §4.4).
    public var requiresUserName: Bool
    /// A place album: whether it is made of trips (`ProposalEngine.collection`: the place of
    /// repeated trips or of routine visits, "Mustersee") or of the photos taken at the place
    /// (`ProposalEngine.placeProposals`). Both lie in "Reisen" since 2.12.2026 (E30-23), so the
    /// folder no longer tells them apart. Nil for other suggestions and for place albums stored
    /// before (`isMadeOfTrips(legacyTripFolder:)`).
    public var madeOfTrips: Bool?
    /// The period for the name of a new album when an album has the title already (`newAlbumTitle`). Nil for suggestions
    /// stored before 23.12.2026, for years, months and seasons, and without a dated photo.
    public var titleDates: TitleDates?

    public init(
        id: AlbumistID,
        kind: ProposalKind,
        title: String,
        folderPath: [String] = [],
        assetIDs: Set<AssetID>,
        optionalAssetIDs: Set<AssetID> = [],
        unofferedAssetIDs: Set<AssetID> = [],
        reliability: Reliability = .likely,
        reasons: [ProposalReason] = [],
        dateRange: DateInterval? = nil,
        placeKeys: [PlaceKey] = [],
        coverAssetID: AssetID? = nil,
        isSensitive: Bool = false,
        requiresUserName: Bool = false,
        madeOfTrips: Bool? = nil,
        titleDates: TitleDates? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.folderPath = folderPath
        self.assetIDs = assetIDs
        self.optionalAssetIDs = optionalAssetIDs.subtracting(assetIDs)
        let unoffered = unofferedAssetIDs.subtracting(assetIDs)
        self.unofferedAssetIDs = unoffered.isEmpty ? nil : unoffered
        self.reliability = reliability
        self.reasons = reasons
        self.dateRange = dateRange
        self.placeKeys = placeKeys
        self.coverAssetID = coverAssetID ?? Self.cover(for: id, from: assetIDs)
        self.isSensitive = isSensitive
        self.requiresUserName = requiresUserName
        self.madeOfTrips = madeOfTrips
        self.titleDates = titleDates
    }

    /// The album of several trips to one place (`madeOfTrips`). A place album stored before
    /// 2.12.2026 has no mark: then the trips' place lay directly in "Reisen" (`legacyTripFolder`,
    /// `Labels.folder(for: .trips)`) and every other place album in "Länder".
    public func isMadeOfTrips(legacyTripFolder: String) -> Bool {
        guard case .placeCollection = kind else { return false }
        return madeOfTrips ?? (folderPath.first == legacyTripFolder)
    }

    /// A cover of its own for every suggestion, the same in every run. The smallest id was the
    /// same photo for a country, its towns and the trips there (first device test 15.11.:
    /// many suggestions showed the same picture).
    static func cover(for id: AlbumistID, from assetIDs: Set<AssetID>) -> AssetID? {
        func rank(_ asset: AssetID) -> UInt64 {
            // FNV alone barely changes the high bits for ids that differ only at the end.
            var z = StableHash.fnv1a64(id.rawValue + "|" + asset.rawValue) &+ 0x9E37_79B9_7F4A_7C15
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        return assetIDs.min { a, b in
            let ra = rank(a), rb = rank(b)
            return ra != rb ? ra < rb : a < b
        }
    }
}
