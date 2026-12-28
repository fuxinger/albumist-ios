import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// The start page "Reisen" in each of its states (Entwurf A „Plakat“, Fuchs 21.12.2026: „Es wird Entwurf A“, E30-100): the
/// many trips are `mainScreens` (`.start`); here one trip, one that plays as a film under a long name, the first albums
/// under the trips, albums without a trip, the first analysis while it runs, an empty library and no access to the photos.
/// Each is drawn and checked as every main screen is; where the page has a big trip, its one action lies above the tab bar
/// without scrolling, at the largest text and on the small iPhone too (A159, point 18): "Film abspielen", without a film the
/// photo itself (E30-137), at the largest text "Reise ansehen".
extension ScreenImageTests {
    enum StartState: String, CaseIterable, Sendable {
        case oneTrip, film, albums, noTrips, analysis, empty, noAccess

        /// Three lines at the largest text on the small iPhone, where the button stood under the tab bar (second check
        /// 22.12.2026, M6).
        static let longName = "Dolomiti, Lago di Garda"

        /// What only this state shows, as `Screen.expected`.
        var expected: [String] {
            switch self {
            // The year stands in the line over the name (A204).
            case .oneTrip: [ScreenFixture.trips[2].city]
            case .film: ["startPage.hero.play"]
            case .albums, .noTrips: ["startPage.starterSet", "starterSet.create"]
            case .analysis: ["analysis.progress", "analysis.pause"]
            case .empty: ["Noch keine Fotos", "No Photos Yet"]
            case .noAccess: ["access.settings"]
            }
        }

        /// The page's first card is the big trip: its action is to be reached without scrolling.
        var startsWithATrip: Bool { self == .oneTrip || self == .film || self == .albums }

        /// Suggestions that are no trips: "Weitere Alben" counts them.
        var hasAlbums: Bool { self == .albums || self == .noTrips }

