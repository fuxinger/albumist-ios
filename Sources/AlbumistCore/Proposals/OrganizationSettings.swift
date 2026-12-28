import Foundation

/// The user's organization configuration (prompt §7, Schritt 5). Every area has its own
/// settings; advanced parameters live in the nested `advanced` structs (§28.8).
public struct OrganizationSettings: Hashable, Sendable, Codable {
    public var enabledAreas: Set<OrganizationArea>
    /// Areas that count as "main organization" for the inbox (prompt §6.1).
    public var primaryAreas: Set<OrganizationArea>
    public var rootFolderTitle: String
    /// The language of the album names (Settings, "Sprache der Albumnamen"): the iPhone's, unless the user picked another
    /// one there (`pickedTitleLanguage`, `followTitleLanguage(of:)`).
    public var titleLanguage: TitleLanguage
    /// Did the user pick another language than the iPhone's? `nil`: not known yet (nothing stored, or stored by a version
    /// that did not keep it, Z430).
    public private(set) var titleLanguageIsPicked: Bool?
    /// May one photo appear in several albums of the same area hierarchy (country + city)?
    public var allowMultipleAssignments: Bool
    public var automation: AutomationPolicy

    public var places: PlaceSettings
    public var trips: TripSettings
    public var frequentPlaces: FrequentPlaceSettings
    public var chronology: ChronologySettings
    public var mediaTypes: MediaTypeSettings
    public var screenshots: ScreenshotSettings
    public var imageCategories: ImageCategorySettings
    public var documents: DocumentSettings
    public var messenger: MessengerSettings
    public var people: PeopleSettings
    public var privacy: PrivacySettings
    /// Countries the user only changed planes in and counts all the same, by a tap in the passport, as codes in capitals (rule
    /// P4-R5, Fuchs 17.12.2026; `TravelCount`). Only the count reads it: no album, no suggestion and no run follows.
    public var countedTransfers: Set<String>
    /// Countries the user said no to where the passport asks „Warst du hier?“ (E30-173), as `countedTransfers` never in both. Only the
    /// question goes.
    public var declinedCountries: Set<String>
    /// "An deine Reisen erinnern" (A158, E30-126): no album, no suggestion and no run follows.
    public var reminders: ReminderSettings

    public init() {
        // Defaults avoid an album flood: years/months and media types are already shown by
        // the Photos app and are opt-in (decision 2026-11-13, docs/DECISIONS.md).
        enabledAreas = [.places, .trips, .frequentPlaces, .screenshots, .imageCategories, .documents]
        primaryAreas = [.trips, .places]
        // No folder above the albums: they read like the user's own, one tap less in Photos.
        // Undo does not depend on it (decision Fuchs 15.11.).
        rootFolderTitle = ""
        titleLanguage = .deviceDefault
        allowMultipleAssignments = true
        automation = AutomationPolicy(globalMode: .suggestOnly)
        places = PlaceSettings()
        trips = TripSettings()
        frequentPlaces = FrequentPlaceSettings()
        chronology = ChronologySettings()
        mediaTypes = MediaTypeSettings()
        screenshots = ScreenshotSettings()
        imageCategories = ImageCategorySettings()
        documents = DocumentSettings()
        messenger = MessengerSettings()
        people = PeopleSettings()
        privacy = PrivacySettings()
        countedTransfers = []
        declinedCountries = []
        reminders = ReminderSettings()
    }

    public static let `default` = OrganizationSettings()

    /// What the user says to „Warst du hier?“ (E30-173): yes counts the country, no takes the question away, nil asks again.
    public mutating func answer(_ code: String, wasThere: Bool?) {
        let code = code.uppercased()
        if wasThere == true { countedTransfers.insert(code) } else { countedTransfers.remove(code) }
        if wasThere == false { declinedCountries.insert(code) } else { declinedCountries.remove(code) }
    }

    /// The language as Settings shows and sets it. The iPhone's own language picked there follows the iPhone again.
    public var pickedTitleLanguage: TitleLanguage {
        get { titleLanguage }
        set { pickTitleLanguage(newValue, device: .deviceDefault) }
    }

    public mutating func pickTitleLanguage(_ language: TitleLanguage, device: TitleLanguage) {
        titleLanguage = language
        titleLanguageIsPicked = language != device
    }

