import SwiftUI
import AlbumistCore
import AlbumistEngine

/// What the app knows about the towns still asked for beside it (Z508).
@MainActor
@Observable
final class TownsBeside {
    /// The catch-up under way (`TownCatchUp`), one at a time.
    @ObservationIgnored fileprivate var control: AnalysisRunControl?
    /// Towns came that no suggestion was made with yet.
    @ObservationIgnored fileprivate var untold = false
    /// The new names the app has followed (`followRenamedPlaces`): two refreshes may bring the same.
    @ObservationIgnored fileprivate var followed: Set<UUID> = []
    /// Screens on which the user reads a suggestion or a preview: nothing is renamed under them.
    @ObservationIgnored fileprivate var readers = 0
    /// The suggestions are being made again with the towns, or shown with them: given up when the user opens one or makes an album
    /// meanwhile. The catch-up and "Dein Zuhause" can be at it at once.
    @ObservationIgnored fileprivate var telling: [AnalysisRunControl] = []
    /// "Dein Zuhause" or its choice of places asks for the towns it shows, right now.
    fileprivate(set) var asksForThePage = false
    @ObservationIgnored fileprivate var pageControl: AnalysisRunControl?
}

/// The towns of the photos come by themselves while the app is open (Z508): a run asks for few and rests an hour, the rest
/// follow beside the app, without a card. Never while a run works, the user paused, or the app is off screen.
extension AppModel {
    /// Goes on with the towns still open: after a run, and when the app is on screen again. Does nothing while something holds it
    /// or none is open.
    func askForOpenTowns() {
        // Not in UI runs: Apple's answers would rename suggestions in the middle of a test.
        guard towns.control == nil, isOnScreen, !analysis.isRunning, !analysis.isPausedByUser, runMayStartNow, restoreFailed == nil,
              settings.privacy.allowOnlineGeocoding, !UITestSupport.isRunning, let pipeline else { return }
        let control = AnalysisRunControl(), untold = towns.untold
        towns.control = control
        towns.untold = false
        Task {
            let left = await TownCatchUp(pipeline).run(control: control, untold: untold, counted: { [weak self] in await self?.countsOpenTowns($0) },
                                                       tell: { [weak self] in await self?.tellOfTowns() ?? false })
            if left { towns.untold = true }
            guard towns.control === control else { return }
            towns.control = nil
            // Owed since its last word (`followRenamedPlaces`).
            if towns.untold, !left { askForOpenTowns() }
        }
    }

    /// Before the next lookup it ends: a run starts, the user paused, or the app leaves the screen.
    func holdOpenTowns() {
        towns.control?.pause()
        towns.control = nil
        towns.pageControl?.pause()
    }

    /// A finished run made its suggestions with every town known.
    func openTownsWereTold() { towns.untold = false }

    /// The suggestions again, with the towns that came. Not while the user reads one, or an album, a plan or a change is being
    /// made: then they are owed until that has ended.
    private func tellOfTowns() async -> Bool {
        guard towns.readers == 0, canChangeHome, let pipeline else { return false }
        let control = AnalysisRunControl()
        towns.telling.append(control)
        defer { towns.telling.removeAll { $0 === control } }
        guard await remakeSuggestionsWithTheTowns(pipeline, control) else { return false }
        await takeTownsOfHomes()
        guard await showTowns(control) else { return false }
        saveSafetyBackup()
        return true
    }

    /// The new names on screen. Not when a suggestion or the preview was opened in the last moment, also while they were read from the
    /// store: it said "schon erledigt" under the user's eyes, and the preview left the album out (BEFUNDE Z651). They are shown when
    /// the user is back.
    private func showTowns(_ control: AnalysisRunControl) async -> Bool {
        guard !control.isPaused else { return false }
        await refreshDerived(unless: control)
        return !control.isPaused
    }

    /// "Bei 12 Fotos fehlt noch der Name der Stadt" goes down with them.
    private func countsOpenTowns(_ asked: TownsAsked) {
        guard !analysis.isRunning, let pending = asked.pending, analysis.lastReport?.placesPendingOnline != pending else { return }
        analysis.lastReport?.placesPendingOnline = pending
        analysis.lastReport?.placesAskedInVain = asked.inVain
    }

