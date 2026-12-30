import Foundation

// Contracts between the platform-independent pipeline and the iOS implementations
// (PhotoKit, Vision, MapKit). The app provides conforming types; tests provide fakes.

/// Photo library access as granted by the user (prompt §7, Schritt 1).
public enum LibraryAccess: String, Sendable, Codable {
    case notDetermined, full, limited, denied, restricted

    /// Full access is needed to organize the whole library; limited access works on the
    /// selected photos only and says so in the UI.
    public var canRead: Bool { self == .full || self == .limited }
}

public protocol PhotoLibraryReading: Sendable {
    func access() async -> LibraryAccess
    /// Snapshots of all readable assets. Hidden assets only when the user opted in.
    ///
    /// File details (original name, type, RAW flag) cost a few milliseconds per asset, so they
    /// are read only for assets that are not in `knownDetails` or whose modification date
    /// differs from the one given there. The others come with `uniformTypeIdentifier == nil`
    /// and without the RAW flag; the store keeps their earlier values.
    func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date]) async throws -> [AssetSnapshot]
    /// The same, saying how far it is (`progress(read, total)`, from any thread) while it
    /// reads, so the count moves during a long first read: reading 50,000 photos without
    /// their file details took minutes on the simulator with nothing moving on the card
    /// (stress run 43833158673). `progress` answers whether to go on: `false` (Pause) ends
    /// the read with `LibraryReadPaused`, which carries the photos read so far. They are never
    /// taken as the whole library (that would count the rest as deleted), but their file
    /// details are kept, so a user who pauses again and again still gets further each time.
    /// Readers that are quick anyway use the plain one.
    func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date],
                     progress: @escaping @Sendable (Int, Int) -> Bool) async throws -> [AssetSnapshot]
    func currentInventory() async throws -> CollectionInventory

    // Reading only what changed (review P4-03). A run with nothing new read every photo and
    // every album again, on every launch of the app. Readers without a change history leave
    // these to the defaults below: every run reads the whole library, as before.

    /// The library's position in its own change history now, taken before a whole read: the
    /// next run asks `changes(since:)` from here. `nil`: no history (then every run reads the
    /// whole library).
    func changeMark() async -> LibraryChangeMark?
    /// What changed since `mark`, or `nil` when that cannot be told for sure (the history is
    /// gone or too old, the mark belongs to another library, any error): then the whole
    /// library is read. More than `limit` photos named: the reader stops there and says
    /// `tooMany` (the whole read is cheaper than holding them all).
    func changes(since mark: LibraryChangeMark, limit: Int) async throws -> LibraryChanges?
    /// Snapshots of those of `ids` that a whole read with `includeHidden` would return (a
    /// photo deleted, hidden or not of the user's own library is left out), with file details
    /// as `fetchAssets` reads them, and how many photos the whole read would return now.
    /// `progress(read, total)` as for `fetchAssets`, asked at least every 50 photos (PhotoKit:
    /// every 50 readable photos, so a Pause waits for at most that many): `false` ends the read
    /// with `LibraryReadPaused`. Empty `ids`: only the count.
    func fetchAssets(_ ids: Set<AssetID>, includeHidden: Bool, knownDetails: [AssetID: Date],
                     progress: @escaping @Sendable (Int, Int) -> Bool) async throws -> ChangedAssets
}

/// A position in the photo library's own change history (PhotoKit's persistent change token),
/// opaque to everything but the reader that made it.
public struct LibraryChangeMark: Codable, Hashable, Sendable {
    public var data: Data
    public init(_ data: Data) { self.data = data }
}

/// What changed in the library since a `LibraryChangeMark`.
public struct LibraryChanges: Hashable, Sendable {
    /// Photos added (also arrived from iCloud later) or changed in any way (date, place,
    /// edited, hidden or shown again, favourite).
    public var assets: Set<AssetID>
    /// Photos deleted.
    public var deleted: Set<AssetID>
    /// Anything else changed: albums, folders, or a kind of change the reader cannot name.
    public var other: Bool
    /// Where the next read goes on from. Taken before the changes were read: a change made
    /// while they were read is read again next time, never missed.
    public var mark: LibraryChangeMark
    /// More photos changed than the caller's limit: `assets` and `deleted` are only a part.
    public var tooMany: Bool

