import StoreKit
import SwiftUI
import AlbumistCore

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        switch model.phase {
        #if ALBUMIST_OWNER
        case .loading where VoyageSwitch.shared.isOn:
            VoyageWaits()
        #endif
        case .loading:
            // Says what is loading, not only "In Bearbeitung" (design review N2).
            ProgressView().controlSize(.large)
                .accessibilityLabel(Text("Albumist wird geladen"))
        case .failed(let message, let isDamaged):
            StartFailedView(message: message, isDamaged: isDamaged)
        case .onboarding:
            OnboardingView()
        case .noAccess:
            NoPhotoAccessView()
        #if ALBUMIST_OWNER
        case .ready where VoyageSwitch.shared.isOn:
            VoyageRoot()
                .modifier(JourneyOverTheApp())
        #endif
        case .ready:
            MainTabs()
                .modifier(JourneyOverTheApp())
        }
    }
}

/// Photo access taken away after the introduction (plugin review W4). The introduction used
/// to start again and ended with "Analyse starten" for the whole library, which replaced a
/// part chosen before. This screen leads to Settings (or to the iOS question when iOS forgot
/// the answer); once access is back, Albumist goes on where it was.
struct NoPhotoAccessView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        ContentUnavailableView {
            Label("Kein Zugriff auf deine Fotos", systemImage: "photo.on.rectangle.angled")
        } description: {
            // One short sentence (A159 point 8, E30-88): the picture below shows the way.
            Text("Mit Zugriff geht es dort weiter, wo du warst.")
        } actions: {
            if model.access == .notDetermined {
                // "Weiter", not "Zugriff erlauben": the iOS question comes next (plugin review K5).
                // As big as a main button, with what comes after it (usability review U-14: a
                // small "Weiter" left unclear what it does).
                Button { Task { await model.requestAccess() } } label: {
                    Text("Weiter").onFillLabel().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.fill)
                .controlSize(.large)
                .accessibilityIdentifier("access.continue")
                Text("Danach fragt iOS, ob Albumist deine Fotos lesen darf.")
                    .font(.footnote).foregroundStyle(.noteText)
            } else {
                // iOS does not ask a second time: the way back is the Settings app. As big as "Weiter" (A159 point 19:
                // the small button was about 28 pt high), and the way there as a picture instead of a path to learn.
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                } label: {
                    Text("Einstellungen öffnen").onFillLabel().frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.fill)
                .controlSize(.large)
                .accessibilityIdentifier("access.settings")
                PhotoAccessSettingsPicture()
            }
        }
    }
}

/// The tabs (design W1, 6B; draft 1 of A95, 4.12.2026): "Reisen · Unsortiert · Alben · Suche".
struct MainTabs: View {
    @Environment(AppModel.self) private var model
    @Environment(\.requestReview) private var requestReview
    @State private var tab: MainTab = .suggestions
    /// The stack of the tab "Reisen" (the start page, `MainTab.suggestions`), also for Siri, Shortcuts and Spotlight
    /// (`AppScreen`).
    @State private var suggestionsNavigator = Navigator()
    /// What is typed in the search field; the search page reads it (`SearchView`).
    @State private var search = SearchInput()

    enum MainTab: Hashable { case suggestions, unsorted, albums, search }

    /// Where the search field sits (design wave 3, DS-12a, draft E1), as the owner chose on
    /// 25.11.2026 ("Runder Knopf, Suche bleibt"): the search is a round button of its own at the
    /// bar's end; choosing it shows the page with its starting points and the field, the keyboard
    /// comes when the field is tapped, and the query, the hits and the scroll position stay while
    /// another tab is looked at, also when a route (a notification, Siri) leaves the tab. iOS 26
    /// draws the search role as that button and the field on the tab view in the bar's place
    /// (`.tabView`). iOS 27.2 drew the same tab as a fourth tab in the row and showed no field
    /// until it was activated, which put the field at the top (UI run 45567033486): there the tab
    /// takes the prominent role (`searchRole`), and the field sits on the page's own stack under
    /// its title, always shown (`.page`).
    static var searchField: SearchInput.Placement {
        if #available(iOS 27, *) { return .page }
        return .tabView
    }

    /// The search tab's role: the search role on iOS 26, which iOS draws as the round button at
    /// the bar's end; the prominent role on iOS 27, which Apple documents as the one tab with
    /// the prominent treatment in a separate place at the bar's end ("Only one tab can receive
    /// the prominent treatment"). Its shape is the system's: the frame test checks for a round
    /// button apart from the tabs. On iOS 27 UIKit makes a search tab prominent by itself only
    /// when choosing it starts the search with the keyboard, which the owner did not choose
    /// (`searchField`): a step away from Apple's search tab on purpose (docs/DECISIONS.md). One
    /// role per tab: the prominent one has no system label, so the tab names itself.
    static var searchRole: TabRole {
        if #available(iOS 27, *) { return .prominent }
        return .search
    }

