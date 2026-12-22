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

        /// What only this state shows, as `Screen.expected`.
        var expected: [String] {
            switch self {
            case .trips, .onlyHome: ["world.trip"]
            case .empty: ["Noch ist die Erde aus Papier.", "The Earth is still made of paper."]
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
            Self.check(name, variant, elements: elements, in: shown, fonts: ScreenRendering.lineFonts(variant))
        }
    }
}
