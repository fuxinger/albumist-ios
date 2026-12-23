import Foundation
import AlbumistCore
import AlbumistMap

/// What the self-check after a run looks at (A157): the result as the app shows it, taken together right after the
/// overview was refreshed, so nothing is read a second time and no view can have moved on in between.
public struct SelfCheckInput: Sendable {
    /// All photos of the library.
    public var facts: [AssetFacts]
    public var snapshot: ProposalSnapshot
    /// The trips the analysis stored (`AnalysisPipeline.storedTrips`).
    public var trips: [Trip]
    /// The user's albums as the analysis matched them.
    public var inventory: CollectionInventory
    public var states: [AssetID: AssetOrganizationState]
    /// The ring's numbers and the photos it leaves out, as shown.
    public var progress: OrganizationStatusResolver.Progress
    public var leftOut: LibraryStatus.LeftOut
    /// Photos in the chosen part of the library (`DerivedLibraryStatus.photos`).
    public var photos: Int
    public var travelCount: TravelCount
    public var settings: OrganizationSettings
    public var overrides: OverrideSet
    /// Suggestions kept as the user chose them (`HeldSuggestions`, and those of an early set the user decided on): they may
    /// differ from today's trips on purpose.
    public var kept: Set<AlbumistID>
    /// The calendar with the home time zone.
    public var calendar: Calendar

    public init(facts: [AssetFacts], snapshot: ProposalSnapshot, trips: [Trip], inventory: CollectionInventory,
                states: [AssetID: AssetOrganizationState], progress: OrganizationStatusResolver.Progress, leftOut: LibraryStatus.LeftOut,
                photos: Int, travelCount: TravelCount, settings: OrganizationSettings, overrides: OverrideSet = OverrideSet(),
                kept: Set<AlbumistID> = [], calendar: Calendar = .albumistDefault) {
        self.facts = facts
        self.snapshot = snapshot
        self.trips = trips
        self.inventory = inventory
        self.states = states
        self.progress = progress
        self.leftOut = leftOut
        self.photos = photos
        self.travelCount = travelCount
        self.settings = settings
        self.overrides = overrides
        self.kept = kept
        self.calendar = calendar
    }

    /// From one refresh of the overview.
    public init(_ library: DerivedLibrary, snapshot: ProposalSnapshot, settings: OrganizationSettings, kept: Set<AlbumistID> = [],
                calendar: Calendar = .albumistDefault) {
        self.init(facts: library.facts, snapshot: snapshot, trips: library.trips, inventory: library.inventory, states: library.status.states,
                  progress: library.status.progress, leftOut: library.status.leftOut, photos: library.status.photos,
                  travelCount: library.travelCount, settings: settings, overrides: library.overrides, kept: kept, calendar: calendar)
    }

    var scope: OrganizationScope { snapshot.scope }
}
