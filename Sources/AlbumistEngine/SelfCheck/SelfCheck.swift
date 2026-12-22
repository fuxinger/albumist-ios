import Foundation
import AlbumistCore
import AlbumistMap

/// The self-check after a complete run (A157): S1 to S5 and V1 to V4 on the result as the app shows it. S6 (a second
/// analysis) and N1, N2 (the night) come from `AnalysisPipeline+SelfCheck`.
public enum SelfCheck {
    /// The kinds of the pass after a run, S6 among them.
    public static let afterRun = SelfCheckKind.allCases.filter { !$0.isAtNight }

    /// Looks at everything but S6; nil once `stop` says so (a new run begins: its result is another one).
    /// Each part goes once through the photos or the suggestions, never photos times suggestions.
    public static func findings(in input: SelfCheckInput, stoppingWhen stop: () -> Bool = { false }) -> SelfCheckFindings? {
        var found = SelfCheckFindings()
        for part in [suggestions, trips, views, suspicions] {
            if stop() { return nil }
            part(input, &found)
        }
        return stop() ? nil : found
    }

    // MARK: The suggestions

    private static func suggestions(_ input: SelfCheckInput, _ found: inout SelfCheckFindings) {
        let snapshot = input.snapshot
        // Without trips there are none to share a photo: nothing was checked, so no zero that would earn a tick.
        if input.settings.enabledAreas.contains(.trips) {
            found.note(.photosInTwoTrips, at: SelfCheckRules.tripsSharingPhotos(snapshot, kept: input.kept))
        } else {
            found.skip([.photosInTwoTrips], .tripsOff)
        }
        found.note(.suggestionWithoutPhotos, at: SelfCheckRules.suggestionsWithoutPhotos(snapshot))
        found.note(.suggestionWithUnknownPhotos, at: SelfCheckRules.suggestionsWithUnknownPhotos(snapshot, library: Set(input.facts.map(\.id))))
        found.note(.matchWithUnknownAlbum, at: SelfCheckRules.matchesWithUnknownAlbums(snapshot, inventory: input.inventory))
        found.note(.standInLacksPhotos, at: SelfCheckRules.standInsLackingPhotos(snapshot, kept: input.kept).map(\.standIn.suggestion))
        // Each group once, by its second suggestion: two of one name are one finding.
        found.note(.sameNameTwice, at: SelfCheckRules.sameNames(snapshot).flatMap { $0.map(\.id).sorted { $0.rawValue < $1.rawValue }.dropFirst() })
    }

    // MARK: The trips

    private static func trips(_ input: SelfCheckInput, _ found: inout SelfCheckFindings) {
        let misfitKinds: [SelfCheckKind] = [.datesDoNotFit, .coverIsNoneOfItsPhotos, .numbersDoNotFit, .folderDoesNotFit]
        let gapKinds: [SelfCheckKind] = [.tripWithoutAlbum, .tripWithoutPlaceName, .tripAlbumLacksPhotos]
        guard input.settings.enabledAreas.contains(.trips) else { return found.skip(gapKinds + misfitKinds, .tripsOff) }
        // The trips of a year or an album are not all of them.
        if input.scope == .all {
            let gaps = SelfCheckRules.tripsWithoutAlbum(input.snapshot, trips: input.trips, facts: input.facts, settings: input.settings.trips,
                                                        overrides: input.overrides, kept: input.kept)
            let without = gaps.filter { $0.album == nil }
            found.note(.tripWithoutAlbum, at: without.filter(\.hasPlaceName).map(\.trip.id))
            found.note(.tripWithoutPlaceName, at: without.filter { !$0.hasPlaceName }.map(\.trip.id))
            found.note(.tripAlbumLacksPhotos, at: gaps.filter { $0.album != nil }.map(\.trip.id))
        } else {
            found.skip(gapKinds, .partOfTheLibrary)
        }
        let suggested = input.snapshot.proposals.filter { $0.kind == .trip && !input.kept.contains($0.id) }
        let members = suggested.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
        var dates: [AssetID: Date] = [:], inCountry = Set<AssetID>()
        for f in input.facts where members.contains(f.id) {
            dates[f.id] = f.asset.creationDate
            // As the folder is made: from the photos of the analysed part the user neither ignored nor excluded.
            guard f.gpsPlace?.name(at: .country)?.isEmpty == false, !input.overrides.isExcluded(f.id), !input.overrides.isIgnored(f.id),
                  !f.atHome, input.scope == .all || input.scope.includes(f, calendar: input.calendar) else { continue }
            inCountry.insert(f.id)
        }
        let folder = Labels(input.settings.titleLanguage).folder(for: .trips)
        var broken: [SelfCheckKind: [AlbumistID]] = [:]
        for trip in suggested {
            for misfit in SelfCheckRules.misfits(trip, dates: dates, namesCountry: !inCountry.isDisjoint(with: trip.assetIDs), tripsFolder: folder) {
                broken[misfit.kind, default: []].append(trip.id)
            }
        }
        for kind in misfitKinds { found.note(kind, at: broken[kind] ?? []) }
    }

