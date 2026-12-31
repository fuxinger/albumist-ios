#if ALBUMIST_OWNER
import Foundation
import AlbumistCore
import AlbumistEngine

/// What the report is made from: the library as the app read and worked it out, everything of one moment.
struct OwnerLibrary: Sendable {
    var facts: [AssetFacts]
    var snapshot: ProposalSnapshot?
    var overrides: [UserOverride] = []
    var corrections = TripCorrections()
    var answers = RecurringPlaceAnswers()
    var regular: [RegularPlace] = []
    var home = HomeSettings()
    var detectedHome: GeoCoordinate?
    var settings = OrganizationSettings()
    var scope: OrganizationScope = .all
    /// The names the user gave suggestions: only how many.
    var renamed = 0
    /// The user's albums: only how many.
    var albums = 0
    /// The numbers the screens show, by name.
    var numbers: [OwnerReport.Count] = []
}

/// The photos and suggestions of the report by their numbers.
struct OwnerNumbers {
    /// The photos in the order of time, the ones without a date last.
    let photos: [AssetFacts]
    private let photoNumbers: [AssetID: Int]
    let suggestions: [(proposal: AlbumProposal, isDeclined: Bool)]
    private let suggestionNumbers: [AlbumistID: Int]

    init(_ library: OwnerLibrary) {
        // The same library gives the same numbers whatever order it was read in; of two photos of one second the identifier decides.
        photos = library.facts.sorted {
            let a = $0.asset.creationDate ?? .distantFuture, b = $1.asset.creationDate ?? .distantFuture
            return a == b ? $0.id < $1.id : a < b
        }
        photoNumbers = Dictionary(photos.enumerated().map { ($1.id, $0 + 1) }, uniquingKeysWith: { first, _ in first })
        let open = library.snapshot?.proposals ?? [], declined = library.snapshot?.dismissed ?? []
        suggestions = (open.map { ($0, false) } + declined.map { ($0, true) }).filter { Self.kind(of: $0.0.kind) != nil }
            .sorted { Self.isBefore($0.0, $1.0) }
        suggestionNumbers = Dictionary(suggestions.enumerated().map { ($1.proposal.id, $0 + 1) }, uniquingKeysWith: { first, _ in first })
    }

    func number(of photo: AssetID) -> Int? { photoNumbers[photo] }
    func number(of suggestion: AlbumistID) -> Int? { suggestionNumbers[suggestion] }
    func numbers(of photos: some Sequence<AssetID>) -> [Int] { photos.compactMap { photoNumbers[$0] }.sorted() }

    /// The suggestions named one by one: those that follow from time and place. nil: only counted (`Shown.others`), as their photos
    /// would say what is on them.
    static func kind(of kind: ProposalKind) -> String? {
        switch kind {
        case .trip: "trip"
        case .placeCollection: "place"
        case .frequentPlace: "often"
        default: nil
        }
    }

    private static func isBefore(_ a: AlbumProposal, _ b: AlbumProposal) -> Bool {
        let days = (a.dateRange?.start ?? .distantFuture, b.dateRange?.start ?? .distantFuture)
        return days.0 == days.1 ? (kind(of: a.kind) ?? "", a.id.rawValue) < (kind(of: b.kind) ?? "", b.id.rawValue) : days.0 < days.1
    }
}

extension OwnerReport {
    /// `checks` and `diagnosis` as the caller made them; their suggestions already are numbers (`OwnerNumbers`).
    init(_ library: OwnerLibrary, numbers: OwnerNumbers, checks: [CheckResult], countries: OwnerCountries, films: [Film] = [], screens: [Screen] = [],
         pictures: [Picture] = [], diagnosis: [String], app: App, made: Date) {
        self.init(made: made, app: app, library: Library(library, numbers), decisions: Decisions(library, numbers),
                  shown: Shown(library, numbers), checks: checks + countries.checks, countries: countries.countries, borders: countries.borders,
                  waters: countries.waters, films: films.isEmpty ? nil : films, screens: screens.isEmpty ? nil : screens,
                  pictures: pictures.isEmpty ? nil : pictures, diagnosis: diagnosis + countries.lines)
    }
}

extension OwnerReport.Library {
    init(_ library: OwnerLibrary, _ numbers: OwnerNumbers) {
        let overrides = OverrideSet(library.overrides), instants = ISO8601DateFormatter()
        var bursts: [String: Int] = [:]
        let assets = numbers.photos.enumerated().map { index, facts in
            let asset = facts.asset
            let burst = asset.burstIdentifier.map { id in
                if let known = bursts[id] { return known }
                bursts[id] = bursts.count + 1
                return bursts.count
            }
            let also = OwnerReport.Photo.otherKinds(of: facts)
            return OwnerReport.Photo(
                id: "f\(index + 1)", kind: OwnerReport.Photo.kind(of: asset.kind), subtypes: OwnerReport.Photo.subtypes(of: asset.subtypes),
                also: also.isEmpty ? nil : also, capturedAt: asset.creationDate.map(instants.string), clock: facts.timeZone?.identifier,
                location: OwnerReport.Place(facts), burst: burst, ignored: overrides.isIgnored(facts.id), excluded: overrides.isExcluded(facts.id)
            )
        }
        self.init(assets: assets, settings: .init(library.settings, scope: library.scope))
    }
}

extension OwnerReport.Photo {
    static func kind(of kind: MediaKind) -> String {
        switch kind {
        case .image: "photo"
        case .video: "video"
        case .audio, .unknown: "other"
        }
    }

    static func subtypes(of subtypes: MediaSubtypes) -> [String] {
        [(MediaSubtypes.screenshot, "screenshot"), (.livePhoto, "live"), (.screenRecording, "screen_recording")]
            .filter { subtypes.contains($0.0) }.map(\.1)
    }

