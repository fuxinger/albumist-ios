import Foundation

/// Everything Albumist knows about one asset after analysis. Input for rules, search,
/// status and proposals. Built from persisted analysis results.
public struct AssetFacts: Hashable, Sendable, Identifiable {
    public var asset: AssetSnapshot
    public var place: PlaceComponents?
    public var placeSource: PlaceSource?
    public var frequentPlaceID: AlbumistID?
    public var tripID: AlbumistID?
    /// Image category id → reliability (only categories at or above "plausible").
    public var categories: [String: Reliability]
    /// Screenshot content categories.
    public var textCategories: Set<String>
    public var document: DocumentInfo?
    public var messenger: MessengerAssessment?
    /// Confirmed person/pet group ids.
    public var groupIDs: Set<AlbumistID>
    public var albumIDs: Set<CollectionID>
    /// Recognized text, kept only on device for search.
    public var recognizedText: String? {
        didSet { textLooksSensitive = recognizedText.map(TextMinimizer.looksSensitive) ?? false }
    }
    /// The stored text shows a bank card, a statement or another sensitive paper
    /// (`TextMinimizer.looksSensitive`). Worked out with the text, where the facts are assembled
    /// (off the main thread), so ranking a whole library for previews reads no text (`PreviewRank`).
    public private(set) var textLooksSensitive: Bool
    public var keywords: Set<String>
    /// Taken where the user lives (`TripAnalysis.atHome`): no place album is made for it.
    public var atHome: Bool
    /// The image analysis took it for a document, receipt, card or other utility picture
    /// (`ContentAnalysis.isDocumentLike`): a poor preview or cover (`PreviewRank`).
    public var looksLikeDocument: Bool
    /// The image analysis has looked at it (`FactsAssembler`: a content result that is not a
    /// failed read, and not a look whose utility check failed, Z200; a result stored before that
    /// was kept counts as looked at). Until then nothing says whether it is a card: it ranks
    /// below every analysed ordinary photo for previews and covers (`PreviewRank.unknown`) and is
    /// never the photo of the shared atlas image. `false` unless stated: only the analysis says it.
    public var contentKnown: Bool
    /// It has a location, but no country can be found for it (review P1-09): the lookup
    /// answered "nothing here" (open sea), or the country needs the online lookup the user
    /// switched off (a border, a small island). Its place counts like a photo without a
    /// location (`analysisImpossible`), not as waiting for good.
    public var countryOutOfReach: Bool
    /// The time zone of the clock where it was taken (review P1-15, `LocalTime`): its place's own
    /// zone, else its country's zone there, else the home time zone. Its days, months and years
    /// are those of that clock. Set where the facts are assembled (`FactsAssembler`); `nil` in
    /// facts made without it: the calendar's zone counts.
    public var timeZone: TimeZone?
    /// Vision's aesthetics score of the picture (-1…1, higher = better composed, sharper, better
    /// lit; `ContentAnalysis.aestheticsScore`), computed on the iPhone. Only for choosing which
    /// photos to show first: the map's film (30.11.2026), and covers, which show a poorly rated
    /// one only when nothing better is there (`PreviewPicker.isPoorlyRated`, I-07); `nil`: not known.
    public var aestheticsScore: Double?
    /// It surely came through a messenger (`ForwardedMedia`, E30-117). Set where the facts are assembled, only for one without a
    /// location: "Vielleicht passend" does not offer it.
    public var isForwarded = false

    public init(
        asset: AssetSnapshot,
        place: PlaceComponents? = nil,
        placeSource: PlaceSource? = nil,
        frequentPlaceID: AlbumistID? = nil,
        tripID: AlbumistID? = nil,
        categories: [String: Reliability] = [:],
        textCategories: Set<String> = [],
        document: DocumentInfo? = nil,
        messenger: MessengerAssessment? = nil,
        groupIDs: Set<AlbumistID> = [],
        albumIDs: Set<CollectionID> = [],
        recognizedText: String? = nil,
        keywords: Set<String> = [],
        atHome: Bool = false,
        looksLikeDocument: Bool = false,
        contentKnown: Bool = false,
        countryOutOfReach: Bool = false,
        timeZone: TimeZone? = nil
    ) {
        self.asset = asset
        self.place = place
        self.placeSource = placeSource
        self.frequentPlaceID = frequentPlaceID
        self.tripID = tripID
        self.categories = categories
        self.textCategories = textCategories
        self.document = document
        self.messenger = messenger
        self.groupIDs = groupIDs
        self.albumIDs = albumIDs
        self.recognizedText = recognizedText
        self.keywords = keywords
        self.atHome = atHome
        self.looksLikeDocument = looksLikeDocument
        self.countryOutOfReach = countryOutOfReach
        self.contentKnown = contentKnown
        self.timeZone = timeZone
        textLooksSensitive = recognizedText.map(TextMinimizer.looksSensitive) ?? false
    }

    public var id: AssetID { asset.id }

    /// Place usable for geographic organization: GPS-based only. Content guesses are
    /// shown separately and never used here (prompt §4.1).
    public var gpsPlace: PlaceComponents? {
        placeSource == .gpsReverseGeocoded || placeSource == .userAssigned ? place : nil
    }

    public func hasCategory(_ id: String, minimum: Reliability = .likely) -> Bool {
        if let r = categories[id], r >= minimum { return true }
        // Parent categories match their children: "vehicle" matches "vehicle.car".
        let prefix = id + "."
        return categories.contains { $0.key.hasPrefix(prefix) && $0.value >= minimum }
    }
}