    public init(assets: Set<AssetID> = [], deleted: Set<AssetID> = [], other: Bool = false, mark: LibraryChangeMark,
                tooMany: Bool = false) {
        self.assets = assets
        self.deleted = deleted
        self.other = other
        self.mark = mark
        self.tooMany = tooMany
    }

    /// Nothing at all changed: the photos and the albums are as they were at the mark.
    public var isEmpty: Bool { assets.isEmpty && deleted.isEmpty && !other && !tooMany }
}

/// The photos read by `PhotoLibraryReading.fetchAssets(_:includeHidden:knownDetails:progress:)`.
public struct ChangedAssets: Hashable, Sendable {
    public var assets: [AssetSnapshot]
    /// How many photos a whole read would return now.
    public var libraryCount: Int
    public init(assets: [AssetSnapshot], libraryCount: Int) {
        self.assets = assets
        self.libraryCount = libraryCount
    }
}

/// A library read ended by Pause: the photos read until then (see `fetchAssets(progress:)`).
public struct LibraryReadPaused: Error, Sendable {
    public var read: [AssetSnapshot]
    public init(read: [AssetSnapshot]) { self.read = read }
}

public extension PhotoLibraryReading {
    func fetchAssets(includeHidden: Bool, knownDetails: [AssetID: Date],
                     progress: @escaping @Sendable (Int, Int) -> Bool) async throws -> [AssetSnapshot] {
        try await fetchAssets(includeHidden: includeHidden, knownDetails: knownDetails)
    }

    /// No change history: every run reads the whole library.
    func changeMark() async -> LibraryChangeMark? { nil }
    func changes(since mark: LibraryChangeMark, limit: Int) async throws -> LibraryChanges? { nil }
    /// Over a whole read (only reached by a reader that has a history but not this).
    func fetchAssets(_ ids: Set<AssetID>, includeHidden: Bool, knownDetails: [AssetID: Date],
                     progress: @escaping @Sendable (Int, Int) -> Bool) async throws -> ChangedAssets {
        let all = try await fetchAssets(includeHidden: includeHidden, knownDetails: knownDetails)
        return ChangedAssets(assets: all.filter { ids.contains($0.id) }, libraryCount: all.count)
    }
}

/// One classifier label as produced by the image classifier.
public struct LabelScore: Hashable, Sendable, Codable {
    public var identifier: String
    public var confidence: Double
    /// Vision's own calibration for this label says it is right at high precision (90 %),
    /// whatever the raw confidence: confidences are not comparable between labels (0.4 can be
    /// sure for one and a guess for another). `nil` in results stored before it was asked.
    /// Only the labels of what is behind most pictures rely on it (`LabelKeywords.subjectOnly`);
    /// every other threshold works on the confidence.
    public var isPrecise: Bool?

    public init(_ identifier: String, _ confidence: Double, isPrecise: Bool? = nil) {
        self.identifier = identifier
        self.confidence = confidence
        self.isPrecise = isPrecise
    }

    /// Calibrated precision Vision is asked for (`hasMinimumRecall(0.01, forPrecision:)`).
    public static let preciseAt: Float = 0.9
}

public enum AnalysisImageSource: String, Hashable, Sendable, Codable {
    /// Small preview that is always on the device, even with "Optimize iPhone Storage".
    case localPreview
    /// Full-resolution original (may have been downloaded from iCloud).
    case original
}

public struct AnimalObservation: Hashable, Sendable, Codable {
    public var kind: GroupKind
    public var observation: VisualObservation
    public init(kind: GroupKind, observation: VisualObservation) {
        self.kind = kind
        self.observation = observation
    }
}

