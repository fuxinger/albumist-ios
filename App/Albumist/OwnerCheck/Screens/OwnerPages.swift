#if ALBUMIST_OWNER
import SwiftUI
import AlbumistCore
import AlbumistMap

/// One page to open: its view, made anew for each look at it.
@MainActor
struct OwnerPage {
    var view: @MainActor () -> AnyView
    /// A page that plays by itself and tells its end: nothing to scroll or read, its pictures are measured until then.
    var plays: (@MainActor () -> (view: AnyView, isOver: @MainActor () -> Bool))?

    init(_ view: @escaping @MainActor () -> AnyView) { self.view = view }

    init(plays: @escaping @MainActor () -> (view: AnyView, isOver: @MainActor () -> Bool)) {
        (view, self.plays) = ({ AnyView(EmptyView()) }, plays)
    }
}

/// Which pages the app has with this library and how each is made: as the tabs and `AppScreen` make them.
@MainActor
enum OwnerPages {
    typealias Stop = OwnerScreen.Stop

    /// Every kind of page once first, then the long rows: the trips, the newest first, and the others.
    static func all(_ model: AppModel) -> [Stop] {
        let newest = model.proposals.sorted { ($0.dateRange?.start ?? .distantPast) > ($1.dateRange?.start ?? .distantPast) }
        let countries = model.travelCount.countryCodes.sorted()
        func row(_ page: OwnerScreen.Page, _ things: [String]) -> [Stop] { things.enumerated().map { .init(page: page, thing: $1, place: $0 + 1) } }
        let rows = [
            row(.trip, newest.filter { $0.kind == .trip }.map(\.id.rawValue)),
            row(.country, countries), row(.countryPhotos, countries),
            row(.suggestion, Array(newest.filter { $0.kind != .trip }.prefix(OwnerScreens.suggestions)).map(\.id.rawValue)),
            row(.album, Array(model.managedAlbums.prefix(OwnerScreens.albums)).map(\.albumID.rawValue)),
        ]
        let single: [OwnerScreen.Page] = [.start, .suggestions, .moreAlbums, .unsorted, .albums, .history, .search, .settings, .selfTest, .passport, .globe]
            + (model.hasJourney ? [.timeJourney] : [])
        return single.map { .init(page: $0) } + rows.flatMap { $0.prefix(1) } + rows.flatMap { $0.dropFirst() }
    }

    /// nil: it is not there any more.
    static func page(_ stop: Stop, _ model: AppModel) -> OwnerPage? {
        switch stop.page {
        case .timeJourney: return journey(model)
        case .trip where screen(stop, model) == nil, .suggestion where screen(stop, model) == nil: return nil
        default: break
        }
        // As `AlbumistApp` hands them to its first page.
        return OwnerPage { AnyView(view(stop, model).environment(model).environment(Purchases.shared)) }
    }

    @ViewBuilder private static func view(_ stop: Stop, _ model: AppModel) -> some View {
        switch stop.page {
        // A stack that is not on the screen: what the start page shows only once waits for the user.
        case .start: root { OverviewView().environment(Navigator()) }
        case .unsorted: root { LibraryView() }
        case .albums: root { AlbumsView() }
        case .search: root { SearchView(input: SearchInput()) }
        case .settings: root { SettingsView() }
        default: NavigationRoot(stack(on: screen(stop, model))) { Color.clear }
        }
    }

    private static func root(@ViewBuilder _ page: () -> some View) -> some View { NavigationRoot(quickCreate: true, root: page) }

    private static func stack(on screen: AppScreen?) -> Navigator {
        let navigator = Navigator()
        navigator.path = [screen].compactMap { $0 }
        return navigator
    }

    private static func screen(_ stop: Stop, _ model: AppModel) -> AppScreen? {
        switch stop.page {
        case .trip, .suggestion: model.proposals.first { $0.id.rawValue == stop.thing }.map { .proposal(ProposalRef($0)) }
        case .album: stop.thing.map { .album(CollectionID($0)) }
        case .country: .passport(PassportEntry(country: stop.thing))
        case .countryPhotos: stop.thing.map { .country(code: $0) }
        default: only(stop.page)
        }
    }

    /// The pages there is only one of.
    private static func only(_ page: OwnerScreen.Page) -> AppScreen? {
        switch page {
        case .suggestions: .proposals
        case .moreAlbums: .moreAlbums(withTrips: false)
        case .history: .history
        case .selfTest: .selfCheck
        case .passport: .passport(PassportEntry())
        case .globe: .world(WorldEntry())
        default: nil
        }
    }

    /// As „Zeitreise ansehen“ in the settings plays it; its line in the diagnostic report stays the one of the last time he watched it.
    private static func journey(_ model: AppModel) -> OwnerPage {
        OwnerPage(plays: {
            let show = TimeJourneyShow(.again), over = LockedBox(false)
            show.onEnd = { over.value = true }
            let view = TimeJourneyView(show: show).task { await model.fillJourney(show) }
            return (AnyView(view.environment(model).environment(Purchases.shared)), { over.value })
        })
    }

    /// What the app remembers of pages the user saw, as it was before.
    @MainActor
    struct Seen {
        private let stage = UserDefaults.standard.object(forKey: TravelStageDay.key)
        private let passport = (PassportVisit.wasOpened, PassportVisit.lastPage)

        func forget() {
            UserDefaults.standard.set(stage, forKey: TravelStageDay.key)
            (PassportVisit.wasOpened, PassportVisit.lastPage) = passport
        }
    }
}
#endif