    /// Whether the tab bar shrinks to one round button while the user scrolls down. It does not
    /// (Fuchs 16.12.2026, E30-70, Z238: shrunk, the search button floated alone over the photos of
    /// a country and its purpose was not clear); the bar stays whole, as in the UI tests, and the
    /// small moment of "Anlegen" counts it as open (`QuickCreateMomentSources.barOpen`).
    static let barShrinks = false

    /// The globe for "Reisen", as in draft 1 of A95: the page of the user's trips and their world. Never sparkles,
    /// which stand for AI at Apple.
    static let travelSymbol = "globe"

    var body: some View {
        // Read here, in `body`, which SwiftUI tracks: read only inside the sheet's binding, a new
        // request is not sure to redraw the tabs, and the purchase sheet did not come (locked UI
        // test 8, run 44862187776).
        let purchase = model.quickCreatePurchase
        TabView(selection: $tab) {
            // Every tab shows the banner after "Anlegen" above the tab bar (decision 7B), so on
            // the tabs' stacks "Anlegen" makes the album at once (`quickCreateAtOnce`); a sheet's
            // own stack over them does not.
            Tab("Reisen", systemImage: Self.travelSymbol, value: MainTab.suggestions) {
                NavigationRoot(suggestionsNavigator, quickCreate: true) { OverviewView() }
                    .showsQuickCreateBanner()
            }
            // What is not sorted yet, unsure or ignored (`LibraryView`).
            Tab("Unsortiert", systemImage: "photo.on.rectangle", value: MainTab.unsorted) {
                NavigationRoot(quickCreate: true) { LibraryView() }
                    .showsQuickCreateBanner()
            }
            // The symbol Photos uses for albums (design review N1).
            Tab("Alben", systemImage: "rectangle.stack", value: MainTab.albums) {
                NavigationRoot(quickCreate: true) { AlbumsView() }
                    .showsQuickCreateBanner()
            }
            // The round button at the bar's end (`searchRole`), with the field where its system
            // puts it (`searchField`).
            Tab("Suchen", systemImage: "magnifyingglass", value: MainTab.search, role: Self.searchRole) {
                NavigationRoot(quickCreate: true) { SearchView(input: search) }
                    .showsQuickCreateBanner()
            }
        }
        // The search field on the tab view, as Apple shows a search tab on iOS 26; on iOS 27 the
        // search page has it (`searchField` above).
        .searchField(search, on: .tabView)
        // iPad: tabs become a sidebar; iPhone: the Liquid Glass tab bar stays whole (`barShrinks`).
        .tabViewStyle(.sidebarAdaptable)
        .tabBarMinimizeBehavior(Self.barShrinks ? .onScrollDown : .never)
        // "Anlegen" on a card made an album (draft E6): the card's cover flies towards "Alben" as
        // its banner comes, when the tab bar is open (`QuickCreateMomentLayer`): over the tabs,
        // never tapped, hidden from VoiceOver, no haptic of its own.
        .overlay {
            QuickCreateMomentLayer(showsAlbumsTab: tab != .search || MainTabs.searchField == .page)
        }
        // The notes with "Rückgängig" stay until the next tap elsewhere (A159 point 20, `UndoNote`), and no note follows
        // to another tab (with VoiceOver a tab is chosen without a touch the watcher sees).
        .watchesTheNextTap()
        .onChange(of: tab) { model.undoNotesLeft() }
        // iOS names the tab in its report when it ends the app for its memory (A214).
        .onChange(of: tab) { AppStateReporter.shared.shows(tab) }
        // Siri, Shortcuts, Spotlight and the analysis card's buttons open their target from
        // the tab "Reisen": pushed onto its path, and the route is taken.
        .onChange(of: model.route, initial: true) { _, target in
            guard let target else { return }
            // Chosen here, not on the bar, which may be shrunk: the small moment's cover does not
            // count on it being open (`QuickCreateMoment.TabWatch`).
            if tab != .suggestions { QuickCreateMomentSources.shared.tabChosenInCode() }
            // Leaving the search in code (`SearchInput.leftInCode`): only the keyboard goes, and
            // the search stays as after a look at another tab.
            if tab == .search { search.leftInCode() }
            tab = .suggestions
            // A suggestion that exists opens like one from a list (`ProposalScreen`: it stays
            // when the analysis drops it while its preview is open). The same target twice in a
            // row, or a suggestion already on top, opens once (`Navigator.push`).
            // A trip set aside with "Nicht jetzt" that the analysis suggests no more opens too: Siri was asked for it (Z598, B8).
            if case .suggestion(let id) = target,
               let found = model.proposals.first(where: { $0.id == id }) ?? model.tripsWithThoseSetAside.first(where: { $0.id == id }) {
                suggestionsNavigator.push(.proposal(ProposalRef(found)))
            } else {
                suggestionsNavigator.push(.route(target))
            }
            model.route = nil
        }
        // What lies over the tabs closes first (Z483); a trip's reminder whose trip is gone leads to the page "Reisen" itself.
        .opensArrivals {
            if tab != .suggestions { QuickCreateMomentSources.shared.tabChosenInCode() }
            if tab == .search { search.leftInCode() }
            tab = .suggestions
            suggestionsNavigator.path = []
        }
        // Each message brings its own title (design review W15), e.g. "Das hat nicht geklappt".
        .alert(model.message?.title ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } }),
               presenting: model.message) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(message.text)
        }
        // "Anlegen" on a card made an album: one success tap as its banner comes, as after the
        // preview's run (`ExecutionHaptics`), whether or not its cover flies.
        .sensoryFeedback(.success, trigger: model.quickCreateBanner?.id) { (old: AlbumistID?, new: AlbumistID?) in
            new != nil && new != old
        }
        // "Anlegen" found the free albums used up: the purchase sheet instead of the album. Once
        // Albumist is unlocked, the album is made as tapped; closed without buying, the
        // suggestion stays open. Shows what `body` read (`purchase` above), so a new request
        // redraws the tabs.
        .sheet(item: Binding(get: { purchase }, set: { model.quickCreatePurchase = $0 })) { request in
            UnlockSheet(reason: .quickCreate) {
                Task { await model.continueQuickCreate(after: request) }
            }
            .sheetSize(.fitted)
        }
        // The App Store rating question: a moment after the user left the result of a plan that
        // made new albums, never at a start (`ReviewPrompt`, `ReviewPromptPolicy`).
        .task(id: ReviewPrompt.shared.due) { await askForRatingIfDue() }
    }

    /// Waits until the screen after the result has settled, and briefly for the check for new
    /// photos that follows every plan and for the banner after "Anlegen" (the question would
    /// cover its "Rückgängig"); then asks if `ReviewPromptPolicy` still allows it. A newer
    /// moment, Albumist leaving the screen, or the tabs going away cancels the wait; a wait that
    /// ran long (`ReviewPromptPolicy.momentLasts`), or a banner still there, asks nothing. iOS
    /// decides whether the question appears (at most three times a year); Albumist never shows a
    /// rating screen of its own.
    private func askForRatingIfDue() async {
        guard let moment = ReviewPrompt.shared.due else { return }
        do {
            try await Task.sleep(for: ReviewPromptPolicy.delay)
            var waited = Duration.zero
            while (model.analysis.isRunning || model.quickCreateBanner != nil) && waited < ReviewPromptPolicy.analysisWait {
                try await Task.sleep(for: .milliseconds(500))
                waited += .milliseconds(500)
            }
        } catch {
            return
        }
        guard model.quickCreateBanner == nil else { return }
        if ReviewPrompt.shared.confirm(moment, model: model) { requestReview() }
    }
}