/// Image content found on the local preview (speed-up 4: no iCloud download needed).
public struct ContentAnalysis: Hashable, Sendable, Codable {
    public var labels: [LabelScore]
    /// Face observations with embeddings; only when face grouping is enabled (GDPR Art. 9).
    public var faces: [VisualObservation]
    public var animals: [AnimalObservation]
    public var featurePrint: Embedding?
    /// The analyzer saw a page-like document (receipt, letter, form).
    public var looksLikeDocument: Bool
    /// The preview contains text regions worth reading in full.
    public var containsText: Bool
    public var source: AnalysisImageSource
    /// Runs in which the image could not be read (no local preview yet, still syncing).
    /// Such a photo is tried again in later runs and does not count as analyzed. `nil` = read.
    public var failedAttempts: Int?
    /// When the image could last not be read (`nil` in records of older versions).
    public var lastAttempt: Date?
    /// Why the last read failed (Z490): true, the photo is only in iCloud; false, its file is on the iPhone and could not
    /// be read. `nil`: read, or a failure stored before the reason was kept.
    public var failedInCloud: Bool?
    /// Vision's aesthetics score (-1…1, higher = better composed, sharper, better lit), for
    /// picking covers. `nil` in results stored before it was computed (they stay valid).
    public var aestheticsScore: Double?
    /// Vision says this is a utility image (screenshot, receipt, document, whiteboard, QR
    /// code) rather than a memorable photo. `nil` = not known.
    public var isUtility: Bool?
    /// Vision's check for the score and the utility flag failed in the look that made this result
    /// (Z200): the labels alone may miss a photographed letter, so whether the picture is a
    /// document is not known, and it counts as not looked at for previews, covers and "Gerade
    /// angesehen" (`FactsAssembler`, `PreviewRank.unknown`). `nil`: the check answered, or the
    /// result was stored before this was kept (nothing says it failed then).
    public var utilityCheckFailed: Bool?

    /// Runs that may fail to read an image before it is given up and counted as analyzed.
    public static let maxFailedAttempts = 3
    /// Time between two reads of a photo that could not be read. Catch-up runs follow each
    /// other within seconds while iCloud syncs (every change in Photos starts one); without a
    /// gap, three of them gave a photo up for good before its preview had even arrived.
    public static let retrySpacing: TimeInterval = 3600

    /// Given up as unreadable (`maxFailedAttempts`): nothing more is read for it but one try a week, a day while it is only in iCloud.
    public var isGivenUp: Bool { (failedAttempts ?? 0) >= Self.maxFailedAttempts }

    /// Whether a photo that could not be read is due for another try.
    public func isDueForRetry(now: Date) -> Bool {
        guard failedAttempts != nil, let lastAttempt else { return true }
        return now.timeIntervalSince(lastAttempt) >= Self.retrySpacing
    }

    /// Time between two reads of a photo given up as unreadable (`maxFailedAttempts`): the
    /// overview says "Albumist versucht es später noch einmal", and a photo kept only in iCloud
    /// often becomes readable days later (review P1-08). One read each time; still unreadable,
    /// it is given up again at once.
    public static let givenUpRetrySpacing: TimeInterval = 7 * 86_400
    /// One whose preview is only in iCloud: a new iPhone loads them over days, and most of a library stood a week unread after it had come
    /// (finding Z659). Such a look costs next to nothing: Photos says at once that it is not there.
    public static let inCloudRetrySpacing: TimeInterval = 86_400

    /// A photo given up as unreadable whose last try is `givenUpRetrySpacing` ago (`inCloudRetrySpacing` in iCloud; or unknown). One given up before the reason
    /// was kept is due at the next look (once a day), a single time: the sheet "Analyse" says why it could not be read (Z490).
    public func isGivenUpAndDueAgain(now: Date) -> Bool {
        guard isGivenUp else { return false }
        guard let lastAttempt, let failedInCloud else { return true }
        return now.timeIntervalSince(lastAttempt) >= (failedInCloud ? Self.inCloudRetrySpacing : Self.givenUpRetrySpacing)
    }

    public init(
        labels: [LabelScore] = [],
        faces: [VisualObservation] = [],
        animals: [AnimalObservation] = [],
        featurePrint: Embedding? = nil,
        looksLikeDocument: Bool = false,
        containsText: Bool = false,
        source: AnalysisImageSource = .localPreview,
        aestheticsScore: Double? = nil,
        isUtility: Bool? = nil,
        utilityCheckFailed: Bool? = nil
    ) {
        self.aestheticsScore = aestheticsScore
        self.isUtility = isUtility
        self.utilityCheckFailed = utilityCheckFailed
        self.labels = labels
        self.faces = faces
        self.animals = animals
        self.featurePrint = featurePrint
        self.looksLikeDocument = looksLikeDocument
        self.containsText = containsText
        self.source = source
    }