    /// At each start: the album names follow the iPhone's language unless the user picked another one. The settings are
    /// stored as a whole, so any change of a setting used to keep the language of that day for good (Z430). Settings
    /// stored before this was kept: a language other than the iPhone's may be the user's own choice and stays.
    public mutating func followTitleLanguage(of device: TitleLanguage) {
        if titleLanguageIsPicked == nil { titleLanguageIsPicked = titleLanguage != device }
        if titleLanguageIsPicked == false { titleLanguage = device }
    }
}

public struct PlaceSettings: Hashable, Sendable, Codable {
    /// "Städte als eigene Alben" (Settings): a town with enough photos (`cityMinPhotos`) gets an
    /// album in its country's folder under "Reisen" ("Reisen › Italien › Rom"); never the home
    /// town (curation rule 1), and a town seen on one trip only is that trip's album (rule 2).
    /// On by default (decision Fuchs 2.12.2026, E30-23). Settings stored before take it on too:
    /// the switch was off by default then, so off was nobody's choice.
    public var includesCities = true
    /// "Länder als eigene Alben" (Settings): one album with all photos of a country, in the
    /// country's folder under "Reisen" next to its trips. Off by default (E30-23: two trips to one
    /// country are two albums in the country's folder, not one album). Off, the countries are
    /// still worked out, so that an album the user or Albumist already has for a country keeps
    /// counting as sorted (`Suggestions.withheld`).
    public var includesCountries = false
    /// Further levels with albums of their own (regions, districts, places): only the presets set
    /// them, no screen offers them. Countries and towns listed here are left to the two switches
    /// above (settings stored before 2.12.2026 listed them here).
    public var levels: [PlaceLevel] = []
    /// Nest lower levels inside folders of higher levels.
    public var hierarchical = true
    public var minPhotos = 10
    /// Photos a town needs for an album of its own, or 1 in 1,000 photos of the library when that
    /// is more (`ProposalEngine.cityMinimum`; E30-23: "nur für Städte mit genug Fotos").
    public var cityMinPhotos = 20

    public enum Preset: String, CaseIterable, Sendable, Codable {
        case countries, countriesAndCities, countriesRegionsCities, withDistricts, withPlaceGroups
        public var levels: [PlaceLevel] {
            switch self {
            case .countries: [.country]
            case .countriesAndCities: [.country, .locality]
            case .countriesRegionsCities: [.country, .administrativeArea, .locality]
            case .withDistricts: [.country, .administrativeArea, .locality, .subLocality]
            case .withPlaceGroups: [.country, .administrativeArea, .locality, .subLocality, .pointOfInterest]
            }
        }
    }

    /// The levels that get albums: the two switches and the presets' further levels.
    public var albumLevels: [PlaceLevel] {
        var result = Set(levels.filter { $0 != .country && $0 != .locality })
        if includesCountries { result.insert(.country) }
        if includesCities { result.insert(.locality) }
        return result.sorted()
    }

    /// Exactly the levels of `preset`, the two switches set to match.
    public mutating func apply(_ preset: Preset) {
        set(levels: preset.levels)
    }

    /// Exactly `levels`, the two switches set to match.
    public mutating func set(levels: [PlaceLevel]) {
        self.levels = levels
        includesCountries = levels.contains(.country)
        includesCities = levels.contains(.locality)
    }

    public init() {}
}

public struct TripSettings: Hashable, Sendable, Codable {
    public var template = NamingTemplate.tripDefault
    /// The album of a place the user goes to again and again needs this many photos: the album of routine visits
    /// (`ProposalEngine.routineAlbums`, a burst counts once) and of a place the user is often at (`RecurringPlaces`).
    public var minPhotos = 10
    /// A trip gets an album of its own from this many shots with a place: a burst counts once, photos without a place,
    /// excluded and ignored ones do not count (Fuchs 15.12.2026, E30-58, R2: „eigene Reisealbumvorschläge ab 5
    /// eigenständigen georeferenzierten Aufnahmen, andere Schwellen unverändert“; before, `minPhotos`). Stored
    /// settings of earlier builds get it from the default (`StoredDefaults`).
    public var minShots = 5
    public var includeDayTrips = true
    /// Add a permanent place album ("Rom") next to the individual trips (Scenario B).
    public var placeCollectionForRepeatedTrips = true
    public var advanced = TripDetector.Configuration()
    public init() {}
}