    /// A screen with a suggestion came or went. The last one gone: what waited for it is told now.
    func readsSuggestion(_ reads: Bool) {
        towns.readers = max(0, towns.readers + (reads ? 1 : -1))
        if reads { keepSuggestions() }
        if towns.readers == 0, towns.untold { askForOpenTowns() }
    }

    /// An album or a plan is about to be made from the suggestions as they are.
    func keepSuggestions() { towns.telling.forEach { $0.pause() } }

    /// The suggestions on screen are the new ones from this moment. A place's suggestion with its town's name is another one now
    /// (`DecidedPlaces`): what the user decided about it goes on here as it does in the analysis, also what was tapped until now. Was
    /// it something the new suggestions were made without, they are made once more.
    func followRenamedPlaces(_ sets: [RenamedPlaces]) {
        let new = sets.filter { towns.followed.insert($0.id).inserted }
        guard !new.isEmpty else { return }
        goOn(with: new.flatMap(\.places))
        Task {
            guard (try? await pipeline?.areShown(new)) == true else { return }
            towns.untold = true
            askForOpenTowns()
        }
    }

    // MARK: Dein Zuhause

    /// "Dein Zuhause" and the choice of a place ask for the towns they show at once, one lookup each, instead of leaving the
    /// region there until a later run. Not while a run works, it asks for the home first by itself, nor after "Pause" (Z654).
    func askForTownsOfThePage(_ places: [GeoCoordinate]) {
        guard !places.isEmpty, !towns.asksForThePage, !analysis.isRunning, !analysis.isPausedByUser, runMayStartNow, restoreFailed == nil,
              settings.privacy.allowOnlineGeocoding, let pipeline else { return }
        let control = AnalysisRunControl()
        (towns.asksForThePage, towns.pageControl) = (true, control)
        Task {
            let asked = try? await pipeline.askForTowns(near: places, control: control)
            // The towns are on screen before the page stops saying that they come. Without a new answer too: the photos there
            // may have had theirs before.
            await takeTownsOfHomes()
            if let asked, asked.answered > 0 {
                towns.untold = true
                if towns.readers == 0, canChangeHome {
                    let showing = AnalysisRunControl()
                    towns.telling.append(showing)
                    _ = await showTowns(showing)
                    towns.telling.removeAll { $0 === showing }
                }
            }
            (towns.asksForThePage, towns.pageControl) = (false, nil)
            askForOpenTowns()
        }
    }

    /// The name of this place is asked for right now ("Name der Stadt kommt gleich"), instead of only its region.
    func townComes(for components: PlaceComponents?) -> Bool {
        towns.asksForThePage && HomeName(components).town == nil
    }

    /// The homes of "Dein Zuhause" that show only their region now.
    var homesWithoutTown: [GeoCoordinate] {
        let found: [GeoCoordinate] = if homeSettings.currentMode != .none, let place = detectedHomePlace, HomeName(place.components).town == nil {
            [place.center]
        } else { [] }
        return homeSettings.placesWithoutTown.map(\.center) + found
    }

    /// The names of the homes the user chose, as the analysis keeps them (`HomeSettings.namingHomes`); what else they set stays
    /// as the app holds it.
    func takeTownsOfHomes() async {
        guard !homeSettings.placesWithoutTown.isEmpty, let kept = try? await pipeline?.homeSettings() else { return }
        let names = Dictionary(kept.chosenPlaces.map { ($0.id, $0.components) }, uniquingKeysWith: { first, _ in first })
        nameHomes { names[$0.id] ?? nil }
    }
}

extension View {
    /// The user reads a suggestion or a preview here: towns that come meanwhile wait with the new names (`AppModel.readsSuggestion`).
    func readsSuggestion(_ model: AppModel) -> some View {
        onAppear { model.readsSuggestion(true) }
            .onDisappear { model.readsSuggestion(false) }
    }
}