    /// This result with the labels of `fresh`, a look at the same image with only the labels
    /// asked for (`ContentAnalysisRequest.labelsOnly`): "Themen" or "Dokumente" turned on after
    /// the photo was analysed. Everything else stays as it was found then; what the earlier
    /// look did not have (a score, the utility flag) is taken from the new one.
    public func addingLabels(of fresh: ContentAnalysis) -> ContentAnalysis {
        var merged = self
        merged.labels = fresh.labels
        merged.looksLikeDocument = looksLikeDocument || fresh.looksLikeDocument
        merged.containsText = containsText || fresh.containsText
        merged.aestheticsScore = aestheticsScore ?? fresh.aestheticsScore
        merged.isUtility = isUtility ?? fresh.isUtility
        // Not known only while neither look has the flag (Z200).
        merged.utilityCheckFailed = merged.isUtility == nil ? (utilityCheckFailed ?? fresh.utilityCheckFailed) : nil
        return merged
    }

    /// Labels that indicate a document even if the analyzer did not flag one. Only names Vision knows (`KnownLabelTests`): `paper`,
    /// `letter`, `text`, `menu` and `invoice`, here until E30-149, are none of them and never came (Z429).
    static let documentLabels: Set<String> = ["document", "receipt", "printed_page", "envelope", "ticket"]

    /// Speed-up 5: full text recognition only for screenshots and document-like images.
    public func needsTextRecognition(for asset: AssetSnapshot) -> Bool {
        if asset.kind == .video { return false }
        return asset.isScreenshotLike || isDocumentLike || hasTraceOfPaper
    }

    /// Too little of a paper to be one, enough to read what it says before it may be a cover: a ticket held up before a sight shows a name
    /// and a code (Z785). Of 4,995 free travel photos 537 are read with it instead of 502 (30.12.2026); a trace of `document` alone, below
    /// 0.3, would add 72 more.
    var hasTraceOfPaper: Bool {
        labels.contains {
            Self.cardLabels.contains($0.identifier) || Self.documentLabels.contains($0.identifier) && ($0.identifier != "document" || $0.confidence >= 0.3)
        }
    }

    /// The image is a document, receipt, card, ticket or other utility picture rather than a
    /// memorable photo. Its text is read. Whether it is a poor preview or cover says `isPaper`.
    public var isDocumentLike: Bool {
        if looksLikeDocument { return true }
        // A photographed letter, receipt or whiteboard the labels missed: Vision's utility
        // flag finds documents the label list alone does not.
        if isUtility == true { return true }
        return labels.contains { Self.documentLabels.contains($0.identifier) && $0.confidence >= 0.5 }
    }

    /// Bank cards, passports and cheques: at any confidence kept, the picture is a paper.
    static let cardLabels: Set<String> = ["credit_card", "passport", "checkbook"]

    /// Covers, previews and the film pass it over as a receipt, a document or a sign (`AssetFacts.looksLikeDocument`, E30-149).
    /// `isDocumentLike` said so of 60 in 1,000 good travel photos, most of them for Vision's utility flag alone. The learned rule
    /// weighs that flag with the labels and the aesthetics score: 24 in 1,000. It only takes a photo from the papers once the text of its
    /// original is read (`textRead`), never one with a label of a document or a card. Without one of Vision's two answers, or without any label
    /// (not asked for while "Themen" and "Dokumente" are off), the rule has too little to go by, and `isDocumentLike` counts.
    public func isPaper(textRead: Bool) -> Bool {
        if looksLikeDocument || !textRead && (isDocumentLike || hasTraceOfPaper) { return true }
        guard let isUtility, let aestheticsScore, aestheticsScore.isFinite, !labels.isEmpty else { return isDocumentLike }
        // A picture Vision calls useful rather than memorable and that may be a document at all is one, whatever the rule makes of the table
        // it lies on (Z596): a card on a desk with `document` 0.15 beside the furniture. 3 in 2,998 free travel photos.
        let enough = isUtility ? 0 : 0.5
        return labels.contains { Self.cardLabels.contains($0.identifier) || Self.documentLabels.contains($0.identifier) && $0.confidence >= enough }
            || AlbumRule.learned.isPaper(labels.map { ($0.identifier, $0.confidence) }, isUtility: isUtility, aestheticsScore: aestheticsScore)
    }
}