/// A screen opened from Siri, Shortcuts or Spotlight.
struct RouteDestination: View {
    @Environment(AppModel.self) private var model
    var route: AppModel.Route

    var body: some View {
        switch route {
        case .country(let code):
            CountryPhotosView(code: code)
        case .proposals:
            ProposalListView(area: nil)
        case .suggestion(let id):
            if let proposal = model.proposals.first(where: { $0.id == id }) {
                ProposalDetailView(proposal: proposal)
            } else {
                ContentUnavailableView("Vorschlag nicht gefunden", systemImage: "rectangle.stack",
                                       description: Text("Dieser Vorschlag ist schon erledigt oder nicht mehr aktuell."))
            }
        }
    }
}

/// The start failed. Trying again comes first (finding Z636): most of what stops a start passes, a full iPhone above all, and then
/// everything is there as before. Only a damaged database leaves nothing but "Neu aufbauen".
private struct StartFailedView: View {
    var message: String
    var isDamaged: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        ContentUnavailableView {
            Label("Albumist konnte nicht starten", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            // Its words in `Theme.onFill`: the system's white read 2.1:1 on the teal of dark mode (A144, D-64).
            if isDamaged {
                Button { rebuild() } label: { Text("Neu aufbauen").onFillLabel() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.fill)
            } else {
                Button { Task { await model.startAgain() } } label: { Text("Erneut versuchen").onFillLabel() }
                    .buttonStyle(.borderedProminent)
                    .tint(Theme.fill)
                Button("Neu aufbauen") { rebuild() }
            }
            // A damaged database is no dead end: Albumist's own data can always be rebuilt
            // from the library. Photos, albums and the purchase are not affected.
            Group {
                if AppModel.safetyBackupDate() != nil {
                    Text("Albumist beginnt dann neu und holt deine Entscheidungen aus der Sicherung zurück. Deine Fotos, Alben und dein Kauf bleiben, wie sie sind.")
                } else {
                    Text("Albumist beginnt dann neu. Deine Fotos, Alben und dein Kauf bleiben, wie sie sind.")
                }
            }
            .font(.footnote).foregroundStyle(.noteText)
        }
    }

    private func rebuild() { Task { await model.rebuildAfterFailure() } }
}