    static func otherKinds(of facts: AssetFacts) -> [String] {
        let kinds: [(MediaSubtypes, String)] = [
            (.panorama, "panorama"), (.hdr, "hdr"), (.depthEffect, "depth"), (.slowMotion, "slow_motion"), (.timelapse, "timelapse"),
            (.streamed, "streamed"), (.spatial, "spatial"), (.cinematic, "cinematic"), (.raw, "raw"),
        ]
        return kinds.filter { facts.asset.subtypes.contains($0.0) }.map(\.1) + (facts.isForwarded ? ["forwarded"] : [])
    }
}

extension OwnerReport.Place {
    /// The place of a photo; its names only as the map service gave them, never one the user gave or one guessed from the picture.
    init?(_ facts: AssetFacts) {
        guard let location = facts.asset.location, location.latitude.isFinite, location.longitude.isFinite else { return nil }
        let named = facts.placeSource == .gpsReverseGeocoded ? facts.place : nil
        self.init(lat: OwnerReport.Point.rounded(location.latitude), lon: OwnerReport.Point.rounded(location.longitude),
                  accuracy: facts.asset.locationAccuracy.flatMap { $0.isFinite ? $0.rounded() : nil },
                  city: named?.locality, country: named?.isoCountryCode ?? named?.country, timezone: named?.timeZoneIdentifier)
    }
}

extension OwnerReport.Point {
    init(_ place: GeoCoordinate) {
        self.init(lat: Self.rounded(place.latitude), lon: Self.rounded(place.longitude))
    }

    /// To a tenth of a metre.
    static func rounded(_ degrees: Double) -> Double { (degrees * 1_000_000).rounded() / 1_000_000 }
}

extension OwnerReport.Settings {
    init(_ settings: OrganizationSettings, scope: OrganizationScope) {
        let areas: [(OrganizationArea, String)] = [(.trips, "trips"), (.places, "cities"), (.chronology, "months")]
        var year: Int?
        if case .year(let chosen) = scope { year = chosen }
        self.init(scopeYear: year, trips: settings.enabledAreas.contains(.trips),
                  cities: settings.enabledAreas.contains(.places) && settings.places.includesCities,
                  months: settings.enabledAreas.contains(.chronology) && settings.chronology.levels.contains(.month),
                  homeAlbum: settings.frequentPlaces.suggestHome,
                  mainAreas: areas.filter { settings.primaryAreas.contains($0.0) }.map(\.1))
    }
}

extension OwnerReport.Decisions {
    init(_ library: OwnerLibrary, _ numbers: OwnerNumbers) {
        let home = library.home
        var takenOut: [AlbumistID: [Int]] = [:], declined = Set<AlbumistID>()
        for override in library.overrides {
            switch (override.scope, override.decision) {
            case (.assetInSource(let photo, let suggestion), .neverAdd):
                if let number = numbers.number(of: photo) { takenOut[suggestion, default: []].append(number) }
            case (.source(let suggestion), .rejectProposal), (.source(let suggestion), .doNotRecreateAlbum): declined.insert(suggestion)
            default: break
            }
        }
        let known = declined.compactMap(numbers.number(of:)).sorted()
        self.init(
            home: .init(mode: home.currentMode.rawValue, place: home.confirmed.map { .init($0.center) }, since: home.confirmedFrom,
                        former: home.former.map { .init(place: .init($0.place.center), from: $0.from, until: $0.until) },
                        detected: library.detectedHome.map { .init($0) }, regular: library.regular.map { place in
                            .init(place: .init(place.center), times: place.times.map { .init(start: $0.start, end: $0.end) },
                                  answered: library.answers.answer(near: place.center)?.oftenHere)
                        }),
            answers: library.answers.places.map { .init(place: .init($0.center), oftenHere: $0.oftenHere) },
            breaks: library.corrections.forcedBreaks.sorted(),
            joins: library.corrections.forcedJoins.map { .init(start: $0.start, end: $0.end) }.sorted { $0.start < $1.start },
            takenOutOfTrips: numbers.numbers(of: library.corrections.excludedAssets),
            takenOut: takenOut.map { .init(suggestion: numbers.number(of: $0.key), photos: $0.value.sorted()) }
                .sorted { ($0.suggestion ?? .max, $0.photos.first ?? 0) < ($1.suggestion ?? .max, $1.photos.first ?? 0) },
            declined: known, declinedGone: declined.count - known.count, renamed: library.renamed, albums: library.albums
        )
    }
}

extension OwnerReport.Shown {
    init(_ library: OwnerLibrary, _ numbers: OwnerNumbers) {
        let matches = library.snapshot?.matches ?? [:]
        let named = numbers.suggestions.enumerated().map { index, entry in
            let proposal = entry.proposal
            return OwnerReport.Suggestion(
                number: index + 1, kind: OwnerNumbers.kind(of: proposal.kind) ?? "", state: entry.isDeclined ? "declined" : "open",
                match: matches[proposal.id].map { "\($0.status)" }, photos: numbers.numbers(of: proposal.assetIDs),
                maybe: numbers.numbers(of: proposal.optionalAssetIDs), cover: proposal.coverAssetID.flatMap(numbers.number(of:)),
                start: proposal.dateRange?.start, end: proposal.dateRange?.end
            )
        }
        let others = Dictionary(grouping: (library.snapshot?.proposals ?? []).filter { OwnerNumbers.kind(of: $0.kind) == nil }, by: \.kind.area)
        self.init(suggestions: named, others: others.map { .init(name: $0.key.rawValue, count: $0.value.count) }.sorted { $0.name < $1.name },
                  numbers: library.numbers)
    }
}
#endif