/// Failed reads of a photo that only needed its labels (`ContentAnalysisRequest.labelsOnly`),
/// stored apart from its content result (kind "labels"), which stays exactly as it was. Counted
/// and spaced like `ContentAnalysis.failedAttempts`: given up for its labels after
/// `ContentAnalysis.maxFailedAttempts` runs, at least `ContentAnalysis.retrySpacing` apart.
public struct LabelAttempts: Hashable, Sendable, Codable {
    public var failedAttempts: Int
    public var lastAttempt: Date
    public init(failedAttempts: Int, lastAttempt: Date) {
        self.failedAttempts = failedAttempts
        self.lastAttempt = lastAttempt
    }

    public func isDueForRetry(now: Date) -> Bool {
        now.timeIntervalSince(lastAttempt) >= ContentAnalysis.retrySpacing
    }
}

public struct ContentAnalysisRequest: Hashable, Sendable {
    public var classify = true
    public var detectFaces = false
    public var detectAnimals = true
    public var featurePrint = true
    public init(classify: Bool = true, detectFaces: Bool = false, detectAnimals: Bool = true, featurePrint: Bool = true) {
        self.classify = classify
        self.detectFaces = detectFaces
        self.detectAnimals = detectAnimals
        self.featurePrint = featurePrint
    }

    /// Only the image labels: for photos analysed while "Themen" and "Dokumente" were off,
    /// once one of them is turned on (the rest of their result stays).
    public static let labelsOnly = ContentAnalysisRequest(classify: true, detectFaces: false, detectAnimals: false, featurePrint: false)
}

/// Recognized text of a screenshot or document.
public struct TextAnalysis: Hashable, Sendable, Codable {
    /// A code stands on the picture that nobody can read, or the look for codes failed.
    public enum OpenCode: String, Hashable, Sendable, Codable { case unread, checkFailed }

    public var text: String
    public var barcodePayloads: [String]
    /// What the look for codes left open (Z595). Only for the analysis of the moment, like the payloads: `nil` in every stored result.
    public var openCode: OpenCode?
    public var source: AnalysisImageSource
    public init(text: String, barcodePayloads: [String] = [], openCode: OpenCode? = nil, source: AnalysisImageSource) {
        self.text = text
        self.barcodePayloads = barcodePayloads
        self.openCode = openCode
        self.source = source
    }

    /// `codes`: what each code on the picture says, `nil` for one nobody can read; `nil` when the look for codes failed.
    public init(text: String, codes: [String?]?, source: AnalysisImageSource) {
        let openCode: OpenCode? = if let codes { codes.contains(nil) ? .unread : nil } else { .checkFailed }
        self.init(text: text, barcodePayloads: (codes ?? []).compactMap(\.self), openCode: openCode, source: source)
    }
}

/// What an analyzer throws when the photo itself is the problem. Any other error (Vision or
/// the system failing, e.g. no access to the graphics hardware in the background) says
/// nothing about the photo: the pipeline does not count it against the photo while every
/// photo fails the same way.
public enum AnalysisError: Error, Equatable, Sendable {
    /// The original is only in iCloud and downloading is not allowed right now.
    case originalNotAvailable
    /// The asset vanished or cannot be decoded.
    case unreadable
}

public protocol ContentAnalyzing: Sendable {
    func analyzeContent(_ asset: AssetSnapshot, request: ContentAnalysisRequest) async throws -> ContentAnalysis
    /// Reads text from the best available image. Throws `AnalysisError.originalNotAvailable`
    /// when the original would have to be downloaded and `allowNetwork` is false.
    func recognizeText(_ asset: AssetSnapshot, allowNetwork: Bool) async throws -> TextAnalysis
    /// Whether nothing at all stands on the photo, no text and no code, as far as its small preview on the iPhone shows. Reads
    /// that preview only, never the original and never from iCloud; throws `AnalysisError.unreadable` when there is none.
    func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool
    /// The next few photos the content stage will look at, so their previews can be loaded
    /// ahead while the current ones are analysed. A hint; nothing depends on it.
    func willAnalyze(_ upcoming: [AssetSnapshot]) async
    /// The image step of a run ended (done, paused, cancelled or failed): what `willAnalyze`
    /// started is stopped.
    func contentEnded()
}

extension ContentAnalyzing {
    /// An analyzer that cannot look at previews: the photo stays hidden.
    public func previewShowsNoText(_ asset: AssetSnapshot) async throws -> Bool { throw AnalysisError.unreadable }
    public func willAnalyze(_ upcoming: [AssetSnapshot]) async {}
    public func contentEnded() {}
}

