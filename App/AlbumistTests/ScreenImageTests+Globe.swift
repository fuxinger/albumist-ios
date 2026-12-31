import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistMap
import AlbumistTestSupport
@testable import Albumist

/// The globe „Weltkugel“ (draft 1, „So bauen“, Fuchs 22.12.2026, E30-111) with its title, buttons and cards, drawn and checked as every
/// main screen is. The earth under them is Metal's and may stay empty in these pictures: `EarthPictureTests` reads it back.
extension ScreenImageTests {
    enum GlobeState: String, CaseIterable, Sendable {
        case trips, onlyHome, empty

        /// What only this state shows, as `Screen.expected`; without a full stop, which would ask for an identifier (`ScreenTree.shows`).
        var expected: [String] {
            switch self {
            case .trips, .onlyHome: ["world.trip"]
            case .empty: ["Noch ist die Erde aus Papier", "The Earth is still made of paper"]
            }
        }

        private var names: Set<String>? {
            switch self {
            case .trips: nil
            case .onlyHome: ["bodensee"]
            case .empty: []
            }
        }

        @MainActor
        func screen() -> (view: AnyView, model: AppModel) {
            let model = PassportFixture.model(PassportFixture.count(only: names))
            return (AnyView(ScreenTabs(selected: 0) { EarthScreen(given: PassportFixture.earth(only: names)) }), model)
        }
    }

    @Test(arguments: ScreenVariant.forThisRun + [.pro])
    func globeStates(_ variant: ScreenVariant) async throws {
        for state in GlobeState.allCases {
            let start = Date()
            defer { print("SCREEN_FACT globe-\(state.rawValue) \(variant.name) \(String(format: "%.1f", Date().timeIntervalSince(start))) s") }
            let name = "globe-\(state.rawValue)", (view, model) = state.screen()
            // One screen, nothing scrolls but the row of cards: checked as it is seen.
            let shown = try await ScreenRendering.render(view, variant, model: model, expecting: state.expected)
            defer { shown.close() }
            ScreenRendering.emit("screen-\(name)-\(variant.name)", shown)
            let elements = shown.elements()
            #expect(ScreenTree.shows(elements, state.expected), "\(name) \(variant.name): none of \(state.expected) read back, the state did not draw")
            Self.checkRoom(name, variant, elements: elements, screen: shown.window.bounds)
            Self.check(name, variant, elements: elements, in: shown, fonts: ScreenRendering.lineFonts(variant))
        }
    }

    /// The card under the earth, unfolded (E30-133): a trip that plays its film, and one put aside, without a page and without a film.
    @Test(arguments: ScreenVariant.forThisRun)
    func globeCard(_ variant: ScreenVariant) async throws {
        for (name, trip) in [("film", "rom"), ("aside", "bodensee")] {
            let count = PassportFixture.count(only: [trip]), model = PassportFixture.model(count)
            StartState.playAll(model)
            let shown = try #require(PassportFixture.earth(only: [trip]).trips.first), card = PassportTrip.make(count.trips, model: model).first
            let hasPage = card?.proposal != nil
            #expect(hasPage == (name == "film"), "the fixture's \(trip) has another state")
            let sheet = EarthTripSheet(trip: shown, card: card, onPage: hasPage ? {} : nil, onMap: hasPage ? nil : {}, onClose: {}, onCover: { _ in })
                .background(Theme.background)
            let expected = [hasPage ? "world.sheet.page" : "world.sheet.map"]
            let page = try await ScreenRendering.render(AnyView(sheet), variant, model: model, expecting: expected)
            defer { page.close() }
            ScreenRendering.emit("screen-globe-card-\(name)-\(variant.name)", page)
            let elements = page.elements()
            #expect(ScreenTree.shows(elements, expected), "\(name) \(variant.name): none of \(expected) read back, the card did not draw")
            #expect(elements.contains { $0.identifier == "world.sheet.play" } == hasPage, "\(name) \(variant.name): the film's button")
            Self.check("globe-card-\(name)", variant, elements: elements, in: page, fonts: ScreenRendering.lineFonts(variant))
        }
    }

    /// The places above a trip's photos, on its card here and on its page (E30-223): one chosen, long names, every text size, dark.
    @Test(arguments: ScreenVariant.forThisRun)
    func tripPlaces(_ variant: ScreenVariant) async throws {
        let places = ["Rom", "Musterstrand", "Beispielau an der Muster"].enumerated().map { TripPlace(name: $0.element, main: $0.offset, indices: [$0.offset]) }
        let row = VStack {
            TripPlaceChips(places: places, chosen: 1, identifier: "proposal.places") { _ in }
            Spacer()
        }
        .background(Theme.background)
        let shown = try await ScreenRendering.render(AnyView(row), variant, model: ScreenFixture.model(), expecting: ["Musterstrand"])
        defer { shown.close() }
        ScreenRendering.emit("screen-trip-places-\(variant.name)", shown)
        // The row scrolls: a place at its edge is cut there, so the picture is looked at, not judged.
        #expect(ScreenTree.shows(shown.elements(), ["Musterstrand"]), "\(variant.name): the places did not draw")
    }

    /// The earth keeps its room at every text size (first Mac pictures, 23.12.2026): the buttons over the cards stand on one line, and the
    /// words under the paper earth stand below it.
    private static func checkRoom(_ name: String, _ variant: ScreenVariant, elements: [ScreenChecks.Element], screen: CGRect) {
        for tool in elements where ["world.year", "world.story", "world.whole"].contains(tool.identifier) {
            #expect(tool.frame.height < 60, "\(name) \(variant.name): \(tool.identifier) is \(Int(tool.frame.height)) points high")
            #expect(screen.insetBy(dx: 20, dy: 0).contains(tool.frame), "\(name) \(variant.name): \(tool.identifier) at \(tool.frame)")
        }
        for words in elements where ScreenTree.shows([words], GlobeState.empty.expected) {
            #expect(words.frame.minY > screen.height * 0.35, "\(name) \(variant.name): the words stand on the earth, at \(words.frame)")
        }
    }
}
