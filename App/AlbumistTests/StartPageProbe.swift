import Foundation
import SwiftUI
import Testing
import UIKit
import AlbumistCore
import AlbumistTestSupport
@testable import Albumist

/// The start page "Reisen" in all its states and a trip's page, as Fuchs' iPhone shows them (Entwurf A „Plakat“, E30-100),
/// for the pictures of a pull request: at the simulator's own size (the Mac proof's role `pro`: the iPhone 18 Pro, sizes
/// read from the simulator, CLAUDE.md „Zielgeräte und iOS“) and the iPhone SE's (375 × 667), light, dark and at the largest
/// text. `ScreenImageTests` draws and checks the same views in its own sizes at every run and is the gate; this one adds
/// the size of the iPhone 18 Pro.
///
/// A probe: it prints what the checks find (`DRAFT_FAIL`) and fails nothing, so that the Mac proof's German pass, which runs
/// only after a green first pass, draws the pictures (`PREVIEW_JPEG draft-…`, German only: the proof keeps 400 lines of its
/// log). Only in the Mac proof (`FilmProofGate`).
@Suite("Start page pictures for a pull request", .serialized)
@MainActor
struct StartPageProbe {
    /// A state of the start page, all trips with it, or a trip's page.
    enum Page: Hashable {
        case trips, trip
        case state(ScreenImageTests.StartState)

        var name: String {
            switch self {
            case .trips: "trips"
            case .trip: "trip"
            case .state(let state): state.rawValue
            }
        }

        var expected: [String] {
            if case .state(let state) = self { return state.expected }
            return ScreenFixture.trips.map(\.title)
        }

        @MainActor
        func model() -> AppModel {
            if case .state(let state) = self { return state.model() }
            let model = ScreenFixture.model()
            // A trip's page as most trips have it: with its film.
            if self == .trip { ScreenImageTests.StartState.playAll(model) }
            return model
        }

        @MainActor
        func view(_ model: AppModel) throws -> AnyView {
            switch self {
            case .state(let state):
                return state.view()
            case .trips:
                return AnyView(ScreenTabs(selected: 0) { OverviewView() })
            case .trip:
                // The trip the start page shows large.
                let title = ScreenFixture.trips[2].title
                let trip = try #require(model.proposals.first { $0.title == title }, "the fixture has no trip \(title)")
                return AnyView(ScreenTabs(selected: 0) { ProposalDetailView(proposal: trip) })
            }
        }

        static let all: [Page] = [.trips, .trip] + ScreenImageTests.StartState.allCases.map(Page.state)
    }

    @Test(.enabled(if: FilmProofGate.isOn))
    func pictures() async throws {
        let english = ScreenVariant.runLanguage == "en"
        var findings = 0
        for look in Self.looks(english: english) {
            for page in look.pages {
                findings += try await probe(page, look.variant, english: english)
            }
        }
        print("DRAFT_SUMMARY start page \(english ? "en" : "de"): \(findings) findings")
    }

    /// One page in one look: its picture (German pass), then the checks on the whole page; the number of findings.
    private func probe(_ page: Page, _ variant: ScreenVariant, english: Bool) async throws -> Int {
        let name = "draft-\(page.name)-\(variant.name)"
        if !english {
            let model = page.model()
            // The big trip with a photo; the others stand as with photos that are only in iCloud.
            if page != .trip, let trip = model.proposals.first(where: { $0.title == ScreenFixture.trips[2].title }) ?? model.proposals.first,
               let photo = model.proposalCoverIDs(for: trip).first {
                ScreenImageTests.keepStagePhoto(photo, width: variant.width)
            }
            let shown = try await ScreenRendering.render(page.view(model), variant, model: model, expecting: page.expected)
            ScreenRendering.emit(name, shown)
            shown.close()
        }
        let model = page.model()
        let tall = try await ScreenRendering.render(page.view(model), variant, height: ScreenImageTests.pageHeight, model: model,
                                                    expecting: page.expected)
        defer { tall.close() }
        let elements = tall.elements()
        guard ScreenTree.shows(elements, page.expected) else {
            print("DRAFT_FAIL \(name) | did not draw: \(elements.prefix(20).map { "'\($0.label)' #\($0.identifier)" })")
            return 1
        }
        let found = ScreenChecks.findings(in: elements, screen: tall.bounds, english: variant.english, shelves: tall.shelves(),
                                          bars: tall.bars(), fonts: ScreenRendering.lineFonts(variant),
                                          pinnedFonts: ScreenRendering.lineFonts(variant, upTo: .accessibilityMedium))
        for finding in found {
            print("DRAFT_FAIL \(name) | \(finding)")
        }
        return found.count
    }

    /// The looks with their pages: every page light on both iPhones, the page with everything and the trip's page dark and at
    /// the largest text too.
    static func looks(english: Bool) -> [(variant: ScreenVariant, pages: [Page])] {
        let host = hostSize()
        let language = english ? "en" : "de"
        func variant(_ name: String, small: Bool, dark: Bool = false, largest: Bool = false, largestNormal: Bool = false) -> ScreenVariant {
            ScreenVariant(name: "\(language)-\(name)", width: small ? 375 : host.size.width, height: small ? 667 : host.size.height,
                          top: small ? 20 : host.insets.top, bottom: small ? 0 : host.insets.bottom, dark: dark, largest: largest,
                          largestNormal: largestNormal, english: english)
        }
        let full: [Page] = [.state(.albums), .state(.film), .trip]
        return [
            (variant("pro-light", small: false), Page.all),
            (variant("se-light", small: true), Page.all),
            (variant("pro-dark", small: false, dark: true), full),
            (variant("pro-xxxl", small: false, largest: true), full),
            (variant("se-xxxlarge", small: true, largestNormal: true), full),
            (variant("se-dark-xxxl", small: true, dark: true, largest: true), full),
        ]
    }

    /// The simulator's screen and safe area, never from memory (CLAUDE.md „Zielgeräte und iOS“).
    static func hostSize() -> (size: CGSize, insets: UIEdgeInsets) {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        let size = scene?.screen.bounds.size ?? CGSize(width: 402, height: 874)
        let insets = scene?.windows.map(\.safeAreaInsets).first { $0.top > 0 } ?? UIEdgeInsets(top: 62, left: 0, bottom: 34, right: 0)
        let environment = ProcessInfo.processInfo.environment
        let device = "\(environment["SIMULATOR_DEVICE_NAME"] ?? "?") \(environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "?")"
        print("DRAFT_HOST \(device): \(Int(size.width)) × \(Int(size.height)) pt, safe area \(Int(insets.top)) / \(Int(insets.bottom))")
        return (size, insets)
    }
}