public struct FrequentPlaceSettings: Hashable, Sendable, Codable {
    public var advanced = FrequentPlaceDetector.Configuration()
    /// User-given names keyed by frequent place id.
    public var names: [AlbumistID: String] = [:]
    /// "Album fürs Zuhause": the user's own home is suggested like any frequent place. Off by
    /// default (review P1-10, decision 7): the home is no place one makes an album of
    /// (`ProposalEngine.withoutHome`).
    public var suggestHome = false
    public init() {}
}

public struct ChronologySettings: Hashable, Sendable, Codable {
    public var levels: [ChronologyGranularity] = [.year, .month]
    public var minPhotos = 1
    public var customPeriods: [CustomPeriod] = []
    public init() {}
}

public struct MediaTypeSettings: Hashable, Sendable, Codable {
    public var categories: Set<MediaTypeCategory> = [.videos, .livePhotos, .screenRecordings, .panoramas, .slowMotion, .timelapse, .raw, .portraitMode, .longVideos]
    public var minItems = 1
    public init() {}
}

public struct ScreenshotSettings: Hashable, Sendable, Codable {
    public var minItems = 3
    public var includeUncertain = false
    public init() {}
}

public struct ImageCategorySettings: Hashable, Sendable, Codable {
    public var minPhotos = 15
    public var minimumReliability: Reliability = .likely
    /// Only leaf categories become albums by default (Autos, Hunde, ...), all in one folder.
    public var leafCategoriesOnly = true
    public var disabledCategories: Set<String> = []
    public init() {}
}

public struct DocumentSettings: Hashable, Sendable, Codable {
    public var minItems = 1
    /// Sensitive documents (ID, medical, bank) are only exported after explicit selection (§4.8).
    public var includeSensitive = false
    public init() {}
}

public struct MessengerSettings: Hashable, Sendable, Codable {
    /// Include file-name hints ("vermutete Medien"). Off by default (§4.5).
    public var includeHints = false
    public var minItems = 3
    public init() {}
}

public struct PeopleSettings: Hashable, Sendable, Codable {
    /// Face grouping is opt-in: faces are special-category personal data under GDPR Art. 9.
    public var faceGroupingEnabled = false
    public var petGroupingEnabled = true
    public var advanced = ObservationGrouperSettings()
    public init() {}
}

public struct ObservationGrouperSettings: Hashable, Sendable, Codable {
    public var distanceThreshold: Float = 0.35
    public var minGroupSize = 3
    public init() {}
}

public struct PrivacySettings: Hashable, Sendable, Codable {
    public var includeHiddenAssets = false
    /// Allow downloading iCloud originals for analysis (default: only local data).
    public var allowNetworkForAnalysis = false
    public var allowCellularDownloads = false
    /// Reverse geocoding uses Apple's service; can be turned off (then only offline data).
    public var allowOnlineGeocoding = true
    /// "Apples Karte verwenden" (map concept 2.0, decision Fuchs 20.11.2026: on by default): a
    /// trip and its playback show Apple's map, which loads map images of the area on screen from
    /// Apple's map service (Apple sees which area and the IP address, never a photo). Off: the
    /// trip shows Albumist's own map and plays as a slideshow; the globe never needs the network.
    public var useAppleMaps = true
    public var excludedAlbumIDs: Set<CollectionID> = []
    public init() {}

    /// These choices (the copy's), except where `meanwhile` (stored while the copy was not in yet)
    /// holds a more private choice the user made: a switch turned off that is on by default, an album
    /// left out. A value of `meanwhile` that is the default is no choice and changes nothing, so the
    /// copy's own choices come back as they were (photos from iCloud allowed, say). Nothing goes to
    /// Apple or is downloaded that the user said no to last (second review of PRIV-14, S4). Off is the
    /// more private side of every switch here (`switches`).
    public func keepingStricterChoices(of meanwhile: PrivacySettings) -> PrivacySettings {
        let standard = PrivacySettings()
        var kept = self
        for path in Self.switches where standard[keyPath: path] && !meanwhile[keyPath: path] {
            kept[keyPath: path] = false
        }
        kept.excludedAlbumIDs = excludedAlbumIDs.union(meanwhile.excludedAlbumIDs)
        return kept
    }

    /// Every switch of these settings; off is the more private side of each (a test holds the list
    /// to the fields, so a new one is not forgotten).
    public static var switches: [WritableKeyPath<PrivacySettings, Bool>] {
        [\.includeHiddenAssets, \.allowNetworkForAnalysis, \.allowCellularDownloads, \.allowOnlineGeocoding, \.useAppleMaps]
    }
}