        /// The fixture's model, brought to this state.
        @MainActor
        func model() -> AppModel {
            let model = ScreenFixture.model()
            switch self {
            case .oneTrip, .film:
                var trip = model.proposals.filter { $0.title == ScreenFixture.trips[2].title }
                if self == .film {
                    trip = trip.map { proposal in
                        var named = proposal
                        named.title = Self.longName
                        return named
                    }
                }
                let photos = trip.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
                model.setFactsForTesting(model.facts.filter { photos.contains($0.asset.id) })
                model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: trip, matches: [:])
                model.analysisCounts = AppModel.AnalysisCounts(photos: photos.count, analyzed: photos.count)
                if self == .film { Self.playAll(model) }
            case .noTrips:
                model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: Self.cities, matches: [:])
            case .albums:
                model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: model.proposals + Self.cities, matches: [:])
            case .analysis:
                model.analysis.lastReport = nil
                model.analysis.isRunning = true
                model.analysis.stage = .content
                model.analysis.completed = 20
                model.analysis.total = 54
                model.analysisCounts = AppModel.AnalysisCounts(photos: 54, analyzed: 20)
                model.updateCard()
            case .empty:
                model.setFactsForTesting([])
                model.states = [:]
                model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: [], matches: [:])
                model.analysisCounts = AppModel.AnalysisCounts(photos: 0, analyzed: 0)
            case .noAccess:
                model.access = .denied
            }
            return model
        }

        /// Every trip of the model plays as a film.
        @MainActor
        static func playAll(_ model: AppModel) {
            let facts = model.proposals.map { ($0.id, StartPage.TripFacts(favorites: 0, playsAsFilm: true)) }
            model.travel.setFactsForTesting(Dictionary(facts, uniquingKeysWith: { first, _ in first }), for: model.startTravelKey)
        }

        /// The cities of the fixture's trips as albums of their own: suggestions that are no trips.
        @MainActor
        private static var cities: [AlbumProposal] {
            ScreenFixture.trips.enumerated().map { index, trip in
                AlbumProposal(id: AlbumistID("screen-fixture-city-\(index)"), kind: .placeCollection(.locality), title: trip.city,
                              folderPath: ["Reisen"], assetIDs: Set(ScreenFixture.photoIDs(trip: index)))
            }
        }

        @MainActor
        func view() -> AnyView {
            self == .noAccess ? AnyView(NoPhotoAccessView()) : AnyView(ScreenTabs(selected: 0) { OverviewView() })
        }
    }

    /// Every state in every look: its picture, the big trip's button in reach, and the checks on the whole page.
    @Test(arguments: ScreenVariant.forThisRun)
    func startPageStates(_ variant: ScreenVariant) async throws {
        for state in StartState.allCases {
            let name = "start-\(state.rawValue)"
            let model = state.model()
            // With a photo on the stage once under a film's button and once beside the arrow (Z571), the others without.
            if state == .film || state == .oneTrip, let trip = model.proposals.first, let photo = model.proposalCoverIDs(for: trip).first {
                Self.keepStagePhoto(photo, width: variant.width)
            }
            let shown = try await ScreenRendering.render(state.view(), variant, model: model, expecting: state.expected)
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            if state.startsWithATrip { checkTripButtonInReach(name, shown) }
            if state == .noTrips { checkFirstAlbumsOnTop(name, shown) }
            shown.close()

            let page = try await ScreenRendering.render(state.view(), variant, height: Self.pageHeight, model: model, expecting: state.expected)
            defer { page.close() }
            let elements = page.elements()
            print("SCREEN_TREE \(name) \(variant.name): \(elements.map { "'\($0.label.prefix(30))' #\($0.identifier)" })")
            #expect(ScreenTree.shows(elements, state.expected), "\(name) \(variant.name): none of \(state.expected) read back, the state did not draw")
            #expect(page.overflow() <= 1, "\(name) \(variant.name): the page runs \(Int(page.overflow())) pt past \(Int(Self.pageHeight))")
            Self.check(name, variant, elements: elements, in: page, fonts: ScreenRendering.lineFonts(variant))
            // One number per thing (A159, point 1): only "Weitere Alben" counts suggestions, and only where some are no trips.
            let counted = elements.filter { $0.identifier == "startPage.all.more" }
            #expect(counted.count == (state.hasAlbums ? 1 : 0), "\(name) \(variant.name): \(counted.map(\.label)) count suggestions")
        }
    }

    /// What `mainScreens` finds without scrolling, at the device's size: "Zum Ergebnis" of the sorting show, the big trip's
    /// button of the start page.
    func checkInReach(_ screen: Screen, _ shown: RenderedScreen) {
        switch screen {
        case .sortingShow: checkSkipInReach(shown)
        case .start: checkTripButtonInReach("start", shown)
        default: break
        }
    }

    /// The big trip's one action on screen without scrolling, below the navigation bar, above the tab bar, at the device's
    /// size: "Film abspielen"; where there is no film the photo, which opens the trip and has no button beside it (E30-137),
    /// and at the accessibility sizes "Reise ansehen". The photo itself stands from the screen's upper edge on, under the clock (A204):
    /// of it the part under the bar has to be in reach, where its words are.
    func checkTripButtonInReach(_ name: String, _ shown: RenderedScreen) {
        let elements = shown.elements(), largest = shown.variant.typeSize.isAccessibilitySize
        func element(_ identifier: String) -> ScreenChecks.Element? { elements.first { $0.identifier == identifier } }
        let look = element("startPage.hero.look")
        #expect(largest || look == nil, "\(name) \(shown.variant.name): \"Reise ansehen\" beside the photo that opens the trip")
        guard let button = element("startPage.hero.play") ?? (largest ? look : element("startPage.hero.open")) else {
            Issue.record("\(name) \(shown.variant.name): the big trip has no action (startPage.hero.play, .look, .open)")
            return
        }
        // With the lock, which is a little higher than "▶" (6 pt at the largest text), it is still in reach.
        let under = shown.navigationBar()?.maxY ?? 0
        let frame = switch button.identifier {
        case "startPage.hero.play": button.frame.insetBy(dx: 0, dy: -4).offsetBy(dx: 0, dy: 3)
        case "startPage.hero.open": CGRect(x: button.frame.minX, y: max(button.frame.minY, under), width: button.frame.width,
                                           height: max(button.frame.maxY - max(button.frame.minY, under), 0))
        default: button.frame
        }
        let reach = ScreenChecks.inReach(frame, screen: shown.bounds, topBar: shown.navigationBar(), bottomBar: shown.tabBar())
        print("SCREEN_FACT \(name) \(shown.variant.name): '\(button.label)' at \(button.frame), tab bar \(String(describing: shown.tabBar()))")
        #expect(reach, "\(name) \(shown.variant.name): the big trip's action '\(button.label)' out of reach at \(button.frame)")
        // No space over the big trip (design review 22.12.2026, Z337: 49 pt over it): its photo begins at the screen's upper edge and goes from
        // side to side, at every text size (A204).
        guard let photo = element("startPage.hero.open") else {
            Issue.record("\(name) \(shown.variant.name): the big trip's photo is no button (startPage.hero.open)")
            return
        }
        print("SCREEN_FACT \(name) \(shown.variant.name): the big trip's photo at \(photo.frame)")
        #expect(abs(photo.frame.minY) <= 1, "\(name) \(shown.variant.name): \(Int(photo.frame.minY.rounded())) pt over the big trip")
        #expect(photo.frame.minX <= 1 && photo.frame.maxX >= shown.bounds.width - 1, "\(name) \(shown.variant.name): the photo at \(photo.frame)")
        // Not wider either: at 402 points on a 375 wide iPhone its words stood half off the screen (Mac run 51473533917).
        #expect(photo.frame.width <= shown.bounds.width + 1, "\(name) \(shown.variant.name): the photo at \(photo.frame)")
    }

    /// Without a trip the page starts with "Deine ersten Alben" and its button; "Deine Welt" stands under them (second check
    /// 22.12.2026, M7). At the largest text its photos and words are higher than the small iPhone: said, not judged.
    private func checkFirstAlbumsOnTop(_ name: String, _ shown: RenderedScreen) {
        guard let button = shown.elements().first(where: { $0.identifier == "starterSet.create" }) else {
            Issue.record("\(name) \(shown.variant.name): no button of the first albums (starterSet.create)")
            return
        }
        let reach = ScreenChecks.inReach(button.frame, screen: shown.bounds, topBar: shown.navigationBar(), bottomBar: shown.tabBar())
        print("SCREEN_FACT \(name) \(shown.variant.name): '\(button.label)' at \(button.frame), in reach \(reach)")
        #expect(reach || shown.variant.typeSize.isAccessibilitySize, "\(name) \(shown.variant.name): '\(button.label)' out of reach at \(button.frame)")
    }

    /// A trip's page that plays, as a tab opens it: "Album anlegen" and "Film abspielen" side by side at the default size, as
    /// wide as each other (design review 22.12.2026, Z336: one over the other on the iPhone 18 Pro); at the largest text the
    /// film alone.
    @Test(arguments: ScreenVariant.forThisRun + [.pro])
    func tripPageButtons(_ variant: ScreenVariant) async throws {
        guard let bar = try await Self.tripBar(variant, onTab: true) else { return }
        #expect(bar.sideBySide, "\(variant.name): not side by side")
    }

    /// Where the preview comes first the album's button has longer words ("Vorschau ansehen ›"): where they do not fit beside
    /// the film, the film stands above it over the whole width (`TripBarLayout`), never a cut word.
    @Test(arguments: ScreenVariant.forThisRun + [.pro])
    func tripPageButtonsWithThePreviewFirst(_ variant: ScreenVariant) async throws {
        guard let bar = try await Self.tripBar(variant, onTab: false) else { return }
        #expect(bar.sideBySide || (bar.film.maxY < bar.album.minY && bar.film.width > variant.width - 40), "\(variant.name): \(bar)")
    }

    private struct TripBar {
        var film: CGRect
        var album: CGRect
        var sideBySide: Bool { abs(album.midY - film.midY) <= 1 && album.maxX < film.minX }
    }

    /// The two buttons of a trip's page that plays, in reach and as wide as each other; nil at the largest text, where the bar
    /// has the film alone. `onTab`: the page stands on a tab's stack, where "Album anlegen" makes the album at once.
    private static func tripBar(_ variant: ScreenVariant, onTab: Bool) async throws -> TripBar? {
        let model = ScreenFixture.model()
        StartState.playAll(model)
        let trip = try #require(model.proposals.first { $0.title == ScreenFixture.trips[2].title })
        let view = ScreenTabs(selected: 0) { ProposalDetailView(proposal: trip).environment(\.quickCreateAtOnce, onTab) }
        let shown = try await ScreenRendering.render(view, variant, model: model, expecting: ["proposal.play"])
        defer { shown.close() }
        let elements = shown.elements()
        let film = try #require(elements.first { $0.identifier == "proposal.play" }, "\(variant.name): no film in the bar")
        let album = elements.first { $0.identifier == "proposal.create" }
        print("SCREEN_FACT trip page \(variant.name) \(onTab ? "on a tab" : "preview first"): film \(film.frame), "
              + "'\(album?.label ?? "no album")' \(String(describing: album?.frame))")
        // The page hides the tab bar, whose frame the window still knows (proof 50938434414).
        #expect(ScreenChecks.inReach(film.frame, screen: shown.bounds, topBar: shown.navigationBar()), "\(variant.name): \(film.frame)")
        guard !variant.typeSize.isAccessibilitySize else { return nil }
        let button = try #require(album, "\(variant.name): no album in the bar")
        #expect(abs(button.frame.width - film.frame.width) <= 1, "\(variant.name): \(button.frame.width) and \(film.frame.width) pt wide")
        return TripBar(film: film.frame, album: button.frame)
    }
}
