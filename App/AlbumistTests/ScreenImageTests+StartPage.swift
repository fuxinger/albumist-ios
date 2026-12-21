import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistEngine
import AlbumistTestSupport
@testable import Albumist

/// The start page "Reisen" in each of its states (Entwurf A „Plakat“, Fuchs 21.12.2026: „Es wird Entwurf A“, E30-100): the
/// many trips are `mainScreens` (`.start`); here one trip, the first albums under the trips, the first analysis while it
/// runs, an empty library and no access to the photos. Each is drawn and checked as every main screen is; where the page
/// has a big trip, its one button lies above the tab bar without scrolling, at the largest text and on the small iPhone
/// too (A159, point 18).
extension ScreenImageTests {
    enum StartState: String, CaseIterable, Sendable {
        case oneTrip, albums, analysis, empty, noAccess

        /// What only this state shows, as `Screen.expected`.
        var expected: [String] {
            switch self {
            case .oneTrip: [ScreenFixture.trips[2].title]
            case .albums: ["startPage.starterSet", "starterSet.create"]
            case .analysis: ["analysis.progress", "analysis.pause"]
            case .empty: ["Noch keine Fotos", "No Photos Yet"]
            case .noAccess: ["access.settings"]
            }
        }

        /// The page's first card is the big trip: its button is to be reached without scrolling.
        var startsWithATrip: Bool { self == .oneTrip || self == .albums }

        /// The fixture's model, brought to this state.
        @MainActor
        func model() -> AppModel {
            let model = ScreenFixture.model()
            switch self {
            case .oneTrip:
                let trip = model.proposals.filter { $0.title == ScreenFixture.trips[2].title }
                let photos = trip.reduce(into: Set<AssetID>()) { $0.formUnion($1.assetIDs) }
                model.setFactsForTesting(model.facts.filter { photos.contains($0.asset.id) })
                model.snapshot = ProposalSnapshot(generatedAt: .now, scope: .all, proposals: trip, matches: [:])
                model.analysisCounts = AppModel.AnalysisCounts(photos: photos.count, analyzed: photos.count)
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
            let shown = try await ScreenRendering.render(state.view(), variant, model: model, expecting: state.expected)
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            if state.startsWithATrip { checkTripButtonInReach(name, shown) }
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
            #expect(counted.count == (state == .albums ? 1 : 0), "\(name) \(variant.name): \(counted.map(\.label)) count suggestions")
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

    /// The big trip's one button ("Film abspielen", or "Reise ansehen" where there is no film) on screen without scrolling:
    /// below the navigation bar, above the tab bar, at the device's size.
    func checkTripButtonInReach(_ name: String, _ shown: RenderedScreen) {
        let elements = shown.elements()
        guard let button = elements.first(where: { ["startPage.hero.play", "startPage.hero.look"].contains($0.identifier) }) else {
            Issue.record("\(name) \(shown.variant.name): the big trip has no button (startPage.hero.play, .look)")
            return
        }
        let reach = ScreenChecks.inReach(button.frame, screen: shown.bounds, topBar: shown.navigationBar(), bottomBar: shown.tabBar())
        print("SCREEN_FACT \(name) \(shown.variant.name): '\(button.label)' at \(button.frame), tab bar \(String(describing: shown.tabBar()))")
        #expect(reach, "\(name) \(shown.variant.name): the big trip's button '\(button.label)' out of reach at \(button.frame)")
    }
}
