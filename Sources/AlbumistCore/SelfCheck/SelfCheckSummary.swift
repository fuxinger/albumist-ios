import Foundation

/// What the settings show of the self-check (A157): its state in one line, the five things Albumist checks with a tick
/// only where it really looked, and the hints worth a look by the user. Made from the stored numbers alone; the words are
/// in the app.
public struct SelfCheckSummary: Hashable, Sendable {
    /// The five lines of „Das prüft Albumist“; every rule belongs to exactly one.
    public enum Topic: String, Hashable, Sendable, CaseIterable {
        case noTripIsLost, noPhotoInTwoTrips, detailsFit, sameNumberEverywhere, sameAgain

        /// The rules of the line. The first one decides whether the line applies at all (`Mark.doesNotApply`).
        public var kinds: [SelfCheckKind] {
            switch self {
            case .noTripIsLost: [.tripWithoutAlbum, .tripWithoutPlaceName, .tripAlbumLacksPhotos, .suggestionWithoutPhotos,
                                 .suggestionWithUnknownPhotos, .matchWithUnknownAlbum, .standInLacksPhotos, .countedTripIsNoSuggestion]
            case .noPhotoInTwoTrips: [.photosInTwoTrips]
            case .detailsFit: [.datesDoNotFit, .coverIsNoneOfItsPhotos, .numbersDoNotFit, .folderDoesNotFit, .sameNameTwice]
            case .sameNumberEverywhere: [.sortedListDiffers, .unsortedListDiffers, .searchDiffers, .ignoredListDiffers, .photosDoNotAddUp]
            case .sameAgain: [.tripsChangeWithMidnight, .tripsChangeInAnotherWorld, .tripsChangeWithTheOrder, .tripsChangeWithEveryPhotoTwice,
                              .secondRunDiffers]
            }
        }
    }

    /// The sign in front of a line. A line that was not looked at never gets a tick.
    public enum Mark: Hashable, Sendable {
        case fine
        case fault
        /// Not looked at yet; `atNight`: its turn comes on power.
        case open(atNight: Bool)
        /// Cannot be checked with these settings: trips are off, or only a part of the library is analysed.
        case doesNotApply(SelfCheckKind.Skip)
    }

    public enum State: Hashable, Sendable {
        /// No pass yet.
        case notChecked
        /// Every line that applies has its tick.
        case fine
        /// Nothing found, and a line is still open.
        case fineSoFar
        case hints(Int)
        /// Albumist broke one of its rules. Goes before the hints: they may come from the same fault.
        case fault
    }

    /// A trip in which something could be wrong, with its strongest reason.
    public struct Hint: Hashable, Sendable, Identifiable {
        /// The id of its suggestion.
        public let id: AlbumistID
        public let reason: SelfCheckKind

        public init(id: AlbumistID, reason: SelfCheckKind) {
            self.id = id
            self.reason = reason
        }
    }

    /// What the user answered with „Stimmt“: these hints do not come back.
    public struct Confirmed: Hashable, Sendable, Codable {
        public var trips: Set<AlbumistID> = []
        /// Photos dated in the future.
        public var photos: Set<AssetID> = []

        public init() {}

        /// Without the answers of `other`: what „Stimmt“ just added, and „Rückgängig“ after it.
        public func minus(_ other: Confirmed) -> Confirmed {
            var rest = self
            rest.trips.subtract(other.trips)
            rest.photos.subtract(other.photos)
            return rest
        }
    }

    /// The reasons for a hint at a trip, the strongest first.
    public static let reasons: [SelfCheckKind] = [.jumpOnOneDay, .farDayTripBetweenPhotosAtHome, .photosAtHomeDuringTrip]

    public private(set) var marks: [Topic: Mark] = [:]
    /// The trips worth a look, in the order of `offered`.
    public private(set) var trips: [Hint] = []
    /// Photos dated in the future: one hint for all of them.
    public private(set) var futurePhotos: Set<AssetID> = []
    /// When Albumist last looked; nil before the first pass.
    public private(set) var checked: Date?
    public private(set) var state = State.notChecked

    /// - Parameters:
    ///   - offered: the trips the user still sees as suggestions, in the order of the page. One they declined or made an
    ///     album of is decided and no hint any more.
    ///   - futurePhotos: the photos dated after their analysis (`ProposalSnapshot.datedAfterwards`), as they are now.
    public init(_ record: SelfCheckRecord, confirmed: Confirmed = Confirmed(), offered: [AlbumistID] = [], futurePhotos: Set<AssetID> = []) {
        for topic in Topic.allCases { marks[topic] = Self.mark(of: topic, in: record) }
        guard let last = record.afterRun else { return }
        checked = [last.date, record.atNight?.date].compactMap(\.self).max()
        var reason: [AlbumistID: SelfCheckKind] = [:]
        for kind in Self.reasons where record.isCurrent(kind) {
            for id in record[kind].subjects where reason[id] == nil { reason[id] = kind }
        }
        trips = offered.filter { !confirmed.trips.contains($0) }.compactMap { id in reason[id].map { Hint(id: id, reason: $0) } }
        if record.isCurrent(.datedAfterTheAnalysis), record[.datedAfterTheAnalysis].count ?? 0 > 0 {
            self.futurePhotos = futurePhotos.subtracting(confirmed.photos)
        }
        if marks.values.contains(.fault) {
            state = .fault
        } else if hints > 0 {
            state = .hints(hints)
        } else {
            state = isStillOpen ? .fineSoFar : .fine
        }
    }

    /// Whether a line waits for its turn: nothing can be said of all of them yet.
    public var isStillOpen: Bool { marks.values.contains { if case .open = $0 { true } else { false } } }

    /// Whether every line has its tick; only then may one tick stand for all of them („Alles andere ist in Ordnung“).
    public var everyLineHasItsTick: Bool { marks.values.allSatisfy { $0 == .fine } }

    /// How many rows of the page want a look: what the number in „2 Hinweise“ counts.
    public var hints: Int { trips.count + (futurePhotos.isEmpty ? 0 : 1) }

    private static func mark(of topic: Topic, in record: SelfCheckRecord) -> Mark {
        let kinds = topic.kinds
        // A fault stays until the rule was looked at again and holds.
        if kinds.contains(where: { record.isCurrent($0) && (record[$0].count ?? 0) > 0 }) { return .fault }
        func isFine(_ kind: SelfCheckKind) -> Bool { record.isCurrent(kind) && record[kind].count == 0 && record[kind].skipped == nil }
        func cannotBeChecked(_ kind: SelfCheckKind) -> SelfCheckKind.Skip? {
            record[kind].skipped.flatMap { [.tripsOff, .partOfTheLibrary].contains($0) ? $0 : nil }
        }
        if topic == .sameAgain {
            // The night says it of its own time only: with trips on again since, the line waits for the next one.
            if let why = kinds.first.flatMap(cannotBeChecked), cannotBeChecked(.tripWithoutAlbum) == why { return .doesNotApply(why) }
            // Either of the two: a second analysis of the same library, or the trips found again at night. With a home at an
            // airport no night can turn the world (`SelfCheckDetection.NothingToCompare`), and the other changes were looked at.
            let night = kinds.filter { $0.isAtNight && record[$0].skipped != .notWithThisLibrary }
            return isFine(.secondRunDiffers) || !night.isEmpty && night.allSatisfy(isFine) ? .fine : .open(atNight: true)
        }
        if let why = kinds.first.flatMap(cannotBeChecked) { return .doesNotApply(why) }
        return kinds.allSatisfy { isFine($0) || cannotBeChecked($0) != nil } ? .fine : .open(atNight: false)
    }
}