public enum PauseReason: String, Sendable, Codable {
    case userPaused, thermal, lowPower, batteryLow, timeBudget, accessRevoked
}

/// How a run in the app reacts to the device. First device test 15.11.: a warm iPhone ended
/// the analysis for good and nothing started it again ("bricht die Suche ab").
public enum AnalysisPace: Sendable, Equatable {
    /// Full speed.
    case normal
    /// Warm: a short break after every photo, so the device cools down while the run goes on.
    case gentle
    /// Too hot or the battery nearly empty: the run waits and goes on by itself.
    case wait(PauseReason)
    /// The run ends here; a later run goes on from the same place.
    case stop(PauseReason)
}

/// What the device reports (ProcessInfo, UIDevice), and the rules that turn it into a pause
/// or a pace. Kept apart from UIKit so every combination is tested.
public struct DeviceState: Sendable, Equatable {
    /// `ProcessInfo.ThermalState`, in the same order.
    public enum Thermal: Int, Sendable, Comparable {
        case nominal, fair, serious, critical
        public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    public var thermal: Thermal
    /// 0…1; `nil` when unknown (UIDevice says -1, e.g. in the simulator).
    public var batteryLevel: Double?
    /// Charging or full: on power.
    public var isCharging: Bool
    public var isLowPowerMode: Bool

    public init(thermal: Thermal = .nominal, batteryLevel: Double? = nil, isCharging: Bool = false, isLowPowerMode: Bool = false) {
        self.thermal = thermal
        self.batteryLevel = batteryLevel
        self.isCharging = isCharging
        self.isLowPowerMode = isLowPowerMode
    }

    /// Below this level, without power, the overnight refinement does not run.
    public static let refinementBatteryFloor = 0.2
    /// Below this level, without power, a run in the app waits until the phone is charged.
    public static let appBatteryFloor = 0.1

    private func isBelow(_ floor: Double) -> Bool {
        guard !isCharging, let batteryLevel else { return false }
        return batteryLevel < floor
    }

    /// The overnight refinement (nobody waits for it): any of these ends it until the next
    /// charging window.
    public var refinementPauseReason: PauseReason? {
        if thermal >= .serious { return .thermal }
        if isLowPowerMode && !isCharging { return .lowPower }
        if isBelow(Self.refinementBatteryFloor) { return .batteryLow }
        return nil
    }

    /// A run in the app (the user started it or waits for it): very warm only slows it down,
    /// too hot or a nearly empty battery make it wait, and it goes on by itself. Low Power
    /// Mode does not stop it; iOS already runs the phone slower then. First device test 15.11.:
    /// a warm iPhone ended the analysis for good and nothing started it again.
    public var appPace: AnalysisPace {
        if thermal == .critical { return .wait(.thermal) }
        if isBelow(Self.appBatteryFloor) { return .wait(.batteryLow) }
        if thermal == .serious { return .gentle }
        return .normal
    }

    /// Why a run in the app goes slower than usual, said on the card under the count, so a
    /// finish time that moves later is explained (progress display T13). Only while the run
    /// does not wait (`appPace` is not `.wait`).
    public var slowerReason: SlowReason? {
        if case .wait = appPace { return nil }
        if thermal == .serious { return .warm }
        if isLowPowerMode { return .lowPower }
        return nil
    }
}

/// See `DeviceState.slowerReason`.
public enum SlowReason: String, Sendable, Codable {
    /// "Langsamer, weil dein iPhone warm ist"
    case warm
    /// "Langsamer, weil der Stromsparmodus an ist"
    case lowPower
}

/// Device conditions (thermal state, power, network). Implemented with ProcessInfo,
/// UIDevice and NWPathMonitor in the app.
public protocol AnalysisConditions: Sendable {
    /// The overnight refinement: any reason ends the run until the next charging window.
    func pauseReason() async -> PauseReason?
    /// Runs in the app (the user waits for them): slow down or wait, but do not end.
    func pace() async -> AnalysisPace
    func isOnWiFi() async -> Bool
}

extension AnalysisConditions {
    /// Without a rule of its own, a reason ends a run in the app too.
    public func pace() async -> AnalysisPace {
        if let reason = await pauseReason() { return .stop(reason) }
        return .normal
    }
}