    // MARK: The same number in every view

    private static func views(_ input: SelfCheckInput, _ found: inout SelfCheckFindings) {
        let resolver = OrganizationStatusResolver(primaryAreas: input.settings.primaryAreas)
        compare(SelfCheckViews.make(facts: input.facts, states: input.states, resolver: resolver, scope: input.scope, calendar: input.calendar),
                with: input, &found)
    }

    static func compare(_ views: SelfCheckViews, with input: SelfCheckInput, _ found: inout SelfCheckFindings) {
        let ring = input.progress
        found.note(.sortedListDiffers, count: abs(views.sorted - ring.fully))
        found.note(.unsortedListDiffers, count: abs(views.unsorted - (ring.total - ring.fully)))
        found.note(.searchDiffers, count: views.searchedOtherwise)
        found.note(.ignoredListDiffers, count: abs(views.ignored - ring.ignored))
        // „Alle N Fotos analysiert“: the ring and the photos it says it leaves out are every photo.
        let leftOut = SortedCountCard.NotCounted(progress: ring, leftOut: input.leftOut, countedAreas: input.settings.primaryAreas)
        found.note(.photosDoNotAddUp, count: abs(ring.total + leftOut.sum - input.photos))
        let suggested = MapInput.countedTrips(shown: input.snapshot.proposals, dismissed: input.snapshot.dismissed)
        found.note(.countedTripIsNoSuggestion, at: input.travelCount.trips.map(\.id).filter { !suggested.contains($0) })
    }

    // MARK: Suspicious cases

    private static func suspicions(_ input: SelfCheckInput, _ found: inout SelfCheckFindings) {
        let open = Set(input.snapshot.proposals.lazy.filter { $0.kind == .trip }.map(\.id))
        let trips = input.trips.filter { open.contains($0.id) }.sorted { $0.start < $1.start }
        let suspicions = SelfCheckSuspicions(facts: input.facts, trips: trips, zone: input.calendar.timeZone)
        var kinds: [SelfCheckKind: [AlbumistID]] = [:]
        for trip in trips {
            for kind in suspicions.kinds(of: trip) { kinds[kind, default: []].append(trip.id) }
        }
        let onTrips: [SelfCheckKind] = [.jumpOnOneDay, .farDayTripBetweenPhotosAtHome, .photosAtHomeDuringTrip]
        if input.settings.enabledAreas.contains(.trips) {
            for kind in onTrips { found.note(kind, at: kinds[kind] ?? []) }
        } else {
            found.skip(onTrips, .tripsOff)
        }
        found.note(.datedAfterTheAnalysis, count: input.snapshot.datedAfterwards.count)
        found.note(.placeWithoutCountry, count: input.facts.lazy.filter(\.countryOutOfReach).count)
        found.note(.implausiblePlace, count: input.facts.lazy.filter { $0.asset.location.map { !$0.isPlausible } ?? false }.count)
    }
}

/// What the lists, the search and the photo view say, counted without making them for the screen (S5, F8 of A148).
struct SelfCheckViews {
    /// The photos in „Sortiert“, „Nicht sortiert“ and „Ignoriert“, those of the analysed part.
    var sorted = 0
    var unsorted = 0
    var ignored = 0
    /// Photos the search finds as not sorted and the list does not hold, or the other way round.
    var searchedOtherwise = 0

    static func make(facts: [AssetFacts], states: [AssetID: AssetOrganizationState], resolver: OrganizationStatusResolver,
                     scope: OrganizationScope, calendar: Calendar) -> SelfCheckViews {
        var views = SelfCheckViews()
        guard let lists = LibraryBuckets.make(facts: facts, states: states, resolver: resolver, scope: scope, calendar: calendar) else {
            return views
        }
        let unsorted = Set(lists[.unorganized].map(\.id))
        views.sorted = lists[.organized].count
        views.unsorted = unsorted.count
        // An ignored photo stays in „Ignoriert“ wherever it is; the ring only sees the analysed part (`ringPart`).
        let ignored = Set(lists[.ignored].map(\.id))
        views.ignored = facts.lazy.filter { ignored.contains($0.id) && scope.includes($0, calendar: calendar) }.count
        let searched = LibraryStatus.searchStatuses(facts: facts, states: states, resolver: resolver, scope: scope, calendar: calendar)
        let open = Set(searched.filter { [.partiallyOrganized, .unorganized, .pending].contains($0.value) }.keys)
        views.searchedOtherwise = Self.apart(searched: open, listed: unsorted)
        return views
    }

    /// Photos only one of the two finds as not sorted.
    static func apart(searched: Set<AssetID>, listed: Set<AssetID>) -> Int { searched.symmetricDifference(listed).count }
}
